// Signing in to MailLess Cloud, and choosing your own server instead.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mailless/api/client.dart';
import 'package:mailless/main.dart';
import 'package:mailless/state.dart';
import 'package:material_ui/material_ui.dart';

const cloud = 'https://cloud.test';
const session = 'cmfr_session=u1.99.sig';

class MemoryVault implements Vault {
  MemoryVault([Map<String, String>? values]) : values = {...?values};
  final Map<String, String> values;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

/// A pretend server. [valid] is the session cookie it accepts, if any.
class Server {
  Server({this.mode = 'accounts', this.valid});
  String mode;
  String? valid;
  final password = 'correct horse battery';
  final seen = <String>[];

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/admin', '');
    seen.add('${request.method} $path ${request.headers['cookie']}');
    if (path == '/api/auth/email/login') {
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      return sent['email'] == 'me@example.com' && sent['password'] == password
          ? http.Response(
              '{"ok":true,"to":"/"}',
              200,
              headers: {
                'set-cookie':
                    'cmfr_session=u1.99.sig; Path=/; HttpOnly; Secure',
              },
            )
          : http.Response(
              '{"ok":false,"error":{"code":"invalid_credentials","message":"Wrong email or password."}}',
              401,
            );
    }
    final authed = valid != null && request.headers['cookie'] == valid;
    if (path == '/session') {
      return http.Response(
        jsonEncode({'mode': mode, 'authenticated': authed, 'version': '1.0'}),
        200,
      );
    }
    if (!authed) {
      return http.Response(
        jsonEncode({
          'ok': false,
          'error': {
            'code': 'unauthenticated',
            'message': 'Authentication required',
          },
        }),
        401,
      );
    }
    if (path == '/inboxes') return http.Response('{"inboxes":[]}', 200);
    if (path == '/instance') {
      return http.Response(
        jsonEncode({
          'instance': {
            'auth_mode': 'accounts',
            'default_retention_days': 7,
            'cloudflare': {'token_configured': false},
            'resend': {'configured': false},
            'forwarding': {'plan_setting': 'auto', 'plan': 'free'},
          },
        }),
        200,
      );
    }
    return http.Response('{"ok":true}', 200);
  });
}

Future<void> signIn(
  AppState state, [
  String password = 'correct horse battery',
]) => state.signInToCloud(' me@example.com ', password);

AppState make(Server server, {MemoryVault? vault}) => AppState(
  vault: vault ?? MemoryVault(),
  cloudAddress: cloud,
  clientFactory: (url, {cookie}) =>
      ApiClient(url, cookie: cookie, client: server.client),
);

