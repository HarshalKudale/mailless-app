import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Page;
import 'package:intl/intl.dart';

import '../api/client.dart';
import '../api/models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _ranges = [
  ('24h', '24 h'),
  ('7d', '7 days'),
  ('30d', '30 days'),
  ('90d', '90 days'),
];
const _keys = [
  ('received', 'Received'),
  ('filtered', 'Filtered'),
  ('honeypot', 'Spam trap'),
];

Color _color(String key) => switch (key) {
  'received' => chartReceived,
  'filtered' => chartFiltered,
  _ => chartTrap,
};
int _n(Json j, String key) => (j[key] as num?)?.toInt() ?? 0;

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  String _range = '7d';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Insights')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              for (final (v, l) in _ranges)
                ButtonSegment(value: v, label: Text(l)),
            ],
            selected: {_range},
            onSelectionChanged: (v) => setState(() => _range = v.first),
          ),
        ),
        Expanded(
          child: Loader<Json>(
            key: ValueKey(_range),
            load: () async =>
                (await AppScope.read(context).api
                        .get('/analytics?range=$_range'))['analytics']
                    as Json,
            builder: (context, a, reload) => _report(context, a, reload),
          ),
        ),
      ],
    ),
  );

  Widget _report(BuildContext context, Json a, Future<void> Function() reload) {
    final t = a['totals'] as Json;
    final hourly = a['granularity'] == 'hour';
    final series = jsonList(a['series']);
    final byInbox = jsonList(a['by_inbox']);
    final failed = _n(t, 'forward_failed');
    String label(String bucket) => hourly
        ? bucket.substring(11, 16)
        : DateFormat.MMMd().format(DateTime.parse(bucket));

    Widget stat(String title, int value, String hint) => Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: context.muted),
            Text(
              NumberFormat.decimalPattern().format(value),
              style: context.text.headlineSmall!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(hint, maxLines: 2, style: context.muted),
          ],
        ),
      ),
    );

    Widget pair(Widget x, Widget y) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: x),
          const SizedBox(width: 12),
          Expanded(child: y),
        ],
      ),
    );

    return Page(
      onRefresh: reload,
      children: [
        pair(
          stat(
            'Submissions',
            _n(t, 'total'),
            'last ${_ranges.firstWhere((r) => r.$1 == _range).$2}',
          ),
          stat('In your inboxes', _n(t, 'received'), 'accepted and stored'),
        ),
        pair(
          stat(
            'Emailed copies',
            _n(t, 'forwarded'),
            failed > 0
                ? '$failed failed, open the message to retry'
                : _n(t, 'forwarded') > 0
                ? 'all sent'
                : 'forwarding is optional',
          ),
          stat(
            'Blocked as spam',
            _n(t, 'filtered') + _n(t, 'honeypot'),
            '${_n(t, 'honeypot')} spam trap · ${_n(t, 'filtered')} filtered',
          ),
        ),
        Section(
          title: 'Submissions over time',
          description: 'UTC. Touch a bar for its numbers.',
          children: [
            _Chart(series: series, label: label),
            Wrap(
              spacing: 14,
              children: [
                for (final (k, name) in _keys)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(radius: 4, backgroundColor: _color(k)),
                      const SizedBox(width: 5),
                      Text(name, style: context.muted),
                    ],
                  ),
              ],
            ),
          ],
        ),
        _Ranked(
          title: 'By inbox',
          rows: [
            for (final m in byInbox)
              if (_n(m, 'received') + _n(m, 'filtered') + _n(m, 'honeypot') > 0)
                (
                  m['name'] as String,
                  _n(m, 'received') + _n(m, 'filtered') + _n(m, 'honeypot'),
                ),
          ],
        ),
        _Ranked(
          title: 'Websites',
          rows: [
            for (final o in jsonList(a['top_origins']))
              (
                (o['origin'] as String).replaceFirst(RegExp(r'^https?://'), ''),
                _n(o, 'count'),
              ),
          ],
        ),
        _Ranked(
          title: 'Countries',
          rows: [
            for (final o in jsonList(a['top_countries']))
              (o['country'] as String, _n(o, 'count')),
          ],
        ),
        if (jsonList(a['errors']).isNotEmpty)
          _Ranked(
            title: 'Block reasons & errors',
            rows: [
              for (final o in jsonList(a['errors']))
                (o['code'] as String, _n(o, 'count')),
            ],
          ),
      ],
    );
  }
}

class _Ranked extends StatelessWidget {
  const _Ranked({required this.title, required this.rows});
  final String title;
  final List<(String, int)> rows;

  @override
  Widget build(BuildContext context) {
    final top = rows.fold(1, (m, r) => max(m, r.$2));
    return Section(
      title: title,
      children: [
        if (rows.isEmpty) Text('Nothing yet.', style: context.muted),
        for (final (name, n) in rows)
          Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text('$n', style: context.muted),
                ],
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: n / top,
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
              ),
            ],
          ),
      ],
    );
  }
}

/// Stacked bars, one per hour or day.
class _Chart extends StatefulWidget {
  const _Chart({required this.series, required this.label});
  final List<Json> series;
  final String Function(String bucket) label;

  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    if (series.isEmpty) return Text('Nothing yet.', style: context.muted);
    final top = series.fold(
      1,
      (m, p) =>
          max(m, _n(p, 'received') + _n(p, 'filtered') + _n(p, 'honeypot')),
    );
    final picked = _picked != null && _picked! < series.length
        ? series[_picked!]
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          picked == null
              ? 'Peak $top'
              : '${widget.label(picked['bucket'] as String)}: ${_keys.map((k) => '${_n(picked, k.$1)} ${k.$2.toLowerCase()}').join(', ')}',
          style: context.muted,
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            void pick(Offset at) => setState(
              () => _picked = (at.dx / box.maxWidth * series.length)
                  .floor()
                  .clamp(0, series.length - 1),
            );
            return GestureDetector(
              onTapDown: (d) => pick(d.localPosition),
              onHorizontalDragUpdate: (d) => pick(d.localPosition),
              child: CustomPaint(
                size: Size(box.maxWidth, 160),
                painter: _Bars(
                  series,
                  top,
                  _picked,
                  context.colors.outlineVariant,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              widget.label(series.first['bucket'] as String),
              style: context.muted,
            ),
            Text(
              widget.label(series.last['bucket'] as String),
              style: context.muted,
            ),
          ],
        ),
      ],
    );
  }
}

class _Bars extends CustomPainter {
  _Bars(this.series, this.top, this.picked, this.line);
  final List<Json> series;
  final int top;
  final int? picked;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()..color = line,
    );
    final slot = size.width / series.length;
    final width = max(1.0, slot * 0.7);
    for (final (i, p) in series.indexed) {
      var y = size.height;
      for (final (key, _) in _keys) {
        final h = _n(p, key) / top * size.height;
        if (h <= 0) continue;
        final color = _color(key);
        canvas.drawRect(
          Rect.fromLTWH(i * slot + (slot - width) / 2, y - h, width, h),
          Paint()
            ..color = picked == null || picked == i
                ? color
                : color.withValues(alpha: 0.35),
        );
        y -= h;
      }
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.series != series || old.picked != picked;
}
