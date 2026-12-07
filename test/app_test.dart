// The app against a pretend instance: the wide layout and the new-mail check.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mailless/api/client.dart';
import 'package:mailless/main.dart';
import 'package:mailless/state.dart';
import 'package:material_ui/material_ui.dart';

class MemoryVault implements Vault {
  final values = <String, String>{
    'server_url': 'https://x.test',
    'session_cookie': 'cmfr_session=1.a',
  };
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

Map<String, Object?> message(int n, {bool read = false}) => {
  'id': 'm$n',
  'inbox_id': 'i1',
  'inbox_name': 'Support',
  'inbox_kind': 'form',
  'status': 'received',
  'read': read,
  'starred': false,
  'subject': 'Subject $n',
  'payload': [
    ['name', 'Person $n'],
    ['message', 'Body of message $n'],
  ],
  'created_at': 1000000 + n,
};

void main() {
  testWidgets(
    'shows a message beside the list, and new mail keeps older pages',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var newest = 40;
      final patches = <String>[];
      final server = MockClient((request) async {
        final path = request.url.path.replaceFirst('/api/admin', '');
        final query = request.url.queryParameters;
        Object body = {'ok': true};
        if (path == '/session') {
          body = {
            'mode': 'password',
            'authenticated': true,
            'version': '0.1.0',
          };
        } else if (path == '/inboxes') {
          body = {
            'inboxes': [
              {
                'id': 'i1',
                'slug': 's',
                'name': 'Support',
                'status': 'active',
                'mode': 'browser',
                'stats': {'unread': 2},
              },
            ],
          };
        } else if (path == '/messages') {
          final before = int.tryParse(query['before'] ?? '');
          final from = before == null ? newest : before - 1000000 - 1;
          final page = [
            for (var n = from; n > 0 && n > from - 30; n--)
              message(n, read: n < newest - 1),
          ];
          body = {
            'messages': page,
            'next_before': from > 30 ? 1000000 + from - 29 : null,
          };
        } else if (request.method == 'PATCH') {
          patches.add('$path ${request.body}');
        } else if (path.startsWith('/messages/')) {
          body = {'message': message(int.parse(path.split('m').last))};
        } else if (path == '/instance') {
          return http.Response('{"ok":false}', 500);
        }
        return http.Response(jsonEncode(body), 200);
      });

      final state = AppState(
        vault: MemoryVault(),
        clientFactory: (url, {cookie}) =>
            ApiClient(url, cookie: cookie, client: server),
      );
      state.start();
      await tester.pumpWidget(MailLessApp(state: state));
      await tester.pumpAndSettle();

      expect(find.text('Select a message to read it.'), findsOneWidget);
      await tester.tap(find.text('Person 40'));
      await tester.pumpAndSettle();
      expect(find.text('Body of message 40'), findsWidgets);
      expect(
        find.text('Person 39'),
        findsOneWidget,
        reason: 'the list stays beside the message',
      );
      expect(patches, ['/messages/m40 {"read":true}']);

      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Person 5'),
        600,
        scrollable: list,
      );
      await tester.pumpAndSettle();

      newest = 41;
      await tester.pump(const Duration(seconds: 21));
      await tester.pumpAndSettle();
      expect(
        find.text('Person 5'),
        findsOneWidget,
        reason: 'older pages survive a refresh',
      );
      await tester.scrollUntilVisible(
        find.text('Person 41'),
        -600,
        scrollable: list,
      );
      expect(find.text('Person 41'), findsOneWidget);

      await tester.pumpWidget(const SizedBox()); // stops the timer
    },
  );
}
