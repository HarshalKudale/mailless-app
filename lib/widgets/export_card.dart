import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Page;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/export.dart';
import '../state.dart';
import 'common.dart';

/// Messages as CSV or JSON, handed to the share sheet.
class ExportCard extends StatefulWidget {
  const ExportCard({super.key, this.inboxId, this.inboxName});
  final String? inboxId, inboxName;

  @override
  State<ExportCard> createState() => _ExportCardState();
}

class _ExportCardState extends State<ExportCard> {
  String _format = 'csv';
  bool _spam = false;
  String? _progress;

  Future<void> _run() async {
    final app = AppScope.read(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    await attempt(() async {
      final rows = await fetchExportRows(
        app.api,
        inbox: widget.inboxId,
        includeSpam: _spam,
        onProgress: (done, total) {
          if (mounted) setState(() => _progress = '$done of $total messages…');
        },
      );
      final text = _format == 'csv'
          ? buildCsv(rows)
          : buildJson(rows, {
              'inbox_name': ?widget.inboxName,
              'inboxes': [
                for (final i in app.inboxes ?? [])
                  if (widget.inboxId == null || i.id == widget.inboxId)
                    inboxSummary(i),
              ],
            });
      var slug = (widget.inboxName ?? '')
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '');
      if (slug.isEmpty) slug = 'all';
      final name =
          'mailless-$slug-${DateTime.now().toUtc().toIso8601String().substring(0, 10)}.$_format';
      // One export at a time on disk: it holds people's messages.
      final folder = Directory(
        '${(await getTemporaryDirectory()).path}/export',
      );
      if (await folder.exists()) await folder.delete(recursive: true);
      await folder.create(recursive: true);
      final file = await File('${folder.path}/$name').writeAsString(text);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              file.path,
              mimeType: _format == 'csv' ? 'text/csv' : 'application/json',
            ),
          ],
          sharePositionOrigin: origin,
        ),
      );
    });
    if (mounted) setState(() => _progress = null);
  }

  @override
  Widget build(BuildContext context) => Section(
    title: 'Export',
    description:
        'Get ${widget.inboxName == null ? 'the messages from every inbox' : 'everything in ${widget.inboxName}'} to keep, or to open in a spreadsheet. The file has no keys, tokens or secrets.',
    children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'csv', label: Text('CSV (spreadsheet)')),
          ButtonSegment(value: 'json', label: Text('JSON')),
        ],
        selected: {_format},
        onSelectionChanged: (v) => setState(() => _format = v.first),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Include messages blocked as spam'),
        value: _spam,
        onChanged: (v) => setState(() => _spam = v ?? false),
      ),
      BusyButton(label: 'Export', icon: Icons.ios_share, onPressed: _run),
      if (_progress != null) Text(_progress!, style: context.muted),
    ],
  );
}
