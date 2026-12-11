/// The two things signing in needs from Android.
library;

import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

const cookieChannel = MethodChannel('mailless/cookies');

/// Gives the web view the session a native screen got. The headers go to
/// Android's cookie store unchanged, so the session stays out of reach of the
/// page's scripts; the web view plugin's own cookie setter would lose that.
Future<void> keepCookies(Uri origin, List<String> cookies) => cookieChannel
    .invokeMethod('set', {'url': origin.origin, 'cookies': cookies});

/// Android's account picker. Returns the token Google signed for [clientId],
/// the service's web client.
typedef AskGoogle = Future<String?> Function(String clientId);

Future<void>? _ready;

Future<String?> askGoogle(String clientId) async {
  // It must be set up exactly once.
  final ready = _ready ??= GoogleSignIn.instance.initialize(
    serverClientId: clientId,
  );
  try {
    await ready;
  } catch (_) {
    _ready = null;
    rethrow;
  }
  final account = await GoogleSignIn.instance.authenticate();
  return account.authentication.idToken;
}
