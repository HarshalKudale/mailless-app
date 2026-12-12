/// Firebase Cloud Messaging, behind the few things the app needs of it.
///
/// This uses registration tokens, which Firebase now marks deprecated in favour
/// of installation IDs. That way is opt-in, and the service sends to tokens.
library;

// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_config.dart';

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

  /// The Firebase project a server asked for, kept for the next start; null if
  /// the app uses the one it was built with.
  Future<FirebaseConfig?> chosen();

  /// Keeps it, or with null forgets it. It is used from the next start on.
  Future<void> choose(FirebaseConfig? config);

  /// Starts the app over. Firebase takes its project once, when the app starts.
  Future<void> restart();
}

class FirebasePush implements Push {
  /// The Android side starts Firebase when the app starts, with the project
  /// kept by [choose] if there is one (MailLessApplication.kt).
  static const _app = MethodChannel('mailless/app');

  Future<bool>? _ready;

  @override
  Future<FirebaseConfig?> chosen() async =>
      FirebaseConfig.parse(await _app.invokeMethod<String>('firebase'));

  @override
  Future<void> choose(FirebaseConfig? config) =>
      _app.invokeMethod('useFirebase', config?.toJson());

  @override
  Future<void> restart() => _app.invokeMethod('restart');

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
