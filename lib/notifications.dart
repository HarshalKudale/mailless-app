/// What this phone wants to hear about, and telling MailLess Cloud so. Your own
/// server sends nothing yet.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'device.dart';
import 'push.dart';

const _token = 'push_token';
const _asked = 'notify_asked';
const _messages = 'notify_messages';
const _failures = 'notify_failures';
const _previews = 'notify_previews';
const _muted = 'notify_muted';

class Notifications {
  Notifications(this.prefs, this.push, this.cloud);
  final SharedPreferences prefs;
  final Push push;

  /// MailLess Cloud, which is where phones are registered.
  final Api cloud;

  bool get newMessages => prefs.getBool(_messages) ?? true;
  bool get relayFailures => prefs.getBool(_failures) ?? true;
  bool get previews => prefs.getBool(_previews) ?? true;

  /// Inboxes this phone says nothing about.
  Set<String> get muted => {...?prefs.getStringList(_muted)};

  Future<void> choose({
    bool? newMessages,
    bool? relayFailures,
    bool? previews,
    Set<String>? muted,
  }) async {
    if (newMessages != null) await prefs.setBool(_messages, newMessages);
    if (relayFailures != null) await prefs.setBool(_failures, relayFailures);
    if (previews != null) await prefs.setBool(_previews, previews);
    if (muted != null) await prefs.setStringList(_muted, muted.toList());
  }

  /// Whether this build and the service can send anything at all.
  Future<bool> possible() async =>
      await push.available() && (await cloud.info()).push;

  /// Whether to put the question to someone who has just signed in: once.
  Future<bool> worthAsking() async {
    if (prefs.getBool(_asked) == true) return false;
    try {
      return await possible() && !await push.allowed();
    } catch (_) {
      return false;
    }
  }

  Future<void> asked() => prefs.setBool(_asked, true);

  /// Registering and forgetting happen one at a time, in the order asked.
  Future<void> _before = Future.value();

  Future<bool> _next(Future<void> Function() action) {
    final done = _before.then((_) async {
      try {
        await action();
        return true;
      } catch (_) {
        // Offline, or the session has ended. It is tried again later.
        return false;
      }
    });
    _before = done;
    return done;
  }

  /// Tells the service where to send, and what. Also how it knows the app is
  /// still in use. False if it couldn't be told.
  Future<bool> sync() => _next(() async {
    if (!await possible() || !await push.allowed()) return;
    final token = await push.token();
    if (token == null) return;
    await cloud.registerDevice(await readCookies(cloud.origin), {
      'token': token,
      'new_messages': newMessages,
      'relay_failures': relayFailures,
      'previews': previews,
      'muted': muted.toList(),
    });
    await prefs.setString(_token, token);
  });

  /// Stops notifications, on signing out. Does nothing if there were none.
  Future<bool> forget() => _next(() async {
    final token = prefs.getString(_token);
    if (token == null) return;
    // Either of these silences the phone, so one failing is no matter.
    var dropped = false;
    try {
      await push.drop();
      dropped = true;
    } catch (_) {}
    try {
      await cloud.forgetDevice(token);
    } catch (_) {
      if (!dropped) rethrow;
    }
    await prefs.remove(_token);
  });
}
