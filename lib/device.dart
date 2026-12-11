/// What the app needs from Android.
library;

import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

const cookieChannel = MethodChannel('mailless/cookies');
const appChannel = MethodChannel('mailless/app');

/// Gives the web view the session a native screen got. The headers go to
/// Android's cookie store unchanged, so the session stays out of reach of the
/// page's scripts; the web view plugin's own cookie setter would lose that.
Future<void> keepCookies(Uri origin, List<String> cookies) => cookieChannel
    .invokeMethod('set', {'url': origin.origin, 'cookies': cookies});

/// The web view's cookies for [origin], for the calls the app makes itself.
Future<String?> readCookies(Uri origin) =>
    cookieChannel.invokeMethod<String>('get', {'url': origin.origin});

Future<String> appVersion() async {
  try {
    return await appChannel.invokeMethod<String>('version') ?? '';
  } on MissingPluginException {
    return '';
  }
}

/// This app's page of Android's notification settings.
Future<void> openNotificationSettings() =>
    appChannel.invokeMethod('notificationSettings');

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
