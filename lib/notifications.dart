/// What this phone wants to hear about, and telling the server in use so: MailLess
/// Cloud, or your own, whichever you are signed in to. A server with the
/// Firebase secret set sends them; one without sends nothing.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'device.dart';
import 'push.dart';

const _token = 'push_token';

/// The server the token was given to, so that it is taken back from there, even
/// once the app is signed in to another.
const _origin = 'push_origin';
const _asked = 'notify_asked';
const _messages = 'notify_messages';
const _failures = 'notify_failures';
const _previews = 'notify_previews';
const _muted = 'notify_muted';

class Notifications {
  Notifications(
    this.prefs,
    this.push, {
    required this.current,
    required this.api,
  });
  final SharedPreferences prefs;
  final Push push;

  /// The address of the server in use, if there is one yet.
  final Uri? Function() current;

  /// Talks to a server.
  final Api Function(Uri origin) api;

  /// The server in use.
  Api? get server {
    final origin = current();
    return origin == null ? null : api(origin);
  }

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

  /// Makes the app use the Firebase project the server in use sends with, or
  /// the one it was built with if the server names none. Firebase takes its
  /// project once, when the app starts, so a change restarts the app: true if
  /// that is happening. Nothing changes if the server can't be asked.
  Future<bool> reconcile() async {
    final server = this.server;
    if (server == null) return false;
    try {
      final info = await server.info();
      final wanted = info.push ? info.firebase : null;
      if (wanted == await push.chosen()) return false;
      // A token belongs to one project: the old one is dropped while it is
      // still the one in use.
      await forget();
      await push.choose(wanted);
      await push.restart();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether the server in use sends anything at all.
  Future<bool> serverSends() async => (await server?.info())?.push ?? false;

  /// Whether this build and the server can send anything at all.
  Future<bool> possible() async =>
      await push.available() && await serverSends();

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

  /// Tells the server where to send, and what. Also how it knows the app is
  /// still in use. False if it couldn't be told.
  Future<bool> sync() => _next(() async {
    final server = this.server;
    if (server == null || !await possible() || !await push.allowed()) return;
    final token = await push.token();
    if (token == null) return;
    // Told to another server before: it hears no more.
    final before = prefs.getString(_origin);
    if (before != null && before != server.origin.origin) {
      await _tell(before, token);
    }
    await server.registerDevice(await readCookies(server.origin), {
      'token': token,
      'new_messages': newMessages,
      'relay_failures': relayFailures,
      'previews': previews,
      'muted': muted.toList(),
    });
    await prefs.setString(_token, token);
    await prefs.setString(_origin, server.origin.origin);
  });

  /// Takes the token back from the server it was given to. Nothing is thrown:
  /// a server that is gone has no more to say, and the token is dropped anyway.
  Future<void> _tell(String origin, String token) async {
    try {
      await api(Uri.parse(origin)).forgetDevice(token);
    } catch (_) {}
  }

  /// Stops notifications, on signing out or changing server. Does nothing if
  /// there were none.
  Future<bool> forget() => _next(() async {
    final token = prefs.getString(_token);
    if (token == null) return;
    // Either of these silences the phone, so one failing is no matter.
    var dropped = false;
    try {
      await push.drop();
      dropped = true;
    } catch (_) {}
    final origin = prefs.getString(_origin);
    if (origin != null) {
      try {
        await api(Uri.parse(origin)).forgetDevice(token);
      } catch (_) {
        if (!dropped) rethrow;
      }
    } else if (!dropped) {
      throw StateError('nothing was done');
    }
    await prefs.remove(_token);
    await prefs.remove(_origin);
  });
}
