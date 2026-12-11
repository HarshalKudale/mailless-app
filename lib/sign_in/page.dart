/// What the sign-in screens are made of.
library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';

/// The shortest password a MailLess takes.
const shortestPassword = 12;

/// A screen's name over its form, with the way to another server underneath.
class SignInPage extends StatelessWidget {
  const SignInPage({
    super.key,
    required this.title,
    this.text,
    required this.children,
    this.footer,
    this.onBack,
  });

  final String title;
  final String? text;
  final List<Widget> children;
  final Widget? footer;

  /// For a screen reached from another: Back returns there.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: onBack == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) onBack?.call();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _Brand(),
                            const SizedBox(height: 32),
                            Text(
                              title,
                              style: theme.textTheme.headlineLarge!.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1,
                              ),
                            ),
                            if (text != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                text!,
                                style: theme.textTheme.bodyLarge!.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            ...children,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (footer != null &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                footer!,
            ],
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.mail_outline, size: 20, color: colors.onPrimary),
        ),
        const SizedBox(width: 10),
        Text(
          'MailLess',
          style: Theme.of(context).textTheme.titleMedium!
              .copyWith(fontWeight: FontWeight.w700),
        ),
      ],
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
                style: const TextStyle(fontWeight: FontWeight.w600),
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
          decoration: InputDecoration(
            hintText: widget.hint,
            helperText: widget.help,
            helperMaxLines: 2,
            suffixIcon: widget.secret
                ? _NotNext(
                    TextButton(
                      onPressed: () => setState(() => _shown = !_shown),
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
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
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
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            message!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
