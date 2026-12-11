import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'ui.dart';

/// Shown once, before Android's own question, so there is something to say yes
/// to. Pops true for yes.
class AskNotifications extends StatelessWidget {
  const AskNotifications({super.key});

  @override
  Widget build(BuildContext context) {
    final badge = Mark(size: 38);
    return AirScreen(
      child: Fill(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
        children: [
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
            decoration: BoxDecoration(
              color: context.paint.ink,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                Arrive(
                  after: 200,
                  from: -28,
                  child: Letter(
                    badge: badge,
                    who: 'Priya Nair',
                    when: 'now',
                    subject: 'Quote for 40 chairs',
                    preview: 'Contact form',
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Arrive(
                    after: 500,
                    from: -28,
                    child: Opacity(
                      opacity: .75,
                      child: Letter(
                        badge: badge,
                        who: 'Relay failed',
                        when: '06:00',
                        preview: 'Slack didn\'t take “Invoice run stopped”',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 36),
          Text('Hear the post arrive.', style: headline(context)),
          const SizedBox(height: 10),
          Text(
            'A notification for new messages, and when a relay fails. Choose '
            'which inboxes in App settings.',
            style: TextStyle(fontSize: 17, color: context.paint.muted),
          ),
          const Spacer(),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn on notifications'),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }
}
