// A port of MailLess's src/lib/csv.ts and src/lib/export.ts.
import 'dart:convert';
import 'dart:io';

import '../api/client.dart';
import '../api/models.dart';

const fixedColumns = [
  'received_at',
  'inbox',
  'folder',
  'read',
  'starred',
  'subject',
  'reply_to',
  'forwarded',
  'country',
  'origin',
  'id',
];
const _maxRows = 250000;

/// A spreadsheet runs a cell that starts with = + - @ as a formula, and
/// everything here was typed by strangers.
String safeCell(String value) =>
    RegExp(r'^[=+\-@\t\r]').hasMatch(value) ? "'$value" : value;

String csvCell(Object? value) {
  final s = safeCell(value == null ? '' : '$value');
  return RegExp(r'[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Puts a long message's whole text back in `payload`.
Json unpackRow(Json row) {
  final packed = row['payload_gz'] as String?;
  final out = Json.of(row)..remove('payload_gz');
  if (packed == null || packed.isEmpty) return out;
  try {
    out['payload'] = utf8.decode(gzip.decode(base64Decode(packed)));
  } catch (_) {
    // A damaged copy still exports its preview.
  }
  return out;
}

List<(String, String)> _payloadOf(Json r) {
  try {
    final p = jsonDecode(r['payload'] as String);
    if (p is! List) return const [];
    return [
      for (final x in p)
        if (x is List && x.length > 1 && x[0] is String)
          (x[0] as String, '${x[1]}'),
    ];
  } on FormatException {
    return const [];
  }
}

String _column(String key) => fixedColumns.contains(key) ? 'field:$key' : key;

String _iso(Object? ms) => DateTime.fromMillisecondsSinceEpoch(
  (ms as num).toInt(),
  isUtc: true,
).toIso8601String();

bool _starred(Object? v) => v != null && v != 0 && v != false;

String buildCsv(List<Json> rows) {
  final cols = <String>{
    for (final r in rows)
      for (final (k, _) in _payloadOf(r)) _column(k),
  }.toList();
  final lines = [
    [...fixedColumns, ...cols].map(csvCell).join(','),
  ];
  for (final r in rows) {
    final byField = {for (final (k, v) in _payloadOf(r)) _column(k): v};
    lines.add(
      [
        _iso(r['created_at']),
        r['inbox_name'],
        r['status'] == 'received' ? 'inbox' : 'spam',
        r['read_at'] != null ? 'yes' : 'no',
        _starred(r['starred']) ? 'yes' : 'no',
        r['subject'],
        r['reply_to'],
        r['forward_status'] == 'sent'
            ? 'yes'
            : r['forward_status'] == 'failed'
            ? 'failed'
            : '',
        r['country'],
        r['origin'],
        r['id'],
        ...cols.map((c) => byField[c] ?? ''),
      ].map(csvCell).join(','),
    );
  }
  // The BOM makes Excel read accents correctly.
  return '﻿${lines.join('\r\n')}\r\n';
}

String buildJson(List<Json> rows, [Json extra = const {}]) {
  final messages = [
    for (final r in rows)
      {
        'id': r['id'],
        'received_at': _iso(r['created_at']),
        'inbox': r['inbox_name'],
        'status': r['status'],
        'read': r['read_at'] != null,
        'starred': _starred(r['starred']),
        'subject': r['subject'],
        'reply_to': r['reply_to'],
        'forwarded': r['forward_status'],
        'country': r['country'],
        'origin': r['origin'],
        'fields': {for (final (k, v) in _payloadOf(r)) k: v},
      },
  ];
  return const JsonEncoder.withIndent('  ').convert({
    'exported_at': DateTime.now().toUtc().toIso8601String(),
    'count': messages.length,
    ...extra,
    'messages': messages,
  });
}

/// The inboxes' own settings for an export. No address, key or secret.
Json inboxSummary(Inbox i) => {
  'name': i.name,
  'kind': i.kind,
  'mode': i.mode,
  'status': i.status,
  'description': i.description,
  'created_at': _iso(i.json['created_at']),
};

/// Pulls every message in pages. The Worker only pages through rows.
Future<List<Json>> fetchExportRows(
  ApiClient api, {
  String? inbox,
  required bool includeSpam,
  void Function(int done, int total)? onProgress,
}) async {
  final rows = <Json>[];
  String? before;
  var total = 0;
  do {
    final query = Uri(
      queryParameters: {
        'folder': includeSpam ? 'all' : 'inbox',
        'limit': '1000',
        'inbox': ?inbox,
        'before': ?before,
      },
    ).query;
    final page = await api.get(
      '/export?$query',
      timeout: const Duration(minutes: 2),
    );
    total = (page['total'] as num?)?.toInt() ?? total;
    rows.addAll(jsonList(page['rows']).map(unpackRow));
    onProgress?.call(rows.length, total);
    before = page['next_before'] as String?;
    if (rows.length >= _maxRows) {
      throw ApiError(
        0,
        'too_big',
        'That\'s more than $_maxRows messages. Export one inbox at a time.',
      );
    }
  } while (before != null);
  return rows;
}
