import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'ui.dart';

/// What was picked on the last page.
enum Start { signUp, signIn, ownServer }

/// First launch: what it is, then where your mail is to live.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone, this.cloud = true});
  final void Function(Start) onDone;

  /// Whether this build has a MailLess Cloud. Without one, the last page is the
  /// way to your own.
  final bool cloud;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) => moves(context)
      ? _pages.animateToPage(
          page,
          duration: const Duration(milliseconds: 350),
          curve: const Cubic(.2, 0, 0, 1),
        )
      : _pages.jumpToPage(page);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _page == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _go(_page - 1);
    },
    child: AirScreen(
      child: Column(
        children: [
          BrandBar(
            trailing: _page == 2
                ? null
                : TextButton(
                    onPressed: () => _go(2),
                    child: const Text('Skip'),
                  ),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (page) => setState(() => _page = page),
              children: [
                const _Told(
                  picture: _Delivery(),
                  title: 'Every form lands in one inbox.',
                  text: 'Contact forms and webhooks, kept where you can read them.',
                ),
                const _Told(
                  picture: _Relays(),
                  title: 'Sent on to where you actually look.',
                  text: 'Every message, or only the ones your rules pick.',
                ),
                _Where(widget.onDone, cloud: widget.cloud),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Pips(_page),
                const SizedBox(height: 18),
                _page == 2
                    ? widget.cloud
                          ? OutlinedButton(
                              onPressed: () => widget.onDone(Start.signIn),
                              child: const Text('I already have an account'),
                            )
                          : const SizedBox(height: 40)
                    : FilledButton(
                        onPressed: () => _go(_page + 1),
                        child: const Text('Next'),
                      ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Pips extends StatelessWidget {
  const _Pips(this.at);
  final int at;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Step ${at + 1} of 3',
    child: Row(
      children: [
        for (var i = 0; i < 3; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.only(right: 6),
            width: i == at ? 28 : 8,
            height: 6,
            decoration: BoxDecoration(
              color: i == at ? context.paint.primary : context.paint.line,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
      ],
    ),
  );
}

/// A picture over what it says.
class _Told extends StatelessWidget {
  const _Told({required this.picture, required this.title, required this.text});
  final Widget picture;
  final String title, text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Shrunk on a short phone rather than cut off.
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(width: box.maxWidth, child: picture),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(title, style: headline(context, 34)),
        const SizedBox(height: 10),
        Text(text, style: TextStyle(fontSize: 17, color: context.paint.muted)),
      ],
    ),
  );
}

class _Delivery extends StatelessWidget {
  const _Delivery();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
    decoration: BoxDecoration(
      color: context.paint.ink,
      borderRadius: BorderRadius.circular(24),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Arrive(
          after: 100,
          from: -28,
          child: Letter(
            badge: Initials('PN', Color(0xFFFFCCB8)),
            who: 'Priya Nair',
            when: '09:12',
            subject: 'Quote for 40 chairs',
            preview: 'We are fitting out a new studio in March…',
          ),
        ),
        SizedBox(height: 12),
        Padding(
          padding: EdgeInsets.only(left: 18),
          child: Arrive(
            after: 350,
            from: -28,
            child: Letter(
              badge: Initials('BW', Color(0xFFBDDAFF)),
              who: 'billing-worker',
              when: '06:00',
              subject: 'Invoice run stopped',
              preview: '3 invoices were not sent',
            ),
          ),
        ),
        SizedBox(height: 12),
        Arrive(
          after: 600,
          from: -28,
          child: Letter(
            badge: Initials('GH', Color(0xFFBAECCA)),
            who: 'GitHub',
            when: '02:47',
            subject: 'Issue opened: Sign-in loops',
            preview: 'example/site #12',
          ),
        ),
        SizedBox(height: 18),
        Arrive(
          after: 900,
          child: Text(
            '3 delivered. 0 lost.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: mono,
              fontSize: 12,
              color: Color(0xFFF3AD66),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Relays extends StatelessWidget {
  const _Relays();

  static const _to = [
    (Icons.mail_outline, 'Email'),
    (Icons.tag, 'Slack'),
    (Icons.send_outlined, 'Telegram'),
    (Icons.chat_bubble_outline, 'Discord'),
    (Icons.notifications_none, 'ntfy'),
    (Icons.code, 'Webhook'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    Widget relay((IconData, String) to) => Expanded(
      child: Container(
        margin: const EdgeInsets.all(5),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: p.paper,
          border: Border.all(color: p.line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Icon(to.$1, size: 22),
            const SizedBox(height: 6),
            Text(
              to.$2,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        Arrive(
          from: -28,
          child: Envelope(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'From your contact form',
                          style: TextStyle(fontSize: 12, color: p.muted),
                        ),
                      ),
                      Text(
                        '09:12',
                        style: TextStyle(
                          fontFamily: mono,
                          fontSize: 12,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Quote for 40 chairs', style: headline(context, 20)),
                  Text(
                    'Priya Nair',
                    style: TextStyle(fontSize: 14, color: p.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: 52,
          width: double.infinity,
          child: CustomPaint(painter: _Branches(p.primary)),
        ),
        Arrive(
          after: 400,
          child: Column(
            children: [
              Row(children: [for (final to in _to.take(3)) relay(to)]),
              Row(children: [for (final to in _to.skip(3)) relay(to)]),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dashed lines from the letter down to each column of relays.
class _Branches extends CustomPainter {
  const _Branches(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    void dashed(Offset from, Offset to) {
      final length = (to - from).distance;
      final step = (to - from) / length;
      for (var d = 0.0; d < length; d += 9) {
        canvas.drawLine(
          from + step * d,
          from + step * (d + 4 > length ? length : d + 4),
          pen,
        );
      }
    }

    final middle = size.width / 2, level = size.height / 2;
    dashed(Offset(middle, 2), Offset(middle, size.height - 2));
    for (final x in [size.width / 6, size.width * 5 / 6]) {
      dashed(Offset(middle, level), Offset(x, level));
      dashed(Offset(x, level), Offset(x, size.height - 2));
    }
  }

  @override
  bool shouldRepaint(_Branches old) => old.color != color;
}

class _Where extends StatelessWidget {
  const _Where(this.onDone, {required this.cloud});
  final void Function(Start) onDone;
  final bool cloud;

  @override
  Widget build(BuildContext context) => Fill(
    children: [
      const Spacer(),
      Text(
        cloud ? 'Where does your mail live?' : 'Connect your MailLess.',
        style: headline(context),
      ),
      const SizedBox(height: 10),
      Text(
        cloud
            ? 'Hosted for you, or on your own Cloudflare. You can switch later.'
            : 'This app opens the MailLess you run on your own Cloudflare.',
        style: TextStyle(fontSize: 17, color: context.paint.muted),
      ),
      const SizedBox(height: 26),
      if (cloud) ...[
        Choice(
          first: true,
          icon: Icons.cloud_outlined,
          title: 'MailLess Cloud',
          text: 'We run it. Free to start, with Google or email.',
          onTap: () => onDone(Start.signUp),
        ),
        const SizedBox(height: 12),
      ],
      Choice(
        first: !cloud,
        icon: Icons.dns_outlined,
        title: 'Use self deployed',
        text: 'Your own MailLess, on your own account.',
        onTap: () => onDone(Start.ownServer),
      ),
      const Spacer(),
    ],
  );
}
