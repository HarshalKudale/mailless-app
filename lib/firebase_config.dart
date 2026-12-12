/// The four values that tell the app which Firebase project to use. A server
/// can hand them over; none of them is secret (they are in every APK built
/// with the project).
library;

import 'dart:convert';

class FirebaseConfig {
  const FirebaseConfig({
    required this.apiKey,
    required this.appId,
    required this.messagingSenderId,
    required this.projectId,
  });

  final String apiKey, appId, messagingSenderId, projectId;

  /// What a server sent, or null if it isn't all there. A server that sends
  /// half of it sends nothing.
  static FirebaseConfig? from(Object? value) {
    if (value is! Map) return null;
    String? text(String key) {
      final it = value[key];
      return it is String && it.trim().isNotEmpty && it.length < 300
          ? it.trim()
          : null;
    }

    final apiKey = text('apiKey'),
        appId = text('appId'),
        sender = text('messagingSenderId'),
        project = text('projectId');
    if (apiKey == null || appId == null || sender == null || project == null) {
      return null;
    }
    return FirebaseConfig(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: sender,
      projectId: project,
    );
  }

  /// What is kept on the phone, read back with [parse].
  String toJson() => jsonEncode({
    'apiKey': apiKey,
    'appId': appId,
    'messagingSenderId': messagingSenderId,
    'projectId': projectId,
  });

  static FirebaseConfig? parse(String? json) {
    if (json == null) return null;
    try {
      return from(jsonDecode(json));
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is FirebaseConfig &&
      other.apiKey == apiKey &&
      other.appId == appId &&
      other.messagingSenderId == messagingSenderId &&
      other.projectId == projectId;

  @override
  int get hashCode => Object.hash(apiKey, appId, messagingSenderId, projectId);
}
