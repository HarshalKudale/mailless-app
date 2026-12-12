/// Signing in to your own instance.
library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../device.dart';
import '../server.dart';
import '../theme.dart';
import 'cloud.dart';
import 'page.dart';

class OwnSignIn extends StatefulWidget {
  const OwnSignIn({
    super.key,
    required this.api,
    required this.google,
    required this.onSignedIn,
    required this.footer,
    this.cloud = true,
  });

  /// Whether this build has a MailLess Cloud. Without one, an address that
  /// turns out to be one is not signed in to, so there is no Google here.
  final bool cloud;

  final Api api;
  final AskGoogle google;
  final Future<void> Function(List<String> cookies) onSignedIn;

  /// The way back to MailLess Cloud. Null in a build that has none.
  final Widget? footer;

  @override
  State<OwnSignIn> createState() => _OwnSignInState();
}

class _OwnSignInState extends State<OwnSignIn> with Sending {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _secret = TextEditingController();

  /// Null until the instance has said how it signs people in.
  Mode? _mode;
  bool _forgot = false;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _ask() => send(() async {
    final mode = (await widget.api.info()).mode;
    // Access signs people in on a page of its own, which the web view shows.
    if (mode == Mode.access) return widget.onSignedIn(const []);
    _mode = mode;
  });

  Future<void> _signIn() => send(() async {
    await widget.onSignedIn(await widget.api.signIn(_password.text));
  });

  /// A password being chosen: long enough, and typed the same twice.
  void _checkNew() {
    if (_password.text.length < shortestPassword) {
      throw ApiError('Use at least $shortestPassword characters.');
    }
    if (_password.text != _confirm.text) {
      throw ApiError('The passwords don\'t match.');
    }
  }

  Future<void> _setUp() async {
    var taken = false;
    await send(() async {
      _checkNew();
      try {
        await widget.onSignedIn(await widget.api.setUp(_password.text));
      } on ApiError catch (e) {
        if (e.code != 'already_set_up') rethrow;
        taken = true;
      }
    });
    // Someone else got there first: look again.
    if (taken && mounted) await _ask();
  }

  Future<void> _recover() => send(() async {
    if (_password.text.isNotEmpty || _confirm.text.isNotEmpty) _checkNew();
    await widget.onSignedIn(
      await widget.api.recover(_secret.text, _password.text),
    );
  });

  void _turn(bool forgot) => startOver(() {
    _forgot = forgot;
    _password.clear();
    _confirm.clear();
    _secret.clear();
  });

  List<Widget> _newPassword(String label, VoidCallback onSubmitted) => [
    Field(label, _password, secret: true, autofill: AutofillHints.newPassword),
    Field(
      'Confirm password',
      _confirm,
      secret: true,
      autofill: AutofillHints.newPassword,
      onSubmitted: onSubmitted,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final host = widget.api.origin.host;
    return switch (_mode) {
      null =>
        error == null
            ? ConnectingScreen(host: host, footer: widget.footer)
            : NoAnswerScreen(
                host: host,
                message: error!,
                busy: busy,
                onRetry: _ask,
                footer: widget.footer,
              ),
      Mode.accounts when !widget.cloud => NoAnswerScreen(
        host: host,
        message:
            'That is a MailLess Cloud address. This app connects to your own '
            'MailLess.',
        busy: busy,
        onRetry: _ask,
        footer: widget.footer,
      ),
      Mode.accounts => CloudSignIn(
        api: widget.api,
        google: widget.google,
        onSignedIn: widget.onSignedIn,
        footer: widget.footer,
      ),
      Mode.setup => SignInPage(
        server: host,
        title: 'Set up your dashboard',
        titleSize: 34,
        text: 'Choose the password you\'ll use to sign in.',
        footer: widget.footer,
        children: [
          const _Note(
            'Do it now: until a password is set, the first person to get here '
            'chooses it.',
          ),
          const SizedBox(height: 18),
          ..._newPassword('New password', _setUp),
          Failure(error),
          Submit('Set password and continue', busy: busy, onTap: _setUp),
        ],
      ),
      _ when _forgot => SignInPage(
        title: 'Reset your password',
        titleSize: 32,
        onBack: () => _turn(false),
        footer: widget.footer,
        children: [
          const _Note(
            '1.  In Cloudflare, open your Worker, then Settings → Variables '
            'and Secrets.\n'
            '2.  Add or replace a Secret named ADMIN_PASSWORD, at least '
            '$shortestPassword characters, and deploy.\n'
            '3.  Enter it here. To change your password too, fill in a new one.',
            plain: true,
          ),
          const SizedBox(height: 18),
          Field('ADMIN_PASSWORD', _secret, secret: true),
          ..._newPassword('New password (optional)', _recover),
          Failure(error),
          Submit('Sign in', busy: busy, onTap: _recover),
          TextButton(
            onPressed: () => _turn(false),
            child: const Text('Back to sign in'),
          ),
        ],
      ),
      _ => SignInPage(
        server: host,
        title: 'Sign in',
        text: 'Your own post office.',
        footer: widget.footer,
        children: [
          Field(
            'Password',
            _password,
            secret: true,
            autofill: AutofillHints.password,
            onSubmitted: _signIn,
          ),
          Failure(error),
          Submit('Sign in', busy: busy, onTap: _signIn),
          TextButton(
            onPressed: () => _turn(true),
            child: const Text('Forgot password?'),
          ),
        ],
      ),
    };
  }
}

/// Something to read before the form: a warning, or what to do first.
class _Note extends StatelessWidget {
  const _Note(this.text, {this.plain = false});
  final String text;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: plain ? p.paper : p.tint,
        border: plain ? Border.all(color: p.line) : null,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(text, style: const TextStyle(fontSize: 14)),
    );
  }
}
