/// The handful of server routes that sign someone in. Everything after that is
/// the website's business.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

typedef Send = Future<Reply> Function(String method, Uri url, Object? body);

/// No `Origin` is sent, which is what the server's cross-origin check expects of
/// something that isn't a web page. Redirects aren't followed: a password must
/// not travel to another host.
Future<Reply> sendOverHttp(String method, Uri url, Object? body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    return await () async {
      final request = await client.openUrl(method, url);
      request.followRedirects = false;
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

class ServerInfo {
  const ServerInfo(
    this.mode, {
    this.email = false,
    this.googleClientId,
    this.terms,
    this.privacy,
  });
  final Mode mode;

  /// Accounts only: whether addresses and passwords work here, the client to
  /// ask Google for, and the operator's own pages.
  final bool email;
  final String? googleClientId, terms, privacy;
}

class Api {
  Api(this.origin, {this.send = sendOverHttp});
  final Uri origin;
  final Send send;

  Future<Reply> _ask(String method, String path, [Object? body]) async {
    try {
      return await send(method, origin.resolve(path), body);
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
    final extra = body?['extension'];
    if (extra is! Map) return ServerInfo(mode);
    String? text(String key) => extra[key] is String ? extra[key] : null;
    return ServerInfo(
      mode,
      email: extra['email'] == true,
      googleClientId: text('google_client_id'),
      terms: text('terms'),
      privacy: text('privacy'),
    );
  }

  /// Returns the cookies the server set: for the routes that sign in, that is
  /// the session.
  Future<List<String>> _post(String path, Map<String, String> body) async {
    final reply = await _ask('POST', path, body);
    if (reply.status == 200 && reply.body?['ok'] == true) return reply.cookies;
    final error = reply.body?['error'];
    final told = error is Map ? error : const {};
    throw ApiError(
      told['message'] as String? ?? 'That didn\'t work (${reply.status}).',
      code: told['code'] as String? ?? '',
      field: told['field'] as String?,
    );
  }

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
