import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api/client.dart';
import 'api/models.dart';

enum Stage { loading, connect, unreachable, setup, login, ready }

/// Small key/value store, so tests don't need the platform's keychain.
abstract class Vault {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureVault implements Vault {
  const SecureVault();
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      debugPrint('Could not read $key: $e');
      return null; // keys lost after a restore: start over rather than crash
    }
  }

  @override
  Future<void> write(String key, String? value) => value == null
      ? _storage.delete(key: key)
      : _storage.write(key: key, value: value);
}

const _urlKey = 'server_url';
const _cookieKey = 'session_cookie';

/// Which instance we're on, whether we're signed in, and the data every screen shares.
class AppState extends ChangeNotifier {
  AppState({
    this.vault = const SecureVault(),
    this.clientFactory = ApiClient.new,
  });

  final Vault vault;
  final ApiClient Function(String baseUrl, {String? cookie}) clientFactory;

  Stage stage = Stage.loading;
  String? serverUrl;
  String? problem;
  ApiClient? _client;
  ApiClient get api => _client!;

  List<Inbox>? inboxes;
  Instance? instance;
  String version = '';

  Inbox? inboxById(String? id) {
    for (final i in inboxes ?? const <Inbox>[]) {
      if (i.id == id) return i;
    }
    return null;
  }

  Future<void> start() async {
    serverUrl = await vault.read(_urlKey);
    if (serverUrl == null) return _go(Stage.connect);
    _open(serverUrl!, await vault.read(_cookieKey));
    await checkSession();
  }

  void _open(String url, String? cookie) {
    _client?.close();
    final client = clientFactory(url, cookie: cookie);
    client.onCookie = (value) async {
      if (identical(client, _client)) await vault.write(_cookieKey, value);
    };
    client.onSignedOut = () {
      if (identical(client, _client) && stage == Stage.ready) {
        _forgetData();
        problem = 'Your session ended. Sign in again.';
        _go(Stage.login);
      }
    };
    _client = client;
  }

  /// Tries an address; only remembered once it answers like a MailLess instance.
  Future<void> connect(String input) async {
    final url = normalizeServerUrl(input);
    _client?.close();
    _client = null;
    // A cookie belongs to one instance: never carry it to another address.
    await vault.write(_cookieKey, null);
    _open(url, null);
    final session = await _session();
    serverUrl = url;
    await vault.write(_urlKey, url);
    await _apply(session);
  }

  Future<Json> _session() async {
    final session = await api.get('/session');
    if (session['version'] is! String || session['mode'] is! String) {
      throw ApiError(
        200,
        'not_mailless',
        'That address didn\'t answer like a MailLess instance.',
      );
    }
    return session;
  }

  Future<void> checkSession() async {
    _go(Stage.loading);
    try {
      await _apply(await _session());
    } on ApiError catch (e) {
      problem = e.message;
      _go(Stage.unreachable);
    }
  }

  Future<void> _apply(Json session) async {
    version = session['version'] as String;
    problem = null;
    if (session['mode'] == 'setup') return _go(Stage.setup);
    if (session['authenticated'] == true) return _enter();
    if (session['mode'] == 'access') {
      problem = 'This instance uses Cloudflare Access, which the app can\'t sign in to yet.';
      return _go(Stage.unreachable);
    }
    _go(Stage.login);
  }

  Future<void> signIn(String password) async {
    await api.post('/login', {'password': password});
    await _enter();
  }

  Future<void> setUp(String password) async {
    await api.post('/setup', {'password': password});
    await _enter();
  }

  Future<void> _enter() async {
    problem = null;
    _go(Stage.ready);
    try {
      await Future.wait([refreshInboxes(), refreshInstance()]);
    } on ApiError {
      // Each screen shows its own error and can retry.
    }
  }

  Future<void> signOut() async {
    try {
      await api.post('/logout');
    } on ApiError {
      // Signing out locally matters more than telling the server.
    }
    api.cookie = null;
    await vault.write(_cookieKey, null);
    _forgetData();
    _go(Stage.login);
  }

  Future<void> forgetServer() async {
    if (_client?.cookie != null) {
      try {
        await api.post('/logout');
      } on ApiError {
        // Unreachable is a common reason to switch.
      }
    }
    _client?.close();
    _client = null;
    await vault.write(_cookieKey, null);
    await vault.write(_urlKey, null);
    _forgetData();
    problem = null;
    // serverUrl is kept in memory to prefill the address box.
    _go(Stage.connect);
  }

  void _forgetData() {
    inboxes = null;
    instance = null;
  }

  Future<void> refreshInboxes() async {
    final client = api;
    final r = await client.get('/inboxes');
    if (!identical(client, _client) || stage != Stage.ready) return;
    inboxes = [for (final j in jsonList(r['inboxes'])) Inbox(j)];
    notifyListeners();
  }

  /// For after a change, where a failed refresh shouldn't look like a failed action.
  Future<void> refreshQuietly() async {
    try {
      await refreshInboxes();
    } on ApiError {
      // The next refresh will catch up.
    }
  }

  Future<void> refreshInstance() async {
    final client = api;
    final r = await client.get('/instance');
    if (!identical(client, _client) || stage != Stage.ready) return;
    instance = Instance(r['instance'] as Json);
    notifyListeners();
  }

  void _go(Stage next) {
    stage = next;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  /// Rebuilds the caller when the state changes.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For callbacks and initState.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
