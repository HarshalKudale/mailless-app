import 'package:material_ui/material_ui.dart';

import 'addresses.dart';
import 'api.dart';
import 'sign_in/page.dart';
import 'theme.dart';
import 'ui.dart';

/// Throws unless the address answers as a MailLess, so a typo doesn't take a
/// password to some other site.
Future<void> answersAsMailLess(Uri origin) => Api(origin).info();

/// The address of a self-hosted MailLess. Pops with its origin.
class ServerScreen extends StatefulWidget {
  const ServerScreen({
    super.key,
    this.check = answersAsMailLess,
    this.cloud = true,
  });
  final Future<void> Function(Uri origin) check;

  /// Whether this build has a MailLess Cloud to offer instead.
  final bool cloud;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> with Sending {
  final _address = TextEditingController();

  /// Set while the address is being asked, and after it didn't answer.
  String? _host, _silent;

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
    setState(() {
      _host = Uri.parse(origin).host;
      _silent = null;
    });
    try {
      await widget.check(Uri.parse(origin));
    } on ApiError catch (e) {
      _silent = e.message;
      return;
    } catch (_) {
      _silent = 'That didn\'t work. Try again.';
      return;
    }
    if (mounted) Navigator.pop(context, origin);
  });

  void _change() => startOver(() => _host = _silent = null);

  @override
  Widget build(BuildContext context) {
    final host = _host;
    if (host != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !busy) _change();
        },
        child: _silent == null
            ? ConnectingScreen(host: host, onBack: busy ? null : _change)
            : NoAnswerScreen(
                host: host,
                message: _silent!,
                busy: busy,
                onRetry: _connect,
                onBack: _change,
              ),
      );
    }
    return SignInPage(
      title: 'Self deployed',
      text: 'Enter the address of your own MailLess dashboard.',
      onBack: () => Navigator.pop(context),
      footer: widget.cloud
          ? SwitchServer(toCloud: true, onTap: () => Navigator.pop(context))
          : null,
      children: [
        Field(
          'Domain or URL',
          _address,
          hint: 'mail.example.com',
          help:
              'The address you open your dashboard at, such as a workers.dev '
              'one.',
          keyboard: TextInputType.url,
          onSubmitted: _connect,
        ),
        Failure(error),
        Submit('Connect', busy: busy, onTap: _connect),
      ],
    );
  }
}

/// Waiting for a server to say who it is.
class ConnectingScreen extends StatelessWidget {
  const ConnectingScreen({
    super.key,
    required this.host,
    this.onBack,
    this.footer,
  });
  final String host;
  final VoidCallback? onBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => AirScreen(
    child: Column(
      children: [
        BrandBar(onBack: onBack),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tile(Icons.smartphone, size: 56),
                  SizedBox(width: 14),
                  Sending$(width: 96),
                  SizedBox(width: 14),
                  Tile(Icons.dns_outlined, size: 56),
                ],
              ),
              const SizedBox(height: 18),
              Text('Connecting', style: headline(context, 28)),
              const SizedBox(height: 10),
              Text(
                host,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: mono,
                  fontSize: 13,
                  color: context.paint.muted,
                ),
              ),
              const SizedBox(height: 72),
            ],
          ),
        ),
        ?footer,
      ],
    ),
  );
}

class NoAnswerScreen extends StatelessWidget {
  const NoAnswerScreen({
    super.key,
    required this.host,
    required this.message,
    required this.busy,
    required this.onRetry,
    this.onBack,
    this.footer,
  });
  final String host, message;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback? onBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => AirScreen(
    child: Column(
      children: [
        BrandBar(onBack: onBack),
        Expanded(
          child: Fill(
            children: [
              const Spacer(),
              const Center(child: Stamp('NO\nANSWER')),
              const SizedBox(height: 30),
              Text(
                'Couldn\'t reach it.',
                textAlign: TextAlign.center,
                style: headline(context, 30),
              ),
              const SizedBox(height: 10),
              Text(
                // The headline has said the first half of this one.
                message.replaceFirst('Couldn\'t reach it. ', ''),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, color: context.paint.muted),
              ),
              const SizedBox(height: 16),
              Center(child: ServerChip(host, reachable: false)),
              const Spacer(),
              Submit('Try again', busy: busy, onTap: onRetry),
              if (onBack != null)
                TextButton(
                  onPressed: onBack,
                  child: const Text('Change the address'),
                ),
            ],
          ),
        ),
        ?footer,
      ],
    ),
  );
}
