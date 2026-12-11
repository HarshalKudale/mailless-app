import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addresses.dart';
import 'onboarding.dart';
import 'shell.dart';

const _onboarded = 'onboarded';

/// The address of your own instance. Absent means MailLess Cloud.
const _server = 'server';

/// So the app opens on the mail, not on a sign-in page that moves on at once.
const _signedIn = 'signed_in';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MailLessApp(prefs: await SharedPreferences.getInstance()));
}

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
  );
}

/// MailLess on a phone is its website, with just enough around it to choose
/// which MailLess that is.
class MailLessApp extends StatefulWidget {
  const MailLessApp({super.key, required this.prefs});
  final SharedPreferences prefs;

  @override
  State<MailLessApp> createState() => _MailLessAppState();
}

class _MailLessAppState extends State<MailLessApp> {
  SharedPreferences get _prefs => widget.prefs;

  Future<void> _use(String? server) async {
    if (server == _prefs.getString(_server)) return;
    await _prefs.setBool(_signedIn, false);
    server == null
        ? await _prefs.remove(_server)
        : await _prefs.setString(_server, server);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final server = _prefs.getString(_server);
    return MaterialApp(
      title: 'MailLess',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: _prefs.getBool(_onboarded) != true
          ? OnboardingScreen(
              onDone: () async {
                await _prefs.setBool(_onboarded, true);
                setState(() {});
              },
            )
          // A new server is a new web view, with none of the last one's history.
          : Shell(
              key: ValueKey(server),
              home: Uri.parse(server ?? cloudUrl),
              cloud: server == null,
              signedIn: _prefs.getBool(_signedIn) ?? false,
              onSignedIn: (value) => _prefs.setBool(_signedIn, value),
              onServer: _use,
            ),
    );
  }
}
