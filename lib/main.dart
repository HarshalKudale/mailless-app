import 'package:material_ui/material_ui.dart';

import 'screens/auth.dart';
import 'screens/home.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets/common.dart';

void main() {
  // start() reads secure storage, which needs the platform channels up.
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MailLessApp(state: AppState()..start()));
}

class MailLessApp extends StatefulWidget {
  const MailLessApp({super.key, required this.state});
  final AppState state;

  @override
  State<MailLessApp> createState() => _MailLessAppState();
}

class _MailLessAppState extends State<MailLessApp> {
  final _navigator = GlobalKey<NavigatorState>();
  Stage? _last;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    super.dispose();
  }

  /// Signing out (or a session ending) closes whatever was open on top.
  void _onState() {
    if (_last == Stage.ready && widget.state.stage != Stage.ready) {
      _navigator.currentState?.popUntil((r) => r.isFirst);
    }
    _last = widget.state.stage;
  }

  @override
  Widget build(BuildContext context) => AppScope(
    state: widget.state,
    child: MaterialApp(
      title: 'MailLess',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      scaffoldMessengerKey: messengerKey,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: const _Root(),
    ),
  );
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) => switch (AppScope.of(context).stage) {
    Stage.loading => const Scaffold(body: Loading()),
    Stage.welcome => const WelcomeScreen(),
    Stage.connect => const ConnectScreen(),
    Stage.unreachable => const UnreachableScreen(),
    Stage.setup => const PasswordScreen(setup: true),
    Stage.login => const PasswordScreen(setup: false),
    Stage.ready => const HomeScreen(),
  };
}
