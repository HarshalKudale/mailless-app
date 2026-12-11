import 'package:material_ui/material_ui.dart';

const _points = [
  (Icons.inbox_outlined, 'Forms and webhooks arrive in one inbox'),
  (Icons.shortcut, 'Sent on to wherever you actually look'),
  (Icons.cloud_outlined, 'Hosted for you, or on your own Cloudflare'),
];

/// First launch.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.mail_outline,
                        size: 28,
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'MailLess',
                    style: theme.textTheme.headlineLarge!.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final (icon, text) in _points)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Icon(icon, color: theme.colorScheme.primary),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(text, style: theme.textTheme.bodyLarge),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: onDone,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('Get started'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
