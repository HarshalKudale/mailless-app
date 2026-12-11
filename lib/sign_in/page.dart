/// What the sign-in screens are made of.
library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
import '../ui.dart';

/// The shortest password a MailLess takes.
const shortestPassword = 12;

/// A screen's name over its form, with the way to another server underneath.
class SignInPage extends StatelessWidget {
  const SignInPage({
    super.key,
    required this.title,
    this.titleSize = 38,
    this.text,
    this.server,
    this.picture,
    required this.children,
    this.footer,
    this.onBack,
  });

  final String title;
  final double titleSize;
  final String? text;

  /// The host of your own instance, named above the title.
  final String? server;

  /// Above the title. With one, the words sit in the middle of the screen and
  /// the last of [children] at its foot.
  final Widget? picture;
  final List<Widget> children;
  final Widget? footer;

  /// For a screen reached from another: Back returns there.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final words = [
      Text(title, style: headline(context, titleSize)),
      if (text != null) ...[
        const SizedBox(height: 10),
        Text(text!, style: TextStyle(fontSize: 17, color: context.paint.muted)),
      ],
    ];
    return PopScope(
      canPop: onBack == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) onBack?.call();
      },
      child: AirScreen(
        child: Column(
          children: [
            BrandBar(onBack: onBack),
            Expanded(
              child: AutofillGroup(
                child: Fill(
                  children: [
                    if (picture != null) ...[
                      const Spacer(),
                      picture!,
                      const SizedBox(height: 40),
                      ...words,
                      const Spacer(),
                      const SizedBox(height: 24),
                    ] else ...[
                      if (server != null) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ServerChip(server!),
                        ),
                        const SizedBox(height: 14),
                      ],
                      ...words,
                      const SizedBox(height: 22),
                    ],
                    ...children,
                  ],
                ),
              ),
            ),
            if (footer != null && MediaQuery.viewInsetsOf(context).bottom == 0)
              footer!,
          ],
        ),
      ),
    );
  }
}

/// A named field. A [secret] one is hidden until Show is chosen.
class Field extends StatefulWidget {
  const Field(
    this.label,
    this.controller, {
    super.key,
    this.secret = false,
    this.hint,
    this.help,
    this.autofill,
    this.keyboard,
    this.onSubmitted,
    this.aside,
  });

  final String label;
  final TextEditingController controller;
  final bool secret;
  final String? hint, help, autofill;
  final TextInputType? keyboard;

  /// Given for the last field of a form.
  final VoidCallback? onSubmitted;

  /// Beside the label.
  final Widget? aside;

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (widget.aside != null) _NotNext(widget.aside!),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: widget.controller,
          obscureText: widget.secret && !_shown,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: widget.keyboard,
          autofillHints: widget.autofill == null ? null : [widget.autofill!],
          textInputAction: widget.onSubmitted == null
              ? TextInputAction.next
              : TextInputAction.go,
          onSubmitted: (_) => widget.onSubmitted?.call(),
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            hintText: widget.hint,
            helperText: widget.help,
            helperMaxLines: 2,
            suffixIcon: widget.secret
                ? _NotNext(
                    TextButton(
                      onPressed: () => setState(() => _shown = !_shown),
                      style: TextButton.styleFrom(
                        foregroundColor: context.paint.muted,
                        textStyle: const TextStyle(
                          fontFamily: sans,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(_shown ? 'Hide' : 'Show'),
                    ),
                  )
                : null,
          ),
        ),
      ],
    ),
  );
}

/// The keyboard's Next goes to the next field, not to a button beside one.
class _NotNext extends StatelessWidget {
  const _NotNext(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    descendantsAreTraversable: false,
    child: child,
  );
}

class Submit extends StatelessWidget {
  const Submit(
    this.label, {
    super.key,
    required this.busy,
    required this.onTap,
  });
  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: FilledButton(
      onPressed: busy ? null : onTap,
      child: busy
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.paint.primary,
              ),
            )
          : Text(label),
    ),
  );
}

class Failure extends StatelessWidget {
  const Failure(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: context.paint.badTint,
              borderRadius: corners,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 18, color: context.paint.bad),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message!,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.paint.bad,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
}

/// A form's request: whether it is under way, and what went wrong.
mixin Sending<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> send(Future<void> Function() act) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await act();
    } on ApiError catch (e) {
      error = e.message;
    } catch (_) {
      error = 'That didn\'t work. Try again.';
    }
    if (mounted) setState(() => busy = false);
  }

  /// For another form on the same screen.
  void startOver(VoidCallback change) => setState(() {
    error = null;
    change();
  });
}
