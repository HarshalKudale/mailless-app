import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'addresses.dart';

/// Whether an address is a MailLess, so a typo doesn't open some other site as
/// though it were. One behind Cloudflare Access answers with its sign-in.
Future<bool> answersAsMailLess(Uri origin) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(origin.resolve('/api/admin/session'));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.isRedirect) {
      final to = response.headers.value(HttpHeaders.locationHeader) ?? '';
      return Uri.tryParse(to)?.host.endsWith('.cloudflareaccess.com') ?? false;
    }
    final body = jsonDecode(await response.transform(utf8.decoder).join());
    return body is Map && body['mode'] is String && body['version'] is String;
  } on FormatException {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// The address of a self-hosted MailLess. Pops with its origin.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, this.check = answersAsMailLess});
  final Future<bool> Function(Uri origin) check;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final _address = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final origin = normalizeServerUrl(_address.text);
      if (await widget.check(Uri.parse(origin))) {
        if (mounted) Navigator.pop(context, origin);
        return;
      }
      _error = 'That address didn\'t answer like a MailLess instance.';
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Couldn\'t reach it. Check the address and your connection.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Self deployed')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Enter the address of your own MailLess dashboard.'),
          const SizedBox(height: 20),
          TextField(
            controller: _address,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _connect(),
            decoration: InputDecoration(
              labelText: 'Domain or URL',
              hintText: 'mail.example.com',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              errorText: _error,
              errorMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _connect,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: Text(_busy ? 'Connecting…' : 'Connect'),
          ),
        ],
      ),
    ),
  );
}
