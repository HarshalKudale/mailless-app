/// Firebase Cloud Messaging, behind the few things the app needs of it.
///
/// This uses registration tokens, which Firebase now marks deprecated in favour
/// of installation IDs. That way is opt-in, and the service sends to tokens.
library;

// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

/// The message a tapped notification was about.
typedef Tapped = ({String inbox, String message});

abstract class Push {
  /// Whether this build was made with Firebase (README, Notifications).
  Future<bool> available();

  /// Whether Android lets the app show notifications.
  Future<bool> allowed();

  /// Asks for that, if Android still lets the app ask.
  Future<bool> ask();

  Future<String?> token();

  /// A token Firebase replaced.
  Stream<String> get tokens;

  /// Makes the token worthless.
  Future<void> drop();

  /// Notifications tapped, including the one that opened the app.
  Stream<Tapped> get tapped;
}

class FirebasePush implements Push {
  Future<bool>? _ready;

  @override
  Future<bool> available() => _ready ??= () async {
    try {
      await Firebase.initializeApp();
      return true;
    } catch (_) {
      return false;
    }
  }();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  bool _yes(NotificationSettings s) =>
      s.authorizationStatus == AuthorizationStatus.authorized;

  @override
  Future<bool> allowed() async =>
      await available() && _yes(await _messaging.getNotificationSettings());

  @override
  Future<bool> ask() async =>
      await available() && _yes(await _messaging.requestPermission());

  @override
  Future<String?> token() async =>
      await available() ? _messaging.getToken() : null;

  @override
  Stream<String> get tokens async* {
    if (await available()) yield* _messaging.onTokenRefresh;
  }

  @override
  Future<void> drop() async {
    if (await available()) await _messaging.deleteToken();
  }

  @override
  Stream<Tapped> get tapped async* {
    if (!await available()) return;
    final first = _of(await _messaging.getInitialMessage());
    if (first != null) yield first;
    await for (final message in FirebaseMessaging.onMessageOpenedApp) {
      final tapped = _of(message);
      if (tapped != null) yield tapped;
    }
  }

  Tapped? _of(RemoteMessage? message) {
    final inbox = message?.data['inbox'], id = message?.data['message'];
    return inbox is String && id is String ? (inbox: inbox, message: id) : null;
  }
}
