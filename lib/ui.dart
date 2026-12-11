/// The pieces the app's screens are drawn with: the airmail edge, the mark, the
/// letters.
library;

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Whether things may move. Off when the phone asks for less motion.
bool moves(BuildContext context) => !MediaQuery.disableAnimationsOf(context);

/// As wide as the app's screens get: a column of 440 with its margins, so a
/// tablet doesn't stretch them.
const widest = 488.0;

/// A screen of the app's own: the airmail edge, then [child]. The status and
/// navigation bars take the page's colour.
class AirScreen extends StatelessWidget {
  const AirScreen({super.key, required this.child, this.edgeAtBottom = false});
  final Widget child;
  final bool edgeAtBottom;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: p.bg,
          ),
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              if (!edgeAtBottom) const AirEdge(),
              Expanded(
                child: Align(
                  child: SizedBox(width: widest, child: child),
                ),
              ),
              if (edgeAtBottom) const AirEdge(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The slanted red and blue of an airmail envelope.
class AirPainter extends CustomPainter {
  const AirPainter(this.first, this.second, {this.gap});
  final Color first, second;

  /// Between the stripes. Left clear when null.
  final Color? gap;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    if (gap != null) canvas.drawRect(Offset.zero & size, Paint()..color = gap!);
    // Along the diagonal: 14 of one colour, 8 clear, 14 of the other, 8 clear.
    const stripe = 14 * sqrt2, space = 8 * sqrt2, period = 2 * (stripe + space);
    for (var x = -size.height; x < size.width; x += period) {
      for (final (from, colour) in [(0.0, first), (stripe + space, second)]) {
        final left = x + from;
        canvas.drawPath(
          Path()
            ..moveTo(left, size.height)
            ..lineTo(left + size.height, 0)
            ..lineTo(left + size.height + stripe, 0)
            ..lineTo(left + stripe, size.height)
            ..close(),
          Paint()..color = colour,
        );
      }
    }
  }

  @override
  bool shouldRepaint(AirPainter old) =>
      old.first != first || old.second != second || old.gap != gap;
}

class AirEdge extends StatelessWidget {
  const AirEdge({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 8,
      width: double.infinity,
      child: CustomPaint(
        painter: AirPainter(context.paint.primary, context.paint.blue),
      ),
    ),
  );
}

/// A card edged like an airmail envelope.
class Envelope extends StatelessWidget {
  const Envelope({super.key, required this.child, this.tilt = -1.5});
  final Widget child;

  /// Degrees.
  final double tilt;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Transform.rotate(
      angle: tilt * pi / 180,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: AirPainter(p.primary, p.blue, gap: p.paper),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.paper,
                borderRadius: BorderRadius.circular(8),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The envelope of the app's icon, drawn as the website draws it.
class MailGlyph extends StatelessWidget {
  const MailGlyph(this.size, {super.key, required this.color, this.stroke = 2});
  final double size, stroke;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MailPainter(color, stroke),
  );
}

class _MailPainter extends CustomPainter {
  const _MailPainter(this.color, this.stroke);
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromLTRBR(3, 5, 21, 19, const Radius.circular(2)),
      pen,
    );
    canvas.drawPath(
      Path()
        ..moveTo(3, 7)
        ..lineTo(12, 13)
        ..lineTo(21, 7),
      pen,
    );
  }

  @override
  bool shouldRepaint(_MailPainter old) =>
      old.color != color || old.stroke != stroke;
}

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.paint.primary,
      borderRadius: BorderRadius.circular(size / 4),
    ),
    child: MailGlyph(size * .56, color: context.paint.onPrimary),
  );
}

/// The top of a screen: Back where there is somewhere to go, then the name.
class BrandBar extends StatelessWidget {
  const BrandBar({super.key, this.onBack, this.title, this.trailing});
  final VoidCallback? onBack;

  /// Instead of the mark and the name.
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72,
    child: Padding(
      padding: EdgeInsets.only(left: onBack == null ? 24 : 12, right: 12),
      child: Row(
        children: [
          if (onBack != null) ...[
            IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
            ),
            const SizedBox(width: 4),
          ],
          if (title == null) ...[
            const Mark(),
            const SizedBox(width: 10),
            const Text(
              'MailLess',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ] else
            Text(title!, style: headline(context, 22)),
          const Spacer(),
          ?trailing,
        ],
      ),
    ),
  );
}

