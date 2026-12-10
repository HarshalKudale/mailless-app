import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message, {this.field, this.data});

  /// 0 when the request never got an answer.
  final int status;
  final String code;
  final String message;
  final String? field;
  final Json? data;

  @override
  String toString() => message;
}

bool _isLocalHost(String host) {
  if (host == 'localhost' || host.endsWith('.local') || host == '::1') {
    return true;
  }
  final ip = InternetAddress.tryParse(host);
  if (ip == null || ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return b[0] == 127 ||
      b[0] == 10 ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31);
}

/// Turns what a person types ("mail.example.com", "https://x.workers.dev/mail")
/// into the instance's origin. Plain http is only allowed on a local network,
/// because the password travels with the request.
String normalizeServerUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Enter your MailLess address.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.host.contains('%') ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException(
      'That isn\'t a web address. Try something like mail.example.com.',
    );
  }
  if (uri.scheme == 'http' && !_isLocalHost(uri.host)) {
    throw const FormatException(
      'Use https:// here. Plain http would send your password unprotected.',
    );
  }
  return uri.origin;
}

const _cookieName = 'cmfr_session';
const _adminRoot = '/api/admin';

/// Where MailLess Cloud's sign-in lives, outside the dashboard API.
const authRoot = '/api/auth';

/// MailLess Cloud's address. Override with `--dart-define=CLOUD_URL=...` to try
/// a local or staging deployment.
const cloudUrl = String.fromEnvironment(
  'CLOUD_URL',
  defaultValue: 'https://mailless.harshalkudale.com',
);

/// Talks to the Worker's dashboard API (`/api/admin/*`), the same routes the web
/// dashboard uses. The session is the cookie the Worker sets at sign-in; no
/// `Origin` header is sent, which is what its cross-origin check expects.
class ApiClient {
  ApiClient(this.baseUrl, {this.cookie, http.Client? client})
    : _http = client ?? http.Client();

  final String baseUrl;

  /// `cmfr_session=<value>`, or null when signed out.
  String? cookie;

  /// Called when the Worker sets or clears the session cookie.
  Future<void> Function(String? cookie)? onCookie;

  /// Called when a signed-in request is refused because the session is gone.
  void Function()? onSignedOut;

  Future<Json> get(String path, {Duration? timeout}) =>
      _send('GET', path, null, timeout);
  Future<Json> post(String path, [Object? body, String root = _adminRoot]) =>
      _send('POST', path, body ?? const <String, Object>{}, null, root);
  Future<Json> put(String path, Object body) => _send('PUT', path, body, null);
  Future<Json> patch(String path, Object body) =>
      _send('PATCH', path, body, null);
  Future<Json> delete(String path) => _send('DELETE', path, null, null);

  void close() => _http.close();

  final http.Client _http;

  Future<Json> _send(
    String method,
    String path,
    Object? body,
    Duration? timeout, [
    String root = _adminRoot,
  ]) async {
    final request = http.Request(method, Uri.parse('$baseUrl$root$path'))
      // A redirect is never followed: the cookie must not travel to another host.
      ..followRedirects = false;
    if (cookie != null) request.headers['cookie'] = cookie!;
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await () async {
        return http.Response.fromStream(await _http.send(request));
      }().timeout(timeout ?? const Duration(seconds: 30));
    } on TimeoutException {
      throw ApiError(0, 'network', 'The server took too long to answer.');
    } on TlsException {
      throw ApiError(
        0,
        'network',
        'The secure connection failed. Check the address.',
      );
    } on SocketException {
      throw ApiError(
        0,
        'network',
        'Couldn\'t reach the server. Check the address and your connection.',
      );
    } on http.ClientException {
      throw ApiError(
        0,
        'network',
        'Couldn\'t reach the server. Check the address and your connection.',
      );
    }

    final location = response.headers['location'] ?? '';
    if (response.statusCode >= 300 && response.statusCode < 400) {
      if (location.contains('cloudflareaccess.com') ||
          location.contains('/cdn-cgi/access/')) {
        throw ApiError(
          response.statusCode,
          'access',
          'This instance is behind Cloudflare Access, which the app can\'t sign in to yet.',
        );
      }
      throw ApiError(
        response.statusCode,
        'redirect',
        'The server redirected elsewhere${location.isEmpty ? '' : ' ($location)'}. Enter that address instead.',
      );
    }

    await _takeCookie(response.headers['set-cookie']);

    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      data = null;
    }
    final json = data is Json ? data : null;
    final ok = response.statusCode >= 200 && response.statusCode < 300;
    if (!ok || json == null || json['ok'] == false) {
      final error = json?['error'] is Json ? json!['error'] as Json : const {};
      final code = error['code'] as String? ?? (ok ? 'not_mailless' : 'error');
      if (response.statusCode == 401 &&
          (code == 'unauthenticated' || code == 'setup_required')) {
        await _setCookie(null);
        onSignedOut?.call();
      }
      throw ApiError(
        response.statusCode,
        code,
        error['message'] as String? ??
            (ok
                ? 'That address didn\'t answer like a MailLess instance.'
                : 'Request failed (${response.statusCode})'),
        field: error['field'] as String?,
        data: json,
      );
    }
    return json;
  }

  Future<void> _takeCookie(String? header) async {
    if (header == null) return;
    // Several Set-Cookie headers arrive joined by commas.
    final match = RegExp('(?:^|,\\s*)$_cookieName=([^;,]*)').firstMatch(header);
    if (match == null) return;
    final value = match.group(1)!;
    await _setCookie(value.isEmpty ? null : '$_cookieName=$value');
  }

  Future<void> _setCookie(String? value) async {
    if (value == cookie) return;
    cookie = value;
    await onCookie?.call(value);
  }
}
