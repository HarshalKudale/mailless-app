import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mailless/api/client.dart';

http.Response json(
  Object body, [
  int status = 200,
  Map<String, String> headers = const {},
]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json', ...headers},
);

void main() {
  test('keeps the session cookie and sends it back, with no Origin', () async {
    final seen = <http.BaseRequest>[];
    final api = ApiClient(
      'https://x.test',
      client: MockClient((r) async {
        seen.add(r);
        return r.url.path.endsWith('/login')
            ? json(
                {'ok': true},
                200,
                {
                  'set-cookie': 'cmfr_session=123.abc; Max-Age=604800; Path=/; HttpOnly; Secure; SameSite=Strict',
                },
              )
            : json({'ok': true});
      }),
    );
    await api.post('/login', {'password': 'p'});
    await api.post('/messages/read-all');
    expect(seen.last.headers['cookie'], 'cmfr_session=123.abc');
    expect(
      seen.last.headers.keys.map((k) => k.toLowerCase()),
      isNot(contains('origin')),
    );
    expect(
      seen.last.url.toString(),
      'https://x.test/api/admin/messages/read-all',
    );
    expect(seen.every((r) => !r.followRedirects), isTrue);
  });

  test(
    'signs out when the session is gone, but not on a wrong password',
    () async {
      var code = 'invalid_credentials';
      var signedOut = 0;
      final api = ApiClient(
        'https://x.test',
        cookie: 'cmfr_session=old',
        client: MockClient(
          (r) async => json({
            'ok': false,
            'error': {'code': code, 'message': 'No'},
          }, 401),
        ),
      )..onSignedOut = () => signedOut++;
      await expectLater(api.post('/password'), throwsA(isA<ApiError>()));
      expect((signedOut, api.cookie), (0, 'cmfr_session=old'));
      code = 'unauthenticated';
      await expectLater(api.get('/inboxes'), throwsA(isA<ApiError>()));
      expect((signedOut, api.cookie), (1, null));
    },
  );

  test('finds the session among other cookies, joined into one header', () async {
    // Cloudflare can add its own, and their expiry dates contain commas.
    const cloudflare =
        '__cf_bm=abc; path=/; expires=Mon, 07-Dec-26 20:30:00 GMT; HttpOnly; Secure; SameSite=None';
    const session =
        'cmfr_session=1.xyz; Max-Age=604800; Path=/; HttpOnly; Secure; SameSite=Strict';
    for (final header in [
      '$cloudflare, $session',
      '$session, $cloudflare',
      '$cloudflare,$session',
    ]) {
      final api = ApiClient(
        'https://x.test',
        client: MockClient(
          (_) async => json({'ok': true}, 200, {'set-cookie': header}),
        ),
      );
      await api.post('/login', {'password': 'p'});
      expect(api.cookie, 'cmfr_session=1.xyz', reason: header);
    }
  });

  test('explains Cloudflare Access and a non-MailLess answer', () async {
    final access = ApiClient(
      'https://x.test',
      client: MockClient(
        (r) async => http.Response(
          '',
          302,
          headers: {
            'location': 'https://t.cloudflareaccess.com/cdn-cgi/access/login',
          },
        ),
      ),
    );
    await expectLater(
      access.get('/session'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'access')),
    );
    final other = ApiClient(
      'https://x.test',
      client: MockClient((r) async => http.Response('<html>', 200)),
    );
    await expectLater(
      other.get('/session'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'not_mailless')),
    );
  });
}
