import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/client.dart';
import '../api/models.dart';
import '../logic/message.dart';
import '../theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String message) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Runs a change, saying how it went. True when it worked.
Future<bool> attempt(Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null) toast(success);
    return true;
  } on ApiError catch (e) {
    toast(e.message);
    return false;
  }
}

Future<void> openLink(String url) async {
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (!opened) toast('No app can open that.');
}

Future<void> copyText(String value, String label) async {
  await Clipboard.setData(ClipboardData(text: value));
  toast('$label copied');
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  String action = 'Delete',
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
}

extension Muted on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  TextStyle get muted =>
      text.bodySmall!.copyWith(color: colors.onSurfaceVariant);
}

/// A titled card: the layout every settings screen is built from.
class Section extends StatelessWidget {
  const Section({
    super.key,
    this.title,
    this.description,
    this.trailing,
    required this.children,
    this.danger = false,
  });
  final String? title, description;
  final Widget? trailing;
  final List<Widget> children;
  final bool danger;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    title!,
                    style: context.text.titleMedium!.copyWith(
                      color: danger ? context.colors.error : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          if (description != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(description!, style: context.muted),
            ),
          if (title != null && children.isNotEmpty) const SizedBox(height: 14),
          ...spaced(children),
        ],
      ),
    ),
  );
}

List<Widget> spaced(List<Widget> children, [double gap = 12]) => [
  for (final (i, child) in children.indexed) ...[
    if (i > 0) SizedBox(height: gap),
    child,
  ],
];

/// A scrolling column of cards, centred on wide screens. Everything is built at
/// once so that text fields keep what was typed while scrolled out of view.
class Page extends StatelessWidget {
  const Page({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced(children, 16),
          ),
        ),
      ),
    );
    return onRefresh == null
        ? list
        : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class Note extends StatelessWidget {
  const Note({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.color,
  });
  final Widget child;
  final String? title;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color == null
              ? context.colors.outlineVariant
              : tint.withValues(alpha: 0.4),
        ),
        color: color?.withValues(alpha: 0.05),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Icon(icon, size: 18, color: tint),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                DefaultTextStyle.merge(
                  style: context.text.bodyMedium,
                  child: child,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A value worth copying: an address, a key, a secret.
class CopyBox extends StatelessWidget {
  const CopyBox({
    super.key,
    required this.value,
    required this.label,
    this.prefix,
  });
  final String value, label;
  final String? prefix;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: context.colors.outlineVariant),
    ),
    child: Row(
      children: [
        if (prefix != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              prefix!,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: context.colors.primary,
                fontSize: 13,
              ),
            ),
          ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
          ),
        ),
        IconButton(
          tooltip: 'Copy $label',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copyText(value, label),
        ),
      ],
    ),
  );
}

class CodeBlock extends StatelessWidget {
  const CodeBlock({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: context.colors.outlineVariant),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: SelectableText(
              code,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Copy code',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copyText(code, 'Code'),
        ),
      ],
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.icon, this.color, this.dot});
  final String label;
  final IconData? icon;
  final Color? color, dot;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color == null
              ? context.colors.outlineVariant
              : tint.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: CircleAvatar(radius: 3, backgroundColor: dot),
            ),
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(icon, size: 12, color: tint),
            ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tint),
            ),
          ),
        ],
      ),
    );
  }
}

Color toneColor(BuildContext context, Tone tone) => switch (tone) {
  Tone.danger => context.colors.error,
  Tone.warn => oklch(0.66, 0.16, 70),
  Tone.success => oklch(0.6, 0.15, 160),
  Tone.info => context.colors.onSurfaceVariant,
};

const _inboxHues = [25, 150, 250, 330, 85, 200, 290, 5];

/// The little colour dot that tells inboxes apart.
Color inboxColor(BuildContext context, String id, {bool paused = false}) =>
    paused
    ? context.colors.onSurfaceVariant.withValues(alpha: 0.4)
    : oklch(0.7, 0.15, _inboxHues[hueOf(id) % _inboxHues.length].toDouble());

