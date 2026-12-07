// The cases of the web app's test/message-view.test.ts, against the Dart port.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mailless/api/client.dart';
import 'package:mailless/api/models.dart';
import 'package:mailless/logic/export.dart';
import 'package:mailless/logic/inbox.dart';
import 'package:mailless/logic/message.dart';

List<Field> nested(Map<String, Object?> o) => [
  for (final e in o.entries)
    (
      e.key,
      e.value is String
          ? e.value as String
          : const JsonEncoder.withIndent('  ').convert(e.value),
    ),
];

const repository = {
  'id': 1,
  'full_name': 'octo/app',
  'html_url': 'https://github.com/octo/app',
};
const sender = {'login': 'octocat', 'id': 2};
const issue = {
  'html_url': 'https://github.com/octo/app/issues/12',
  'number': 12,
  'title': 'Crash on start',
  'state': 'open',
  'labels': [
    {'name': 'bug'},
  ],
  'body': 'It fails.\nEvery time.',
};
final opened = nested({
  'action': 'opened',
  'issue': issue,
  'repository': repository,
  'sender': sender,
});

Message msg(
  List<Field> payload, {
  String authVia = 'signature',
  String kind = 'webhook',
  String? event,
  String? userAgent,
  String? contentType,
}) => Message(
  id: 'm',
  inboxId: 'i',
  payload: payload,
  inboxKind: kind,
  authVia: authVia,
  event: event,
  userAgent: userAgent,
  contentType: contentType,
);

void main() {
  test(
    'tells a person, a GitHub event, structured data and plain fields apart',
    () {
      expect(
        sourceOf(
          msg([('message', '{"a":1}')], authVia: 'origin', kind: 'generic'),
        ),
        Source.form,
      );
      expect(sourceOf(msg(opened, event: 'github:issues')), Source.github);
      // Anyone can fake GitHub's headers on a public form.
      expect(
        sourceOf(
          msg(
            opened,
            authVia: 'origin',
            event: 'github:issues',
            userAgent: 'GitHub-Hookshot/abc',
          ),
        ),
        Source.form,
      );
      expect(
        sourceOf(msg(opened, userAgent: 'GitHub-Hookshot/abc')),
        Source.github,
      );
      expect(
        sourceOf(
          msg(
            nested({
              'run': {'id': 1},
            }),
          ),
        ),
        Source.data,
      );
      expect(
        sourceOf(msg([('title', 'Nightly'), ('message', 'All passed')])),
        Source.text,
      );
      expect(
        sourceOf(msg([('note', '{"a":1}')], contentType: 'form')),
        Source.text,
      );
      expect(
        sourceOf(msg([('report', '{\n  "a": "trunc\n… [cut]')])),
        Source.text,
      );
    },
  );

  test('names an issue and shows what was written', () {
    final v = githubView(msg(opened, event: 'github:issues'));
    expect(v.title, 'Issue opened: #12 Crash on start');
    expect(v.actor, 'octocat');
    expect(v.url, issue['html_url']);
    expect(v.body, issue['body']);
    expect(v.facts, [
      ('Repository', 'octo/app'),
      ('Event', 'issues'),
      ('State', 'open'),
      ('Labels', 'bug'),
    ]);
  });

  test('works out the event without the header', () {
    expect(
      githubView(
        msg(nested({'zen': 'Keep it simple.', 'repository': repository})),
      ).title,
      'Webhook connected: octo/app',
    );
    final push = githubView(
      msg(
        nested({
          'ref': 'refs/heads/main',
          'commits': [
            {'message': 'Fix\n\ndetails'},
            {'message': 'Docs'},
          ],
          'compare': 'https://github.com/octo/app/compare/a...b',
          'repository': repository,
        }),
      ),
    );
    expect(push.title, '2 commits pushed to main');
    expect(push.body, '• Fix\n• Docs');
    expect(
      githubView(
        msg([
          ('payload', jsonEncode({'action': 'opened', 'issue': issue})),
        ]),
      ).title,
      'Issue opened: #12 Crash on start',
    );
  });

  test('only offers links to github.com', () {
    final evil = nested({
      'action': 'opened',
      'issue': {...issue, 'html_url': 'https://evil.example/x'},
    });
    expect(githubView(msg(evil, event: 'github:issues')).url, '');
  });

  test('never puts a blob of JSON in a list row', () {
    expect(
      snippetOf(
        msg(
          nested({
            'status': 'ok',
            'body': {'a': 1},
          }),
        ),
      ),
      'status: ok · body {…}',
    );
  });

  test('keeps formulas out of a spreadsheet and unpacks long messages', () {
    expect(csvCell('=1+1'), "'=1+1");
    expect(csvCell('a,"b"'), '"a,""b"""');
    final full = jsonEncode([
      ['message', '@SUM(A1)'],
    ]);
    final row = unpackRow({
      'id': '1',
      'inbox_name': 'A',
      'status': 'received',
      'created_at': 0,
      'payload': '[]',
      'payload_gz': base64Encode(gzip.encode(utf8.encode(full))),
    });
    expect(row['payload'], full);
    expect(buildCsv([row]), contains("'@SUM(A1)"));
  });

  test('turns what a person types into an address', () {
    expect(
      normalizeServerUrl(' mail.example.com/mail?x=1 '),
      'https://mail.example.com',
    );
    expect(
      normalizeServerUrl('https://a.workers.dev/'),
      'https://a.workers.dev',
    );
    expect(
      normalizeServerUrl('http://192.168.1.5:8787'),
      'http://192.168.1.5:8787',
    );
    expect(
      normalizeServerUrl('http://localhost:8787'),
      'http://localhost:8787',
    );
    expect(
      () => normalizeServerUrl('http://mail.example.com'),
      throwsFormatException,
    );
    expect(() => normalizeServerUrl('ftp://x.com'), throwsFormatException);
    expect(() => normalizeServerUrl(''), throwsFormatException);
    expect(() => normalizeServerUrl('not a url'), throwsFormatException);
  });

  test('allows both spellings of a website', () {
    expect(originsFromSite('example.com'), [
      'https://example.com',
      'https://www.example.com',
    ]);
    expect(originsFromSite('nope'), isEmpty);
  });
}