/// Content that fills the screen when it is short and scrolls when it isn't, so
/// a [Spacer] in it works either way.
class Fill extends StatelessWidget {
  const Fill({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(24, 0, 24, 24),
  });
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          // Narrowed outside [IntrinsicHeight], so text is measured at the
          // width it will have.
          constraints: BoxConstraints(
            maxWidth: widest,
            minHeight: box.maxHeight,
          ),
          child: IntrinsicHeight(
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Arrives: fades in from a little below, or lands from above.
class Arrive extends StatelessWidget {
  const Arrive({
    super.key,
    required this.child,
    this.after = 0,
    this.from = 12,
  });
  final Widget child;

  /// Milliseconds before it starts.
  final int after;

  /// How far off it starts; negative is above.
  final double from;

  @override
  Widget build(BuildContext context) {
    if (!moves(context)) return child;
    const length = 500;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: length + after),
      curve: Interval(
        after / (length + after),
        1,
        curve: const Cubic(.2, 0, 0, 1),
      ),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, from * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A thin bar with something travelling along it: the app is waiting.
class Sending$ extends StatefulWidget {
  const Sending$({super.key, this.width = 132});
  final double width;

  @override
  State<Sending$> createState() => _SendingState();
}

class _SendingState extends State<Sending$>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    moves(context) ? _run.repeat() : _run.stop();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    final part = widget.width * .4;
    return Semantics(
      label: 'Loading',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: widget.width,
          height: 6,
          color: p.line,
          child: AnimatedBuilder(
            animation: _run,
            builder: (context, _) => Stack(
              children: [
                Positioned(
                  left:
                      -part +
                      (widget.width + part) *
                          Curves.easeInOut.transform(_run.value),
                  top: 0,
                  bottom: 0,
                  width: part,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A rubber stamp, for what didn't get there.
class Stamp extends StatelessWidget {
  const Stamp(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final bad = context.paint.bad;
    final stamp = Transform.rotate(
      angle: -14 * pi / 180,
      child: Container(
        width: 116,
        height: 116,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: bad),
        ),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: bad),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: mono,
              fontSize: 13,
              height: 1.3,
              fontWeight: FontWeight.w500,
              color: bad,
            ),
          ),
        ),
      ),
    );
    if (!moves(context)) return stamp;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: const Cubic(.2, .9, .3, 1.1),
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: 1.8 - .8 * t, child: child),
      ),
      child: stamp,
    );
  }
}

/// A server's address, with whether it answers.
class ServerChip extends StatelessWidget {
  const ServerChip(this.host, {super.key, this.reachable = true});
  final String host;
  final bool reachable;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: p.paper,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Dot(reachable ? p.ok : p.bad),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              host,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: mono, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 8});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// An icon on a soft square.
class Tile extends StatelessWidget {
  const Tile(this.icon, {super.key, this.size = 44, this.onPrimary = false});
  final IconData icon;
  final double size;

  /// On the primary colour rather than on the page.
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: onPrimary ? p.onPrimary.withValues(alpha: .18) : p.tint,
        borderRadius: BorderRadius.circular(size * .28),
      ),
      child: Icon(
        icon,
        size: size / 2,
        color: onPrimary ? p.onPrimary : p.primary,
      ),
    );
  }
}

/// A large thing to pick: an icon, a name, a line about it.
class Choice extends StatelessWidget {
  const Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.first = false,
  });
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;

  /// The one most people want.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    final colour = first ? p.onPrimary : p.fg;
    return Material(
      color: first ? p.primary : p.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: first ? p.primary : p.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Tile(icon, onPrimary: first),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colour,
                      ),
                    ),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: colour.withValues(alpha: .9),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: colour),
            ],
          ),
        ),
      ),
    );
  }
}

/// The way to the other kind of server, at the foot of a sign-in screen.
class SwitchServer extends StatelessWidget {
  const SwitchServer({
    super.key,
    required this.toCloud,
    required this.onTap,
    this.text,
  });
  final bool toCloud;
  final VoidCallback onTap;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Tile(
                  toCloud ? Icons.cloud_outlined : Icons.dns_outlined,
                  size: 36,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        toCloud ? 'Use MailLess Cloud' : 'Use self deployed',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        text ??
                            (toCloud
                                ? 'No server of your own needed'
                                : 'Sign in to your own MailLess'),
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A message as the website shows one arriving: always on light paper.
class Letter extends StatelessWidget {
  const Letter({
    super.key,
    required this.badge,
    required this.who,
    required this.when,
    this.subject,
    required this.preview,
  });
  final Widget badge;
  final String who, when, preview;
  final String? subject;

  @override
  Widget build(BuildContext context) {
    const fg = Color(0xFF201914), muted = Color(0xFF60564E);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDFA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: fg, fontSize: 14, height: 1.4),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            badge,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          who,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        when,
                        style: const TextStyle(
                          fontFamily: mono,
                          fontSize: 11,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  if (subject != null)
                    Text(
                      subject!,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  Text(
                    preview,
                    maxLines: 2,
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Initials extends StatelessWidget {
  const Initials(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    ),
  );
}
