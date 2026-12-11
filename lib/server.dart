import 'package:material_ui/material_ui.dart';

import 'addresses.dart';
import 'api.dart';
import 'sign_in/page.dart';

/// Throws unless the address answers as a MailLess, so a typo doesn't take a
/// password to some other site.
Future<void> answersAsMailLess(Uri origin) => Api(origin).info();

/// The address of a self-hosted MailLess. Pops with its origin.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, this.check = answersAsMailLess});
  final Future<void> Function(Uri origin) check;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> with Sending {
  final _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() => send(() async {
    final String origin;
    try {
      origin = normalizeServerUrl(_address.text);
    } on FormatException catch (e) {
      throw ApiError(e.message);
    }
    await widget.check(Uri.parse(origin));
    if (mounted) Navigator.pop(context, origin);
  });

  @override
  Widget build(BuildContext context) => SignInPage(
    title: 'Self deployed',
    text: 'Enter the address of your own MailLess dashboard.',
    children: [
      Field(
        'Domain or URL',
        _address,
        hint: 'mail.example.com',
        keyboard: TextInputType.url,
        onSubmitted: _connect,
      ),
      Failure(error),
      Submit('Connect', busy: busy, onTap: _connect),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Back'),
      ),
    ],
  );
}
