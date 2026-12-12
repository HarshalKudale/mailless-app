/// The handful of server routes the app calls itself: signing someone in, and
/// the phone's notifications (the same on MailLess Cloud and on your own). Everything else is the website's business.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'firebase_config.dart';

/// What a server answered.
class Reply {
  const Reply(this.status, {this.body, this.cookies = const [], this.location});
  final int status;

  /// Null when the answer wasn't a JSON object.
  final Map<String, dynamic>? body;

  /// The `Set-Cookie` headers, exactly as sent.
  final List<String> cookies;
  final String? location;
}

typedef Send = Future<Reply> Function(
  String method,
  Uri url,
  Object? body, {
  String? cookie,
});

/// No `Origin` is sent, which is what the server's cross-origin check expects of
/// something that isn't a web page. Redirects aren't followed: a password must
/// not travel to another host.
Future<Reply> sendOverHttp(
  String method,
  Uri url,
  Object? body, {
  String? cookie,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    return await () async {
      final request = await client.openUrl(method, url);
      request.followRedirects = false;
      if (cookie != null) {
        request.headers.set(HttpHeaders.cookieHeader, cookie);
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      Object? json;
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
      return Reply(
        response.statusCode,
        body: json is Map<String, dynamic> ? json : null,
        cookies: response.headers[HttpHeaders.setCookieHeader] ?? const [],
        location: response.headers.value(HttpHeaders.locationHeader),
      );
    }().timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}

class ApiError implements Exception {
  ApiError(this.message, {this.code = '', this.field});
  final String message, code;
  final String? field;

  @override
  String toString() => message;
}

/// How an instance signs people in.
enum Mode {
  /// One password: your own instance.
  password,

  /// Your own instance, with no password yet.
  setup,

  /// Behind Cloudflare Access, whose sign-in is a web page of Cloudflare's.
  access,

  /// Accounts: MailLess Cloud.
  accounts,
}

/// An inbox, as much of it as App settings lists.
typedef Inbox = ({String id, String name});

class ServerInfo {
  const ServerInfo(
    this.mode, {
    this.email = false,
    this.googleClientId,
    this.terms,
    this.privacy,
    this.push = false,
    this.firebase,
  });
  final Mode mode;

  /// Accounts only: whether addresses and passwords work here, the client to
  /// ask Google for, and the operator's own pages.
  final bool email;
  final String? googleClientId, terms, privacy;

  /// Whether the server sends notifications: the Firebase secret is set on it.
  final bool push;

  /// The Firebase project the server sends with, if it names one: the app
  /// starts with that instead of the one it was built with.
  final FirebaseConfig? firebase;
}

class Api {
  Api(this.origin, {this.send = sendOverHttp});
  final Uri origin;
  final Send send;

  Future<Reply> _ask(
    String method,
    String path, [
    Object? body,
    String? cookie,
  ]) async {
    try {
      return await send(method, origin.resolve(path), body, cookie: cookie);
    } on TlsException {
      throw ApiError('The secure connection failed. Check the address.');
    } on TimeoutException {
      throw ApiError('The server took too long to answer.');
    } on IOException {
      throw ApiError('Couldn\'t reach it. Check your connection.');
    }
  }

  /// Throws if the address doesn't answer as a MailLess.
  Future<ServerInfo> info() async {
    final reply = await _ask('GET', '/api/admin/session');
    final to = Uri.tryParse(reply.location ?? '');
    if (reply.status >= 300 &&
        reply.status < 400 &&
        (to?.host.endsWith('.cloudflareaccess.com') ?? false)) {
      return const ServerInfo(Mode.access);
    }
    final body = reply.body;
    final mode = Mode.values.asNameMap()[body?['mode']];
    if (mode == null || body?['version'] is! String) {
      throw ApiError('That address didn\'t answer like a MailLess instance.');
    }
    // Your own instance says so at the top, MailLess Cloud with its other facts.
    final extra = body?['extension'];
    final sends = body?['push'] == true;
    final project = FirebaseConfig.from(body?['push_config']);
    if (extra is! Map) {
      return ServerInfo(mode, push: sends, firebase: sends ? project : null);
    }
    String? text(String key) => extra[key] is String ? extra[key] : null;
    return ServerInfo(
      mode,
      email: extra['email'] == true,
      googleClientId: text('google_client_id'),
      terms: text('terms'),
      privacy: text('privacy'),
      push: extra['push'] == true || sends,
      firebase: extra['push'] == true || sends
          ? FirebaseConfig.from(extra['push_config']) ?? project
          : null,
    );
  }

  /// Returns the cookies the server set: for the routes that sign in, that is
  /// the session.
  Future<List<String>> _post(String path, Map<String, String> body) async =>
      _answered(await _ask('POST', path, body)).cookies;

  Reply _answered(Reply reply) {
    if (reply.status == 200 && reply.body?['ok'] == true) return reply;
    final error = reply.body?['error'];
    final told = error is Map ? error : const {};
    throw ApiError(
      told['message'] as String? ?? 'That didn\'t work (${reply.status}).',
      code: told['code'] as String? ?? '',
      field: told['field'] as String?,
    );
  }

  // As someone signed in: [session] is the web view's cookies.
  Future<List<Inbox>> inboxes(String? session) async {
    final reply = _answered(
      await _ask('GET', '/api/admin/inboxes', null, session),
    );
    final list = reply.body?['inboxes'];
    return [
      for (final inbox in list is List ? list : const [])
        if (inbox case {'id': final String id, 'name': final String name})
          (id: id, name: name),
    ];
  }

  Future<void> registerDevice(
    String? session,
    Map<String, Object> device,
  ) async => _answered(await _ask('PUT', '/api/admin/push', device, session));

  /// Needs no session: by now it may be gone.
  Future<void> forgetDevice(String token) async =>
      _answered(await _ask('POST', '/api/push/forget', {'token': token}));

  // MailLess Cloud.
  Future<List<String>> emailSignIn(String email, String password) =>
      _post('/api/auth/email/login', {'email': email, 'password': password});

  /// Makes an account, or replaces a forgotten password.
  Future<void> emailLink(String email) =>
      _post('/api/auth/email/link', {'email': email});
  Future<List<String>> setPasswordFromLink(String token, String password) =>
      _post('/api/auth/email/password', {'token': token, 'password': password});
  Future<List<String>> googleSignIn(String idToken) =>
      _post('/api/auth/google/app', {'id_token': idToken});

  // Your own instance.
  Future<List<String>> signIn(String password) =>
      _post('/api/admin/login', {'password': password});
  Future<List<String>> setUp(String password) =>
      _post('/api/admin/setup', {'password': password});
  Future<List<String>> recover(String secret, String password) => _post(
    '/api/admin/recover',
    {'admin_password': secret, if (password.isNotEmpty) 'password': password},
  );
}
