import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addresses.dart';
import 'api.dart';
import 'app_settings.dart';
import 'browsing.dart';
import 'device.dart';
import 'notifications.dart';
import 'notify_ask.dart';
import 'onboarding.dart';
import 'push.dart';
import 'server.dart';
import 'shell.dart';
import 'sign_in/cloud.dart';
import 'sign_in/own.dart';
import 'sign_in/set_password.dart';
import 'splash.dart';
import 'theme.dart';
import 'ui.dart';

const _onboarded = 'onboarded';

/// The address of your own instance. Absent means MailLess Cloud.
const _server = 'server';

/// So the app opens on the mail, not on a sign-in page that moves on at once.
const _signedIn = 'signed_in';

/// The last emailed link that was used: Android may hand it over again.
const _usedLink = 'used_link';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MailLessApp(
      prefs: await SharedPreferences.getInstance(),
      links: AppLinks().uriLinkStream,
      push: FirebasePush(),
      cloud: cloudOrigin(),
    ),
  );
}

/// MailLess on a phone is its website, with the app's own screens in front of it
/// until someone is signed in.
class MailLessApp extends StatefulWidget {
  const MailLessApp({
    super.key,
    required this.prefs,
    required this.links,
    required this.push,
    required this.cloud,
    this.send = sendOverHttp,
    this.google = askGoogle,
    this.splash = const Duration(milliseconds: 1100),
  });

  final SharedPreferences prefs;

  /// Links that open the app.
  final Stream<Uri> links;
  final Push push;

  /// MailLess Cloud's address, or null in a build that has none (addresses.dart).
  final Uri? cloud;
  final Send send;
  final AskGoogle google;

  /// How long the app's own splash stays when nobody is signed in. Signed in,
  /// it stays for as long as the dashboard takes to load.
  final Duration splash;

  @override
  State<MailLessApp> createState() => _MailLessAppState();
}

class _MailLessAppState extends State<MailLessApp> {
  SharedPreferences get _prefs => widget.prefs;
  final _navigator = GlobalKey<NavigatorState>();
  Uri? get _cloud => widget.cloud;
  late final _notifications = Notifications(
    _prefs,
    widget.push,
    current: _origin,
    api: _api,
  );
  late final AppLifecycleListener _life;
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// A page for the dashboard to move to.
  final _goTo = ValueNotifier<Uri?>(null);

  /// From an emailed link that is waiting for a password.
  String? _token;

  /// Set while the splash is up.
  Timer? _splash;

  /// Onboarding sent them to make an account.
  bool _signUp = false;
  bool _inSettings = false;

  bool get _in => _prefs.getBool(_signedIn) == true;
  bool get _onCloud =>
      _cloud != null && savedServer(_prefs.getString(_server)) == null;

  /// The server in use: your own if one is saved, else MailLess Cloud. Null in a
  /// build without one, until an address is chosen.
  Uri? _origin() {
    final server = savedServer(_prefs.getString(_server));
    return server == null ? _cloud : Uri.parse(server);
  }

