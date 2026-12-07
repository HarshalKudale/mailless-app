import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../logic/message.dart';
import 'common.dart';

/// A message laid out for what it is: a person's message, a GitHub event,
/// structured data or plain fields.
class MessageBody extends StatelessWidget {
  const MessageBody(this.m, {super.key});
  final Message m;

  @override
  Widget build(BuildContext context) {
    final source = sourceOf(m);
    // Nothing in Spam is made clickable.
    final links = !m.spam;
    final prose = context.text.bodyLarge!.copyWith(height: 1.55);

    final List<Widget> children;
    if (source == Source.github) {
      final v = githubView(m);
      children = [
        if (v.facts.isNotEmpty) _Pairs(rows: v.facts),
        if (links && v.url.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => openLink(v.url),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open on GitHub'),
            ),
          ),
        if (v.body.isNotEmpty) Text(v.body, style: prose),
        _DataTree(entries: toData(m.payload), links: links),
      ];
    } else if (source == Source.data) {
      children = [
        _DataTree(entries: toData(m.payload, m.contentType), links: links),
      ];
    } else {
      final body = bodyOf(m, source == Source.form);
      final at = m.payload.indexWhere((f) => f.$2 == body);
      final rest = [
        for (final (i, f) in m.payload.indexed)
          if (i != at) f,
      ];
      children = [
        if (body.isNotEmpty)
          Text(body, style: prose)
        else if (rest.isEmpty)
          Text('This message has no text.', style: context.muted),
        if (rest.isNotEmpty) _Pairs(title: 'Fields', rows: rest),
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced(children, 16),
    );
  }
}

class _Pairs extends StatelessWidget {
  const _Pairs({this.title, required this.rows});
  final String? title;
  final List<Field> rows;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Text(title!, style: context.muted),
          ),
          const Divider(),
        ],
        for (final (i, (k, v)) in rows.indexed) ...[
          if (i > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k, style: context.muted),
                const SizedBox(height: 2),
                Text(v),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// Structured data as a tree, with the raw JSON one tap away.
class _DataTree extends StatefulWidget {
  const _DataTree({required this.entries, required this.links});
  final List<(String, Object?)> entries;
  final bool links;

  @override
  State<_DataTree> createState() => _DataTreeState();
}

class _DataTreeState extends State<_DataTree> {
  bool _raw = false;

  @override
  Widget build(BuildContext context) {
    final json = const JsonEncoder.withIndent('  ')
        .convert({for (final (k, v) in widget.entries) k: v});
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            child: Row(
              children: [
                Expanded(child: Text('Data', style: context.muted)),
                TextButton(
                  onPressed: () => setState(() => _raw = !_raw),
                  child: Text(_raw ? 'Tree' : 'Raw'),
                ),
                IconButton(
                  tooltip: 'Copy JSON',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () => copyText(json, 'JSON'),
                ),
              ],
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(10),
            child: _raw
                ? Text(
                    json,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.5,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (k, v) in widget.entries)
                        _Node(
                          name: k,
                          value: v,
                          links: widget.links,
                          startOpen: widget.entries.length == 1,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Node extends StatefulWidget {
  const _Node({
    required this.name,
    required this.value,
    required this.links,
    this.startOpen = false,
  });
  final String name;
  final Object? value;
  final bool links, startOpen;

  @override
  State<_Node> createState() => _NodeState();
}

const _long = 400;

class _NodeState extends State<_Node> {
  late bool _open = widget.startOpen;
  bool _all = false;

  String _hint(Object v) {
    if (v is! Map) return '';
    final name =
        v['full_name'] ?? v['title'] ?? v['name'] ?? v['login'] ?? v['message'];
    return name is String ? name.split('\n').first : '';
  }

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12.5);
    final value = widget.value;
    if (value is! Map && value is! List) {
      final text = '$value';
      final isLink =
          widget.links &&
          value is String &&
          RegExp(r'^https?://[^\s<>"]+$').hasMatch(value);
      final cut = !_all && text.length > _long;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 3, 0, 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.name,
              style: mono.copyWith(color: context.colors.onSurfaceVariant),
            ),
            if (isLink)
              // The full address is the label, so nothing can disguise where it goes.
              InkWell(
                onTap: () => openLink(text),
                child: Text(
                  text,
                  style: const TextStyle(decoration: TextDecoration.underline),
                ),
              )
            else if (value is String && value.isEmpty)
              Text('empty', style: context.muted)
            else
              Text(
                cut ? '${text.substring(0, _long)}…' : text,
                style: value is String ? null : mono,
              ),
            if (text.length > _long && !isLink)
              TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Show less' : 'Show all'),
              ),
          ],
        ),
      );
    }
    final entries = value is List
        ? [for (final (i, v) in value.indexed) ('$i', v as Object?)]
        : [
            for (final e in (value as Map).entries)
              ('${e.key}', e.value as Object?),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: entries.isEmpty ? null : () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Icon(
                  _open ? Icons.expand_more : Icons.chevron_right,
                  size: 18,
                  color: context.colors.onSurfaceVariant,
                ),
                const SizedBox(width: 2),
                Text(
                  widget.name,
                  style: mono.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                Text(
                  value is List ? '[${entries.length}]' : '{${entries.length}}',
                  style: mono.copyWith(color: context.colors.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                if (!_open)
                  Expanded(
                    child: Text(
                      _hint(value!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Children exist only while open, so a big payload stays cheap.
        if (_open)
          Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: context.colors.outlineVariant),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, v) in entries)
                  _Node(name: k, value: v, links: widget.links),
              ],
            ),
          ),
      ],
    );
  }
}