class MessageAvatar extends StatelessWidget {
  const MessageAvatar(this.message, {super.key, this.radius = 18});
  final Message message;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final who = senderOf(message);
    final hue = hueOf(who.email.isNotEmpty ? who.email : who.label).toDouble();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CircleAvatar(
      radius: radius,
      backgroundColor: oklch(0.7, 0.12, hue, 0.22),
      child: Text(
        initials(who.label),
        style: TextStyle(
          fontSize: radius * 0.68,
          fontWeight: FontWeight.w600,
          color: dark ? oklch(0.85, 0.11, hue) : oklch(0.42, 0.14, hue),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.text = '',
    this.icon = Icons.inbox_outlined,
    this.action,
  });
  final String title, text;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 64),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 40,
          color: context.colors.onSurfaceVariant.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: context.text.titleMedium,
        ),
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: context.muted,
            ),
          ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 16), child: action),
      ],
    ),
  );
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(32),
      child: CircularProgressIndicator(),
    ),
  );
}

class Spinner extends StatelessWidget {
  const Spinner({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

/// A button that shows a spinner and ignores taps while its work runs.
class BusyButton extends StatefulWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.filled = true,
  });
  final String label;
  final IconData? icon;
  final Future<void> Function()? onPressed;
  final bool filled;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.onPressed == null ? null : _run;
    final icon = _busy
        ? const Spinner()
        : (widget.icon == null ? null : Icon(widget.icon, size: 18));
    final label = Text(widget.label);
    return widget.filled
        ? FilledButton.icon(onPressed: onPressed, icon: icon, label: label)
        : OutlinedButton.icon(onPressed: onPressed, icon: icon, label: label);
  }
}

/// Loads something once, with a retry when it fails.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  String? _error;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    try {
      final data = await widget.load();
      if (mounted && run == _run) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted && run == _run) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data, _load);
    if (_error != null) {
      return EmptyState(
        icon: Icons.error_outline,
        title: 'Couldn\'t load this',
        text: _error!,
        action: OutlinedButton(
          onPressed: () {
            setState(() => _error = null);
            _load();
          },
          child: const Text('Try again'),
        ),
      );
    }
    return const Loading();
  }
}

