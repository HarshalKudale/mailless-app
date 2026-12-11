import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addresses.dart';
import 'api.dart';
import 'browsing.dart';
import 'device.dart';
import 'onboarding.dart';
import 'server.dart';
import 'shell.dart';
import 'sign_in/cloud.dart';
import 'sign_in/own.dart';
import 'sign_in/set_password.dart';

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
    ),
  );
}

const _corners = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(11)),
);

ThemeData _theme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  const orange = Color(0xFFBD4604);
  final paper = dark ? const Color(0xFF0A0A0A) : const Color(0xFFF8F7F5);
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: orange,
      brightness: brightness,
    ).copyWith(primary: orange, onPrimary: Colors.white, surface: paper),
    scaffoldBackgroundColor: paper,
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: _corners,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        foregroundColor: dark ? Colors.white : Colors.black87,
        shape: _corners,
      ),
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
    this.send = sendOverHttp,
    this.google = askGoogle,
  });

  final SharedPreferences prefs;

  /// Links that open the app.
  final Stream<Uri> links;
  final Send send;
  final AskGoogle google;

  @override
  State<MailLessApp> createState() => _MailLessAppState();
}

class _MailLessAppState extends State<MailLessApp> {
  SharedPreferences get _prefs => widget.prefs;
  final _navigator = GlobalKey<NavigatorState>();
  final _cloud = Uri.parse(cloudUrl);
  StreamSubscription<Uri>? _links;

  /// From an emailed link that is waiting for a password.
  String? _token;

  @override
  void initState() {
    super.initState();
    _links = widget.links.listen((link) {
      final token = passwordToken(link, _cloud);
      if (token == null || token == _prefs.getString(_usedLink)) return;
      _navigator.currentState?.popUntil((route) => route.isFirst);
      setState(() => _token = token);
    });
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  Api _api(Uri origin) => Api(origin, send: widget.send);

  Future<void> _use(String? server) async {
    await _prefs.setBool(_signedIn, false);
    server == null
        ? await _prefs.remove(_server)
        : await _prefs.setString(_server, server);
    setState(() {});
  }

  Future<void> _enter(Uri origin, List<String> cookies) async {
    await keepCookies(origin, cookies);
    // The keyboard goes with the form, and a password manager may offer to save.
    FocusManager.instance.primaryFocus?.unfocus();
    TextInput.finishAutofillContext();
    await _prefs.setBool(_onboarded, true);
    await _prefs.setBool(_signedIn, true);
    setState(() {});
  }

  Future<void> _signedOut() async {
    await _prefs.setBool(_signedIn, false);
    setState(() {});
  }

  Future<void> _chooseOwn() async {
    final server = await _navigator.currentState?.push<String>(
      MaterialPageRoute(builder: (_) => const ServerScreen()),
    );
    // MailLess Cloud's own address is not a self-deployed one.
    if (server != null && server != _cloud.origin) await _use(server);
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
    if (_prefs.getBool(_onboarded) != true) {
      return OnboardingScreen(
        onDone: () async {
          await _prefs.setBool(_onboarded, true);
          setState(() {});
        },
      );
    }
    final server = _prefs.getString(_server);
    final origin = server == null ? _cloud : Uri.parse(server);
    void leave() => server == null ? _chooseOwn() : _use(null);
    if (_prefs.getBool(_signedIn) == true) {
      // A new server is a new web view, with none of the last one's history.
      return Shell(
        key: ValueKey(origin),
        home: origin,
        cloud: server == null,
        onSignedOut: _signedOut,
        onLeave: leave,
      );
    }
    final footer = TextButton(
      onPressed: leave,
      child: Text(server == null ? 'Use self deployed' : 'Use MailLess Cloud'),
    );
    return server == null
        ? CloudSignIn(
            key: ValueKey(origin),
            api: _api(origin),
            google: widget.google,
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
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    navigatorKey: _navigator,
    home: _home(),
  );
}
