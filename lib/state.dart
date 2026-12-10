import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api/client.dart';
import 'api/models.dart';

/// `welcome` is the first screen: sign in to MailLess Cloud, or choose your own server.
enum Stage { loading, welcome, connect, unreachable, setup, login, ready }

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
const _kindKey = 'server_kind'; // 'cloud' or 'self'

/// Which instance we're on, whether we're signed in, and the data every screen shares.
class AppState extends ChangeNotifier {
  AppState({
    this.vault = const SecureVault(),
    this.clientFactory = ApiClient.new,
    this.cloudAddress = cloudUrl,
  });

  final Vault vault;
  final ApiClient Function(String baseUrl, {String? cookie}) clientFactory;
  final String cloudAddress;

  Stage stage = Stage.loading;
  String? serverUrl;

  /// Signed in to MailLess Cloud, as opposed to an instance of your own.
  bool isCloud = false;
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
    if (serverUrl == null) return _go(Stage.welcome);
    // Versions before MailLess Cloud stored only an address: that is a self-hosted instance.
    isCloud = await vault.read(_kindKey) == 'cloud';
    final cookie = await vault.read(_cookieKey);
    if (isCloud && cookie == null) return _go(Stage.welcome);
    _open(serverUrl!, cookie);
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
        _go(isCloud ? Stage.welcome : Stage.login);
      }
    };
    _client = client;
  }

  /// From the welcome screen to the address box.
  void chooseOwnServer() {
    problem = null;
    _go(Stage.connect);
  }

  /// From the address box back to MailLess Cloud.
  void chooseCloud() {
    problem = null;
    _go(Stage.welcome);
  }

  /// Signs in to MailLess Cloud the way its website does, and keeps the session
  /// cookie. Throws [ApiError] if that fails.
  Future<void> signInToCloud(String email, String password) async {
    final signIn = clientFactory(cloudAddress);
    try {
      await signIn.post('/email/login', {
        'email': email.trim(),
        'password': password,
      }, authRoot);
    } finally {
      signIn.close();
    }
    final cookie = signIn.cookie;
    if (cookie == null) {
      throw ApiError(200, 'sign_in', 'Couldn\'t sign you in. Try again.');
    }
    await vault.write(_cookieKey, cookie);
    await vault.write(_urlKey, cloudAddress);
    await vault.write(_kindKey, 'cloud');
    isCloud = true;
    serverUrl = cloudAddress;
    _open(cloudAddress, cookie);
    await _apply(await _session());
  }

  /// Tries an address; only remembered once it answers like a MailLess instance.
  Future<void> connect(String input) async {
    final url = normalizeServerUrl(input);
    if (url == cloudAddress) {
      throw const FormatException(
        'That is MailLess Cloud. Go back and sign in with your email.',
      );
    }
    _client?.close();
    _client = null;
    // A cookie belongs to one instance: never carry it to another address.
    await vault.write(_cookieKey, null);
    isCloud = false;
    _open(url, null);
    final session = await _session();
    serverUrl = url;
    await vault.write(_urlKey, url);
    await vault.write(_kindKey, 'self');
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
    if (session['mode'] == 'accounts') {
      if (isCloud) {
        await vault.write(_cookieKey, null);
        problem = 'Your session ended. Sign in again.';
        return _go(Stage.welcome);
      }
      // A MailLess Cloud address typed as "your own server": its sign-in is a web page.
      problem =
          'That address is a MailLess Cloud service. The app signs in to ${Uri.parse(cloudAddress).host} from its first screen.';
      return _go(Stage.unreachable);
    }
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
    _go(isCloud ? Stage.welcome : Stage.login);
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
    await vault.write(_kindKey, null);
    final wasCloud = isCloud;
    isCloud = false;
    _forgetData();
    problem = null;
    // serverUrl is kept in memory to prefill the address box, unless it was the cloud's.
    if (wasCloud) serverUrl = null;
    _go(wasCloud ? Stage.welcome : Stage.connect);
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
