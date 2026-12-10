import 'package:material_ui/material_ui.dart';

import '../api/client.dart';
import '../state.dart';
import '../widgets/common.dart';

class _Card extends StatelessWidget {
  const _Card({
    required this.icon,
    required this.title,
    required this.text,
    required this.children,
  });
  final IconData icon;
  final String title, text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.colors.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: context.colors.onPrimary),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: context.text.headlineSmall!.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  text,
                  style: context.text.bodyMedium!.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                ...spaced(children),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// First launch: sign in to MailLess Cloud, or take the address of your own instance.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || _email.text.trim().isEmpty || _password.text.isEmpty) return;
    final app = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await app.signInToCloud(_email.text, _password.text);
    } on ApiError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return _Card(
      icon: Icons.mail_outline,
      title: 'MailLess',
      text: 'Forms and webhooks, in your pocket. Sign in to get started.',
      children: [
        if (app.problem != null) Note(child: Text(app.problem!)),
        AutofillGroup(
          child: Column(
            children: spaced([
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _signIn(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  errorText: _error,
                  errorMaxLines: 3,
                ),
              ),
            ]),
          ),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _signIn,
          icon: _busy
              ? const Spinner()
              : const Icon(Icons.arrow_forward, size: 18),
          label: const Text('Sign in'),
        ),
        // Accounts are made, and passwords set, through a link on the website.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () => openLink('${app.cloudAddress}/signup'),
              child: const Text('Create an account'),
            ),
            TextButton(
              onPressed: () => openLink('${app.cloudAddress}/reset'),
              child: const Text('Forgot password?'),
            ),
          ],
        ),
        const Divider(),
        TextButton(
          onPressed: _busy ? null : app.chooseOwnServer,
          child: const Text('Use my own server'),
        ),
      ],
    );
  }
}

/// A self-hosted instance: which address is this app for?
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final _url = TextEditingController(
    text: AppScope.read(context).serverUrl ?? '',
  );
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).connect(_url.text);
    } on FormatException catch (e) {
      _error = e.message;
    } on ApiError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _Card(
    icon: Icons.mail_outline,
    title: 'MailLess',
    text: 'Enter the address of your own MailLess dashboard.',
    children: [
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        autocorrect: false,
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => _connect(),
        decoration: InputDecoration(
          labelText: 'Domain or URL',
          hintText: 'mail.example.com',
          errorText: _error,
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      ),
      FilledButton.icon(
        onPressed: _busy ? null : _connect,
        icon: _busy
            ? const Spinner()
            : const Icon(Icons.arrow_forward, size: 18),
        label: const Text('Connect'),
      ),
      TextButton(
        onPressed: _busy ? null : AppScope.read(context).chooseCloud,
        child: const Text('Back to MailLess Cloud'),
      ),
    ],
  );
}

class UnreachableScreen extends StatelessWidget {
  const UnreachableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return _Card(
      icon: Icons.cloud_off,
      title: 'Can\'t sign in',
      text: '${app.problem ?? ''}\n\n${app.serverUrl ?? ''}',
      children: [
        FilledButton(
          onPressed: app.checkSession,
          child: const Text('Try again'),
        ),
        OutlinedButton(
          onPressed: app.forgetServer,
          child: Text(
            app.isCloud ? 'Back to sign in' : 'Use a different address',
          ),
        ),
      ],
    );
  }
}

/// Sign in, or choose the password when nobody has claimed the instance yet.
class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key, required this.setup});
  final bool setup;
  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final password = _password.text;
    if (password.isEmpty) return;
    if (widget.setup && password.length < 12) {
      return setState(() => _error = 'Use at least 12 characters.');
    }
    if (widget.setup && password != _confirm.text) {
      return setState(() => _error = 'The passwords don\'t match.');
    }
    final app = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      widget.setup ? await app.setUp(password) : await app.signIn(password);
    } on ApiError catch (e) {
      // Someone else set it up first: look again.
      if (e.code == 'already_set_up') return app.checkSession();
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return _Card(
      icon: widget.setup ? Icons.key : Icons.lock_outline,
      title: widget.setup ? 'Set up your dashboard' : 'Sign in',
      text: widget.setup
          ? 'Choose the password you\'ll use to sign in. Do it now: until a password is set, the first person to get here chooses it.'
          : app.serverUrl ?? '',
      children: [
        if (!widget.setup && app.problem != null)
          Note(child: Text(app.problem!)),
        AutofillGroup(
          child: Column(
            children: spaced([
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: [
                  widget.setup
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                textInputAction: widget.setup
                    ? TextInputAction.next
                    : TextInputAction.go,
                onSubmitted: widget.setup ? null : (_) => _submit(),
                decoration: InputDecoration(
                  labelText: widget.setup ? 'New password' : 'Password',
                  errorText: widget.setup ? null : _error,
                ),
              ),
              if (widget.setup)
                TextField(
                  controller: _confirm,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: 'Confirm password',
                    errorText: _error,
                  ),
                ),
            ]),
          ),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const Spinner()
              : const Icon(Icons.arrow_forward, size: 18),
          label: Text(widget.setup ? 'Set password and continue' : 'Sign in'),
        ),
        TextButton(
          onPressed: app.forgetServer,
          child: const Text('Use a different address'),
        ),
      ],
    );
  }
}