  @override
  void initState() {
    super.initState();
    if (!_in && widget.splash > Duration.zero) {
      _splash = Timer(widget.splash, () => setState(() => _splash = null));
    }
    _subscriptions.addAll([
      widget.links.listen((link) {
        final cloud = _cloud;
        final token = cloud == null ? null : passwordToken(link, cloud);
        if (token == null || token == _prefs.getString(_usedLink)) return;
        _navigator.currentState?.popUntil((route) => route.isFirst);
        setState(() => _token = token);
      }),
      widget.push.tapped.listen(_tapped),
      widget.push.tokens.listen((_) => _sync()),
    ]);
    _life = AppLifecycleListener(onResume: _sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _life.dispose();
    _splash?.cancel();
    _goTo.dispose();
    super.dispose();
  }

  Api _api(Uri origin) => Api(origin, send: widget.send);

  /// Notifications are for whoever is signed in, to the server they are signed
  /// in to, and nobody else.
  Future<void> _sync() async {
    await (_in ? _notifications.sync() : _notifications.forget());
  }

  /// Makes the app use the Firebase project of the server in use, which can
  /// mean starting over. True if it is.
  Future<bool> _project() => _notifications.reconcile();

  /// After opening or signing in: the question about notifications, if it hasn't
  /// been put, then telling the service.
  Future<void> _settle() async {
    if (_in && await _notifications.worthAsking()) {
      if (!mounted || !_in) return;
      await _notifications.asked();
      final yes = await _navigator.currentState?.push<bool>(
        MaterialPageRoute(builder: (_) => const AskNotifications()),
      );
      if (yes == true) await widget.push.ask();
    }
    if (mounted) await _sync();
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  void _tapped(Tapped about) {
    final origin = _origin();
    if (!_in || origin == null) return;
    if (!_id.hasMatch(about.inbox) || !_id.hasMatch(about.message)) return;
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _goTo.value = origin.resolve(
      '/mail/inbox/${about.inbox}?m=${about.message}',
    );
  }

  /// At the start the server in use is asked about its Firebase project, if
  /// that could have changed: it is one of your own, or the app was told one.
  /// MailLess Cloud, which the app is built for, has no need of it.
  Future<void> _open() async {
    if (_prefs.getString(_server) != null ||
        await widget.push.chosen() != null) {
      if (await _project()) return;
    }
    if (mounted) await _settle();
  }

  Future<void> _use(String? server) async {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    await _prefs.setBool(_signedIn, false);
    server == null
        ? await _prefs.remove(_server)
        : await _prefs.setString(_server, server);
    _goTo.value = null;
    setState(() => _signUp = false);
    unawaited(_changed());
  }

  /// Another server: its Firebase project, then who hears from this phone.
  Future<void> _changed() async {
    if (!await _project()) await _sync();
  }

  Future<void> _enter(Uri origin, List<String> cookies) async {
    await keepCookies(origin, cookies);
    // The keyboard goes with the form, and a password manager may offer to save.
    FocusManager.instance.primaryFocus?.unfocus();
    TextInput.finishAutofillContext();
    await _prefs.setBool(_onboarded, true);
    await _prefs.setBool(_signedIn, true);
    setState(() => _signUp = false);
    unawaited(_settle());
  }

  Future<void> _signedOut() async {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    await _prefs.setBool(_signedIn, false);
    setState(() {});
    unawaited(_sync());
  }

  /// True once an address of one's own has been taken.
  Future<bool> _chooseOwn() async {
    final server = await _navigator.currentState?.push<String>(
      MaterialPageRoute(builder: (_) => ServerScreen(cloud: _cloud != null)),
    );
    // MailLess Cloud's own address is not a self-deployed one.
    if (server == null || server == _cloud?.origin) return false;
    await _use(server);
    return true;
  }

  Future<void> _start(Start start) async {
    // Backing out of the address screen returns to the choice.
    if (start == Start.ownServer && !await _chooseOwn()) return;
    await _prefs.setBool(_onboarded, true);
    setState(() => _signUp = start == Start.signUp);
  }

  Future<void> _settings(Uri origin) async {
    if (_inSettings) return;
    _inSettings = true;
    await _navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => AppSettings(
          home: origin,
          cloud: _onCloud,
          notifications: _notifications,
          onChangeServer: () =>
              _onCloud || _cloud == null ? _chooseOwn() : _use(null),
        ),
      ),
    );
    _inSettings = false;
  }

  Widget _home() {
    final token = _token;
    final cloud = _cloud;
    if (token != null && cloud != null) {
      return SetPasswordScreen(
        key: ValueKey(token),
        api: _api(cloud),
        token: token,
        onSignedIn: (cookies) async {
          await _prefs.setString(_usedLink, token);
          await _prefs.remove(_server);
          _token = null;
          await _enter(cloud, cookies);
        },
        onCancel: () => setState(() => _token = null),
      );
    }
    if (_splash != null) return const SplashScreen();
    final server = savedServer(_prefs.getString(_server));
    final origin = _origin();
    // Without a MailLess Cloud there is nowhere to be until an address is chosen.
    if (_prefs.getBool(_onboarded) != true || origin == null) {
      return OnboardingScreen(onDone: _start, cloud: cloud != null);
    }
    void leave() => server == null || cloud == null ? _chooseOwn() : _use(null);
    if (_in) {
      // A new server is a new web view, with none of the last one's history.
      return Shell(
        key: ValueKey(origin),
        home: origin,
        cloud: server == null,
        hasCloud: cloud != null,
        onSignedOut: _signedOut,
        onLeave: leave,
        onAppSettings: () => _settings(origin),
        goTo: _goTo,
      );
    }
    // The way to the other kind of server, if this build has two.
    final footer = cloud == null
        ? null
        : SwitchServer(toCloud: server != null, onTap: leave);
    return server == null
        ? CloudSignIn(
            key: ValueKey(origin),
            api: _api(origin),
            google: widget.google,
            signUp: _signUp,
            onSignedIn: (cookies) => _enter(origin, cookies),
            footer: footer,
          )
        : OwnSignIn(
            key: ValueKey(origin),
            api: _api(origin),
            cloud: cloud != null,
            google: widget.google,
            onSignedIn: (cookies) => _enter(origin, cookies),
            footer: footer,
          );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MailLess',
    debugShowCheckedModeBanner: false,
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    navigatorKey: _navigator,
    home: _home(),
  );
}
