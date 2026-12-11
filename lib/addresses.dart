import 'dart:io';

/// MailLess Cloud's address. Override with `--dart-define=CLOUD_URL=...` to try
/// a local or staging deployment. It has to be https, or http on a local
/// network.
const cloudUrl = String.fromEnvironment(
  'CLOUD_URL',
  defaultValue: 'https://mailless.harshalkudale.com',
);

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

/// A saved self-hosted address, checked again as if it were typed: one saved by
/// an older version, or changed on the phone, must not open plain http to the
/// internet. Null means use MailLess Cloud.
String? savedServer(String? stored) {
  if (stored == null) return null;
  try {
    return normalizeServerUrl(stored);
  } on FormatException {
    return null;
  }
}

/// MailLess Cloud's address, held to the same rule: a build pointed at plain
/// http on the internet stops at start rather than sending passwords over it.
Uri cloudOrigin([String url = cloudUrl]) => Uri.parse(normalizeServerUrl(url));
