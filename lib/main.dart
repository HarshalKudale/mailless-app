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
    this.send = sendOverHttp,
    this.google = askGoogle,
    this.splash = const Duration(milliseconds: 1100),
  });

  final SharedPreferences prefs;

  /// Links that open the app.
  final Stream<Uri> links;
  final Push push;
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
  final _cloud = cloudOrigin();
  late final _notifications = Notifications(_prefs, widget.push, _api(_cloud));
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
  bool get _onCloud => savedServer(_prefs.getString(_server)) == null;

  @override
  void initState() {
    super.initState();
    if (!_in && widget.splash > Duration.zero) {
      _splash = Timer(widget.splash, () => setState(() => _splash = null));
    }
    _subscriptions.addAll([
      widget.links.listen((link) {
        final token = passwordToken(link, _cloud);
        if (token == null || token == _prefs.getString(_usedLink)) return;
        _navigator.currentState?.popUntil((route) => route.isFirst);
        setState(() => _token = token);
      }),
      widget.push.tapped.listen(_tapped),
      widget.push.tokens.listen((_) => _sync()),
    ]);
    _life = AppLifecycleListener(onResume: _sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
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

  /// Notifications are for whoever is signed in to MailLess Cloud, and nobody
  /// else.
  Future<void> _sync() async {
    await (_in && _onCloud ? _notifications.sync() : _notifications.forget());
  }

  /// After opening or signing in: the question about notifications, if it hasn't
  /// been put, then telling the service.
  Future<void> _settle() async {
    if (_in && _onCloud && await _notifications.worthAsking()) {
      if (!mounted || !_in || !_onCloud) return;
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
    if (!_in || !_onCloud) return;
    if (!_id.hasMatch(about.inbox) || !_id.hasMatch(about.message)) return;
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _goTo.value = _cloud.resolve(
      '/mail/inbox/${about.inbox}?m=${about.message}',
    );
  }

  Future<void> _use(String? server) async {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    await _prefs.setBool(_signedIn, false);
    server == null
        ? await _prefs.remove(_server)
        : await _prefs.setString(_server, server);
    _goTo.value = null;
    setState(() => _signUp = false);
    unawaited(_sync());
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
      MaterialPageRoute(builder: (_) => const ServerScreen()),
    );
    // MailLess Cloud's own address is not a self-deployed one.
    if (server == null || server == _cloud.origin) return false;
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
          onChangeServer: () => _onCloud ? _chooseOwn() : _use(null),
        ),
      ),
    );
    _inSettings = false;
  }

  Widget _home() {
    final token = _token;
    if (token != null) {
      return SetPasswordScreen(
        key: ValueKey(token),
        api: _api(_cloud),
        token: token,
        onSignedIn: (cookies) async {
          await _prefs.setString(_usedLink, token);
          await _prefs.remove(_server);
          _token = null;
          await _enter(_cloud, cookies);
        },
        onCancel: () => setState(() => _token = null),
      );
    }
    if (_splash != null) return const SplashScreen();
    if (_prefs.getBool(_onboarded) != true) {
      return OnboardingScreen(onDone: _start);
    }
    final server = savedServer(_prefs.getString(_server));
    final origin = server == null ? _cloud : Uri.parse(server);
    void leave() => server == null ? _chooseOwn() : _use(null);
    if (_in) {
      // A new server is a new web view, with none of the last one's history.
      return Shell(
        key: ValueKey(origin),
        home: origin,
        cloud: server == null,
        onSignedOut: _signedOut,
        onLeave: leave,
        onAppSettings: () => _settings(origin),
        goTo: _goTo,
      );
    }
    final footer = SwitchServer(toCloud: server != null, onTap: leave);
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