void main() {
  test('a fresh install starts on the welcome screen', () async {
    final state = make(Server());
    await state.start();
    expect(state.stage, Stage.welcome);
  });

  test(
    'an install from before MailLess Cloud stays on its own server',
    () async {
      final server = Server(mode: 'password');
      final state = make(
        server,
        vault: MemoryVault({
          'server_url': 'https://inbox.test',
          'session_cookie': 'cmfr_session=1.a',
        }),
      );
      await state.start();
      expect(state.isCloud, isFalse);
      // No session on this fake server: it asks for that server's password.
      expect(state.stage, Stage.login);
    },
  );

  test('signing in keeps the cookie and remembers the cloud', () async {
    final server = Server(valid: session);
    final vault = MemoryVault({'session_cookie': 'cmfr_session=stale'});
    final state = make(server, vault: vault);

    await signIn(state);

    expect(state.stage, Stage.ready);
    expect(state.isCloud, isTrue);
    expect(vault.values, {
      'session_cookie': session,
      'server_kind': 'cloud',
      'server_url': cloud,
    });
    expect(server.seen, contains('GET /inboxes $session'));

    // A new launch goes straight back in.
    final again = make(server, vault: vault);
    await again.start();
    expect(again.stage, Stage.ready);
  });

  test('a wrong password is reported and nothing is kept', () async {
    final vault = MemoryVault();
    final state = make(Server(), vault: vault);
    await state.start();
    await expectLater(
      signIn(state, 'nope'),
      throwsA(
        isA<ApiError>().having((e) => e.message, 'message', contains('Wrong')),
      ),
    );
    expect(vault.values, isEmpty);
    expect(state.stage, Stage.welcome);
  });

  test(
    'a session the server refuses is dropped and the person is asked again',
    () async {
      final vault = MemoryVault();
      final state = make(Server(valid: 'cmfr_session=other'), vault: vault);
      await state.start();
      await signIn(state);
      expect(state.stage, Stage.welcome);
      expect(vault.values.containsKey('session_cookie'), isFalse);
      expect(state.problem, isNotNull);
    },
  );

  test(
    'a session that ends in the cloud goes back to the welcome screen',
    () async {
      final server = Server(valid: session);
      final state = make(server);
      await state.start();
      await signIn(state);
      expect(state.stage, Stage.ready);

      server.valid = null; // revoked elsewhere
      await expectLater(state.refreshInboxes(), throwsA(isA<ApiError>()));
      await pumpEventQueue();
      expect(state.stage, Stage.welcome);
      expect(state.problem, contains('Sign in again'));
    },
  );

  test('signing out tells the server and forgets the cookie', () async {
    final server = Server(valid: session);
    final vault = MemoryVault();
    final state = make(server, vault: vault);
    await state.start();
    await signIn(state);
    await state.signOut();
    expect(server.seen, contains('POST /logout $session'));
    expect(vault.values.containsKey('session_cookie'), isFalse);
    expect(state.stage, Stage.welcome);
  });

  test('your own server is the second choice, and the cloud address is refused there', () async {
    final server = Server(mode: 'password');
    final state = make(server);
    await state.start();
    state.chooseOwnServer();
    expect(state.stage, Stage.connect);
    await expectLater(state.connect(cloud), throwsFormatException);

    await state.connect('https://inbox.test');
    expect(state.isCloud, isFalse);
    expect(state.stage, Stage.login);
    state.chooseCloud();
    expect(state.stage, Stage.welcome);
  });

  test('another cloud-style address typed as your own server is explained, not offered a password', () async {
    final state = make(Server());
    await state.start();
    await state.connect('https://other-cloud.test');
    expect(state.stage, Stage.unreachable);
    expect(state.problem, contains('MailLess Cloud'));
  });

  test(
    'switching from the cloud to your own server forgets the session',
    () async {
      final vault = MemoryVault();
      final state = make(Server(valid: session), vault: vault);
      await state.start();
      await signIn(state);
      await state.forgetServer();
      expect(state.stage, Stage.welcome);
      expect(vault.values, isEmpty);
    },
  );

  test(
    '"Use my own server instead" in Settings lands on the address box',
    () async {
      final vault = MemoryVault();
      final state = make(Server(valid: session), vault: vault);
      await state.start();
      await signIn(state);
      // What the Settings button does for a cloud account.
      await state.forgetServer();
      state.chooseOwnServer();
      expect(state.stage, Stage.connect);
      expect(
        state.serverUrl,
        isNull,
        reason: 'the cloud address isn\'t offered as yours',
      );
      expect(vault.values, isEmpty);
    },
  );

  testWidgets(
    'the welcome screen signs in to the cloud first, with your own server second',
    (tester) async {
      final state = make(Server(valid: session))..start();
      await tester.pumpWidget(MailLessApp(state: state));
      await tester.pump();

      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Create an account'), findsOneWidget);

      await tester.ensureVisible(find.text('Use my own server'));
      await tester.tap(find.text('Use my own server'));
      await tester.pump();
      expect(find.text('Domain or URL'), findsOneWidget);
      await tester.tap(find.text('Back to MailLess Cloud'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, 'me@example.com');
      await tester.enterText(
        find.byType(TextField).last,
        'correct horse battery',
      );
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      await tester.pump();
      expect(state.stage, Stage.ready);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