/// A single-choice list of cards with a title and an explanation.
class Choices extends StatelessWidget {
  const Choices({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String value;
  final List<(String, String, String)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: spaced([
      for (final (id, title, text) in options)
        Material(
          color: id == value
              ? context.colors.primary.withValues(alpha: 0.06)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: id == value
                  ? context.colors.primary
                  : context.colors.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(id),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    id == value
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 20,
                    color: id == value
                        ? context.colors.primary
                        : context.colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        if (text.isNotEmpty) Text(text, style: context.muted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ], 8),
  );
}

/// A labelled text field that reports every edit. Give it a new key to reset it.
class Input extends StatelessWidget {
  const Input({
    super.key,
    required this.label,
    this.value = '',
    required this.onChanged,
    this.hint,
    this.help,
    this.error,
    this.keyboard,
    this.secret = false,
    this.lines = 1,
    this.suffix,
    this.formatters,
  });
  final String label, value;
  final ValueChanged<String> onChanged;
  final String? hint, help, error, suffix;
  final TextInputType? keyboard;
  final bool secret;
  final int lines;
  final List<TextInputFormatter>? formatters;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: value,
    onChanged: onChanged,
    keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: !secret,
    minLines: lines,
    maxLines: lines > 1 ? lines + 3 : 1,
    inputFormatters: formatters,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: help,
      errorText: error,
      suffixText: suffix,
      alignLabelWithHint: true,
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
  );
}

/// Chips plus a box: type a value and press enter (or a comma) to add it.
class TagInput extends StatefulWidget {
  const TagInput({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.help,
    this.validate,
  });
  final String label;
  final List<String> value;
  final ValueChanged<List<String>> onChanged;
  final String? hint, help;
  final String? Function(String)? validate;

  @override
  State<TagInput> createState() => _TagInputState();
}

class _TagInputState extends State<TagInput> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    // Leaving the box keeps what was typed, so "Save" never drops it.
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit(_controller.text);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit(String raw) {
    final parts = raw
        .split(RegExp(r'[\n,]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    if (parts.isEmpty) return;
    final next = [...widget.value];
    for (final p in parts) {
      final problem = widget.validate?.call(p);
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
      if (!next.contains(p) && next.length < 100) next.add(p);
    }
    _controller.clear();
    setState(() => _error = null);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _controller,
        focusNode: _focus,
        onTapOutside: (_) => _focus.unfocus(),
        autocorrect: false,
        onChanged: (v) {
          if (v.contains(',')) _commit(v);
        },
        onEditingComplete: () => _commit(_controller.text),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          helperText: widget.help,
          errorText: _error,
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      ),
      if (widget.value.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in widget.value)
                InputChip(
                  label: Text(v),
                  onDeleted: () => widget.onChanged(
                    widget.value.where((x) => x != v).toList(),
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

const _ops = [
  ('is', 'is'),
  ('is_not', 'is not'),
  ('contains', 'contains'),
  ('not_contains', 'doesn\'t contain'),
  ('exists', 'is filled in'),
];

/// "Only when": conditions on a message's fields. Empty means every message.
class RulesEditor extends StatefulWidget {
  const RulesEditor({
    super.key,
    required this.rules,
    required this.onChanged,
    this.match = 'all',
    this.onMatchChanged,
  });
  final List<MatchRule> rules;
  final ValueChanged<List<MatchRule>> onChanged;
  final String match;
  final ValueChanged<String>? onMatchChanged;

  @override
  State<RulesEditor> createState() => _RulesEditorState();
}

class _RulesEditorState extends State<RulesEditor> {
  // Removing a row must rebuild the text boxes of the rows after it.
  int _revision = 0;

  @override
  Widget build(BuildContext context) {
    final rules = widget.rules;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        if (rules.isEmpty)
          Text(
            'Every message. Add a condition to be choosier, like status is error.',
            style: context.muted,
          ),
        if (widget.onMatchChanged != null && rules.length > 1)
          DropdownButtonFormField<String>(
            initialValue: widget.match,
            isExpanded: true,
            items: const [
              DropdownMenuItem(
                value: 'all',
                child: Text('Every condition must be met'),
              ),
              DropdownMenuItem(
                value: 'any',
                child: Text('Any one condition is enough'),
              ),
            ],
            onChanged: (v) => widget.onMatchChanged!(v!),
          ),
        for (final (i, rule) in rules.indexed)
          Row(
            key: ValueKey('$_revision-$i'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: spaced([
                    Input(
                      label: i == 0
                          ? 'Field'
                          : '${widget.match == 'any' ? 'or' : 'and'} field',
                      value: rule.field,
                      hint: 'e.g. status',
                      onChanged: (v) {
                        rule.field = v;
                        widget.onChanged([...rules]);
                      },
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: rule.op,
                      isExpanded: true,
                      items: [
                        for (final (v, label) in _ops)
                          DropdownMenuItem(value: v, child: Text(label)),
                      ],
                      onChanged: (v) {
                        rule.op = v!;
                        widget.onChanged([...rules]);
                      },
                    ),
                    if (rule.op != 'exists')
                      Input(
                        label: 'Value',
                        value: rule.value,
                        onChanged: (v) {
                          rule.value = v;
                          widget.onChanged([...rules]);
                        },
                      ),
                  ], 8),
                ),
              ),
              IconButton(
                tooltip: 'Remove condition ${i + 1}',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  setState(() => _revision++);
                  widget.onChanged([...rules]..removeAt(i));
                },
              ),
            ],
          ),
        if (rules.length < 10)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => widget.onChanged([...rules, MatchRule()]),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add condition'),
            ),
          ),
        if (rules.isNotEmpty)
          Text(
            'Capital letters don\'t matter.${widget.onMatchChanged == null ? ' A message must meet every condition.' : ''}',
            style: context.muted,
          ),
      ], 10),
    );
  }
}
