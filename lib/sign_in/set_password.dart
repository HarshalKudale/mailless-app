/// Where the emailed link lands.
library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'page.dart';

class SetPasswordScreen extends StatefulWidget {
  const SetPasswordScreen({
    super.key,
    required this.api,
    required this.token,
    required this.onSignedIn,
    required this.onCancel,
  });

  final Api api;
  final String token;
  final Future<void> Function(List<String> cookies) onSignedIn;
  final VoidCallback onCancel;

  @override
  State<SetPasswordScreen> createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends State<SetPasswordScreen> with Sending {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() => send(() async {
    await widget.onSignedIn(
      await widget.api.setPasswordFromLink(widget.token, _password.text),
    );
  });

  @override
  Widget build(BuildContext context) => SignInPage(
    title: 'One last thing.',
    text: 'Choose a password for your account.',
    onBack: widget.onCancel,
    children: [
      Field(
        'New password',
        _password,
        secret: true,
        help: 'At least $shortestPassword characters.',
        autofill: AutofillHints.newPassword,
        onSubmitted: _save,
      ),
      Failure(error),
      Submit('Save and sign in', busy: busy, onTap: _save),
      TextButton(
        onPressed: widget.onCancel,
        child: const Text('Back to sign in'),
      ),
    ],
  );
}
