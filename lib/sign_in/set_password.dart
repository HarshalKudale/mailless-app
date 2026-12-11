/// Where the emailed link lands.
library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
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
        autofill: AutofillHints.newPassword,
        onSubmitted: _save,
      ),
      _Length(_password),
      Failure(error),
      Submit('Save and sign in', busy: busy, onTap: _save),
      TextButton(
        onPressed: widget.onCancel,
        child: const Text('Back to sign in'),
      ),
    ],
  );
}

/// How far a password is from being long enough.
class _Length extends StatelessWidget {
  const _Length(this.password);
  final TextEditingController password;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: password,
    builder: (context, value, _) {
      final p = context.paint;
      final enough = value.text.length >= shortestPassword;
      final thirds = (value.text.length * 3 / shortestPassword).floor();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: Container(
                      height: 5,
                      margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: i < thirds
                            ? (enough ? p.ok : p.primary)
                            : p.line,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'At least $shortestPassword characters.'
              '${enough ? ' Long enough.' : ''}',
              style: TextStyle(fontSize: 13, color: p.muted),
            ),
          ],
        ),
      );
    },
  );
}
