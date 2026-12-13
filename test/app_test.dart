import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postsink/api.dart';
import 'package:postsink/device.dart';
import 'package:postsink/firebase_config.dart';
import 'package:postsink/main.dart';
import 'package:postsink/push.dart';
import 'package:postsink/server.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fake_web_view.dart';

/// PostSink Cloud, in a build that has one.
final cloud = Uri.parse('https://mailless.harshalkudale.com');

const _session =
    'cmfr_session=s; Max-Age=604800; Path=/; HttpOnly; Secure; SameSite=Strict';

Object _json(FirebaseConfig c) => jsonDecode(c.toJson());

/// PostSink Cloud at one address, an instance of your own at any other.
class _Servers {
  /// Each request, as "METHOD url body".
  final asked = <String>[];
  var own = 'password';
  var google = true;
  var push = true;

  /// Whether your own instance has the Firebase secret.
  var ownPush = true;

  /// The Firebase project each says to use, if any.
  FirebaseConfig? ownFirebase, cloudFirebase;
  Reply? refuse;

  /// Nothing answers.
  var down = false;

  /// The cookie each request carried, in the order of [asked].
  final cookies = <String?>[];

  Future<Reply> send(
    String method,
    Uri url,
    Object? body, {
    String? cookie,
  }) async {
    cookies.add(cookie);
    asked.add('$method $url ${body ?? ''}'.trim());
    if (down) return const Reply(503);
    if (url.path == '/api/admin/session') {
      final cloud = url.host == 'mailless.harshalkudale.com';
      return Reply(
        200,
        body: {
          'mode': cloud ? 'accounts' : own,
          'version': '1.0.0',
          if (!cloud && ownPush) 'push': true,
          if (!cloud && ownPush && ownFirebase != null)
            'push_config': _json(ownFirebase!),
          if (cloud)
            'extension': {
              'email': true,
              'google_client_id': google ? 'web-client' : null,
              'push': push,
              if (cloudFirebase != null) 'push_config': _json(cloudFirebase!),
            },
        },
      );
    }
    if (url.path == '/api/admin/inboxes') {
      return const Reply(
        200,
        body: {
          'ok': true,
          'inboxes': [
            {'id': 'i1', 'name': 'Contact form'},
            {'id': 'i2', 'name': 'Billing worker'},
          ],
        },
      );
    }
    return refuse ?? const Reply(200, body: {'ok': true}, cookies: [_session]);
  }
}

/// A phone's side of Firebase. Without [built], the build has none.
class _Phone implements Push {
  var built = false;
  var permitted = false;
  var asks = 0;
  var dropped = 0;
  var restarts = 0;

  /// The project the app was told to start with; null is the built-in one.
  FirebaseConfig? project;
  final taps = StreamController<Tapped>.broadcast();

  @override
  Future<bool> available() async => built;
  @override
  Future<bool> allowed() async => built && permitted;
  @override
  Future<bool> ask() async {
    asks++;
    return permitted = true;
  }

  @override
  Future<String?> token() async => 'this-phone';
  @override
  Stream<String> get tokens => const Stream.empty();
  @override
  Future<void> drop() async => dropped++;
  @override
  Stream<Tapped> get tapped => taps.stream;
  @override
  Future<FirebaseConfig?> chosen() async => project;
  @override
  Future<void> choose(FirebaseConfig? config) async => project = config;
  @override
  Future<void> restart() async => restarts++;
}

void main() {
  late FakeWebViews web;
  late _Servers servers;
  late _Phone phone;
  late StreamController<Uri> links;

  /// What was given to Android's cookie store.
  late List<Object?> kept;

  setUp(() {
    WebViewPlatform.instance = web = FakeWebViews();
    servers = _Servers();
    phone = _Phone();
    links = StreamController<Uri>.broadcast();
    kept = [];
  });

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<SharedPreferences> open(
    WidgetTester tester, [
    Map<String, Object> stored = const {},
    AskGoogle? google,
    bool hasCloud = true,
  ]) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      cookieChannel,
      (MethodCall call) async {
        if (call.method == 'get') return 'cmfr_session=s';
        kept.add(call.arguments);
        return null;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      appChannel,
      (call) async => call.method == 'version' ? '9.9.9' : null,
    );
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      PostSinkApp(
        prefs: prefs,
        links: links.stream,
        push: phone,
        cloud: hasCloud ? cloud : null,
        send: servers.send,
        splash: Duration.zero,
        google: google ?? (clientId) async => 'token-for-$clientId',
      ),
    );
    // Signed in, the app shows the dashboard's splash, which never settles.
    if (stored['signed_in'] != true) {
      await tester.pumpAndSettle();
    } else {
      await wait(tester);
    }
    return prefs;
  }

  /// Taps, and lets the request and the new screen happen. The web view's own
  /// spinner never settles, so this doesn't wait for that.
  Future<void> press(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await wait(tester);
  }

  Finder field(int n) => find.byType(TextField).at(n);

  testWidgets('first launch: onboarding, then a native sign-in, no web view', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Every form lands in one inbox.'), findsOneWidget);
    await press(tester, 'Next');
    expect(find.text('Sent on to where you actually look.'), findsOneWidget);
    await press(tester, 'Next');
    await press(tester, 'I already have an account');
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Use self deployed'), findsOneWidget);
    expect(web.loaded, isEmpty);
  });

  testWidgets('onboarding can go straight to making an account', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Skip');
    await press(tester, 'PostSink Cloud');
    expect(find.text('Get your inbox address'), findsNothing);
    expect(find.text('Email me a link'), findsOneWidget);
  });

  testWidgets('onboarding to your own server, and backing out of it', (
    tester,
  ) async {
    final prefs = await open(tester);
    await press(tester, 'Skip');
    await press(tester, 'Use self deployed');
    expect(find.text('Domain or URL'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Where does your mail live?'), findsOneWidget);
    expect(prefs.getBool('onboarded'), null);
  });

  testWidgets('the splash gives way', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarded': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      PostSinkApp(
        prefs: prefs,
        links: links.stream,
        push: phone,
        cloud: cloud,
        send: servers.send,
      ),
    );
    expect(find.text('Your mail keeps arriving.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back.'), findsOneWidget);
  });

  testWidgets('email and password: the session goes to the web view', (
    tester,
  ) async {
    final prefs = await open(tester, {'onboarded': true});
    await tester.enterText(field(0), 'alex@example.com ');
    await tester.enterText(field(1), 'a long password');
    await press(tester, 'Sign in');
    expect(
      servers.asked.last,
      'POST https://mailless.harshalkudale.com/api/auth/email/login '
      '{email: alex@example.com, password: a long password}',
    );
    expect(kept.single, {
      'url': 'https://mailless.harshalkudale.com',
      'cookies': [_session],
    });
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/mail');
    expect(prefs.getBool('signed_in'), true);

    // The website asking for a sign-in brings the app's own screen back.
    web.moveTo('https://mailless.harshalkudale.com/login?back=%2Fmail');
    await tester.pumpAndSettle();
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(prefs.getBool('signed_in'), false);
  });

  testWidgets('a wrong password stays on the native screen', (tester) async {
    servers.refuse = const Reply(
      401,
      body: {
        'ok': false,
        'error': {'message': 'Wrong email or password.'},
      },
    );
    await open(tester, {'onboarded': true});
    await press(tester, 'Sign in');
    expect(find.text('Wrong email or password.'), findsOneWidget);
    expect(web.loaded, isEmpty);
    expect(kept, isEmpty);
  });

  testWidgets('Google: the picker\'s token is what signs in', (tester) async {
    await open(tester, {'onboarded': true});
    await press(tester, 'Continue with Google');
    expect(
      servers.asked.last,
      'POST https://mailless.harshalkudale.com/api/auth/google/app '
      '{id_token: token-for-web-client}',
    );
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/mail');
  });

  testWidgets('no Google button where the server has no client for it', (
    tester,
  ) async {
    servers.google = false;
    await open(tester, {'onboarded': true});
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('forgot password and new account both send the link', (
    tester,
  ) async {
    await open(tester, {'onboarded': true});
    await press(tester, 'Forgot it?');
    await tester.enterText(field(0), 'alex@example.com');
    await press(tester, 'Email me a link');
    expect(servers.asked.last, contains('/api/auth/email/link'));
    expect(find.text('It\'s in the post.'), findsOneWidget);
    await press(tester, 'Back to sign in');
    await press(tester, 'Get your inbox address');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('the emailed link opens a native screen, once', (tester) async {
    final prefs = await open(tester, {
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    final link = Uri.parse(
      'https://mailless.harshalkudale.com/set-password#token=t1',
    );
    links.add(link);
    await tester.pumpAndSettle();
    await tester.enterText(field(0), 'a long password');
    await press(tester, 'Save and sign in');
    expect(
      servers.asked.last,
      'POST https://mailless.harshalkudale.com/api/auth/email/password '
      '{token: t1, password: a long password}',
    );
    expect(prefs.getString('server'), null);
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/mail');

    // Android handing the same link over again changes nothing.
    links.add(link);
    await tester.pump();
    expect(find.text('One last thing.'), findsNothing);
  });

  testWidgets('your own server: password, and the way back', (tester) async {
    final prefs = await open(tester, {
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    await tester.enterText(field(0), 'hunter2hunter2');
    await press(tester, 'Sign in');
    expect(
      servers.asked.last,
      'POST https://mail.example.com/api/admin/login '
      '{password: hunter2hunter2}',
    );
    expect(web.loaded.single, 'https://mail.example.com/mail');

    web.moveTo('https://mail.example.com/login');
    await tester.pumpAndSettle();
    await press(tester, 'Use PostSink Cloud');
    expect(prefs.getString('server'), null);
    expect(find.text('Welcome back.'), findsOneWidget);
  });

  testWidgets('your own server: forgot the password', (tester) async {
    await open(tester, {
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    await press(tester, 'Forgot password?');
    await tester.enterText(field(0), 'the-admin-secret');
    await tester.enterText(field(1), 'short');
    await press(tester, 'Sign in');
    expect(find.text('Use at least 12 characters.'), findsOneWidget);
    await tester.enterText(field(1), '');
    await press(tester, 'Sign in');
    expect(
      servers.asked.last,
      'POST https://mail.example.com/api/admin/recover '
      '{admin_password: the-admin-secret}',
    );
    expect(web.loaded.single, 'https://mail.example.com/mail');
  });

  testWidgets('the keyboard\'s Next goes from field to field', (tester) async {
    await open(tester, {'onboarded': true});
    bool typing(int n) => tester
        .widget<EditableText>(find.byType(EditableText).at(n))
        .focusNode
        .hasFocus;
    await tester.tap(field(0));
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(typing(1), true);
  });

  testWidgets('your own server, brand new: choose its password', (
    tester,
  ) async {
    servers.own = 'setup';
    await open(tester, {
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    await tester.enterText(field(0), 'a long password');
    await tester.enterText(field(1), 'a long passwor');
    await press(tester, 'Set password and continue');
    expect(find.text('The passwords don\'t match.'), findsOneWidget);
    await tester.enterText(field(1), 'a long password');
    await press(tester, 'Set password and continue');
    expect(servers.asked.last, contains('/api/admin/setup'));
    expect(web.loaded.single, 'https://mail.example.com/mail');
  });

  testWidgets('behind Cloudflare Access, the web view signs in', (
    tester,
  ) async {
    servers.own = 'access';
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      cookieChannel,
      (call) async => null,
    );
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      PostSinkApp(
        prefs: prefs,
        links: links.stream,
        push: phone,
        cloud: cloud,
        send: servers.send,
        splash: Duration.zero,
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(web.loaded.single, 'https://mail.example.com/mail');
  });

  testWidgets('opens on the mail when it was signed in', (tester) async {
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'signed_in': true,
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      PostSinkApp(
        prefs: prefs,
        links: links.stream,
        push: phone,
        cloud: cloud,
        send: servers.send,
      ),
    );
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/mail');
    expect(find.byType(TextButton), findsNothing);
    expect(servers.asked, isEmpty);
  });

  const signedIn = <String, Object>{'onboarded': true, 'signed_in': true};
  const registered =
      'PUT https://mailless.harshalkudale.com/api/admin/push '
      '{token: this-phone, new_messages: true, relay_failures: true, '
      'previews: true, muted: []}';

  testWidgets('notifications are asked for once, then registered', (
    tester,
  ) async {
    phone.built = true;
    final prefs = await open(tester, {'onboarded': true});
    await press(tester, 'Sign in');
    expect(find.text('Hear the post arrive.'), findsOneWidget);
    await press(tester, 'Turn on notifications');
    expect(phone.asks, 1);
    expect(servers.asked.last, registered);
    expect(servers.cookies.last, 'cmfr_session=s');
    expect(prefs.getString('push_token'), 'this-phone');

    // Signing out stops them, without needing the session.
    web.moveTo('https://mailless.harshalkudale.com/login');
    await tester.pumpAndSettle();
    expect(
      servers.asked,
      contains(
        'POST https://mailless.harshalkudale.com/api/push/forget '
        '{token: this-phone}',
      ),
    );
    expect(phone.dropped, 1);
    expect(prefs.getString('push_token'), null);
  });

  testWidgets('"Not now" registers nothing and is not asked again', (
    tester,
  ) async {
    phone.built = true;
    await open(tester, {'onboarded': true});
    await press(tester, 'Sign in');
    await press(tester, 'Not now');
    expect(phone.asks, 0);
    web.moveTo('https://mailless.harshalkudale.com/login');
    await tester.pumpAndSettle();
    await press(tester, 'Sign in');
    expect(find.text('Hear the post arrive.'), findsNothing);
    expect(servers.asked.where((a) => a.contains('/push')), isEmpty);
  });

  testWidgets('no question where the service sends nothing', (tester) async {
    phone.built = true;
    servers.push = false;
    await open(tester, signedIn);
    expect(find.text('Hear the post arrive.'), findsNothing);
    expect(servers.asked.where((a) => a.contains('/push')), isEmpty);
  });

  testWidgets('App settings, from the dashboard: choices are sent on', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    final prefs = await open(tester, signedIn);
    web.post('PostSinkAppSettings', 'open');
    await wait(tester);
    expect(find.text('App settings'), findsOneWidget);
    expect(find.text('9.9.9'), findsOneWidget);
    await press(tester, 'Billing worker');
    await press(tester, 'Show sender and subject');
    expect(prefs.getStringList('notify_muted'), ['i2']);
    expect(
      servers.asked.last,
      registered
          .replaceFirst('previews: true', 'previews: false')
          .replaceFirst('muted: []', 'muted: [i2]'),
    );
  });

  testWidgets('App settings, from a server from before the rename', (
    tester,
  ) async {
    phone.built = true;
    await open(tester, signedIn);
    web.post('MailLessAppSettings', 'open');
    await wait(tester);
    expect(find.text('App settings'), findsOneWidget);
  });

  testWidgets('App settings on your own server, and changing server', (
    tester,
  ) async {
    phone.built = true;
    servers.ownPush = false;
    final prefs = await open(tester, {
      ...signedIn,
      'server': 'https://mail.example.com',
    });
    web.post('PostSinkAppSettings', 'open');
    await wait(tester);
    // It says what that server is missing, rather than leaving it a mystery.
    expect(find.text('Not set up on your server'), findsOneWidget);
    expect(
      find.text('mail.example.com · Change signs you out'),
      findsOneWidget,
    );
    await press(tester, 'Change');
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(prefs.getString('server'), null);
    expect(prefs.getBool('signed_in'), false);
    expect(servers.asked.where((a) => a.contains('/push')), isEmpty);
  });

  const own = 'https://mail.example.com';
  const ownRegistered =
      'PUT $own/api/admin/push '
      '{token: this-phone, new_messages: true, relay_failures: true, '
      'previews: true, muted: []}';

  testWidgets('your own server sends notifications too, when it can', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    final prefs = await open(tester, {...signedIn, 'server': own});
    expect(servers.asked, contains(ownRegistered));
    expect(prefs.getString('push_origin'), own);

    // A tapped notification opens the message on that server.
    phone.taps.add((inbox: 'i1', message: 'm-1'));
    await wait(tester);
    expect(web.loaded.last, '$own/mail/inbox/i1?m=m-1');

    // Settings lists its inboxes, and says what the app does.
    web.post('PostSinkAppSettings', 'open');
    await wait(tester);
    expect(find.text('New messages'), findsOneWidget);
    expect(find.text('Billing worker'), findsOneWidget);
  });

  testWidgets('your own server without the secret is not told of the phone', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    servers.ownPush = false;
    await open(tester, {...signedIn, 'server': own});
    expect(servers.asked.where((a) => a.contains('/push')), isEmpty);
  });

  testWidgets('changing server takes the phone back from the old one', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    final prefs = await open(tester, {...signedIn, 'server': own});
    expect(prefs.getString('push_origin'), own);
    web.post('PostSinkAppSettings', 'open');
    await wait(tester);
    await press(tester, 'Change');
    // The old server, not the new one, hears that the phone has gone.
    expect(
      servers.asked,
      contains('POST $own/api/push/forget {token: this-phone}'),
    );
    expect(prefs.getString('push_token'), null);
    expect(prefs.getString('push_origin'), null);
    expect(phone.dropped, 1);
  });

  const mine = FirebaseConfig(
    apiKey: 'AIzaMine',
    appId: '1:42:android:abc',
    messagingSenderId: '42',
    projectId: 'mine',
  );

  testWidgets('a server that names its Firebase project restarts the app', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    servers.ownFirebase = mine;
    final prefs = await open(tester, {...signedIn, 'server': own});
    // It is kept for the next start, which is now, and nothing is registered
    // with the project the app is leaving.
    expect(phone.project, mine);
    expect(phone.restarts, 1);
    expect(servers.asked.where((a) => a.contains('/push')), isEmpty);
    expect(prefs.getString('push_token'), null);
  });

  testWidgets('a project that is already in use restarts nothing', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true
      ..project = mine;
    servers.ownFirebase = mine;
    await open(tester, {...signedIn, 'server': own});
    expect(phone.restarts, 0);
    expect(servers.asked, contains(ownRegistered));
  });

  testWidgets('a server that names none goes back to the built-in project', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true
      ..project = mine;
    await open(tester, {...signedIn, 'server': own});
    expect(phone.project, null);
    expect(phone.restarts, 1);
  });

  testWidgets('moving from PostSink Cloud to your own takes its project', (
    tester,
  ) async {
    phone
      ..built = true
      ..permitted = true;
    servers.ownFirebase = mine;
    // The cloud has the phone's token, and now it is your own server in use.
    final prefs = await open(tester, {
      'onboarded': true,
      'server': own,
      'push_token': 'this-phone',
      'push_origin': cloud.origin,
    });
    expect(prefs.getString('server'), own);
    // The token the cloud was given is taken back before the app starts over.
    expect(
      servers.asked,
      contains('POST ${cloud.origin}/api/push/forget {token: this-phone}'),
    );
    expect(phone.dropped, 1);
    expect(phone.project, mine);
    expect(phone.restarts, 1);
  });

  testWidgets('a server that is out of reach changes nothing', (tester) async {
    phone
      ..built = true
      ..permitted = true
      ..project = mine;
    servers.down = true;
    await open(tester, {...signedIn, 'server': own});
    expect(phone.project, mine);
    expect(phone.restarts, 0);
  });

  testWidgets('a build without PostSink Cloud goes to your own server', (
    tester,
  ) async {
    await open(tester, const {}, null, false);
    await press(tester, 'Skip');
    expect(find.text('Connect your PostSink.'), findsOneWidget);
    expect(find.text('PostSink Cloud'), findsNothing);
    expect(find.text('I already have an account'), findsNothing);
    await press(tester, 'Use self deployed');
    expect(find.text('Self deployed'), findsOneWidget);
    expect(find.text('Use PostSink Cloud'), findsNothing);
    expect(servers.asked, isEmpty);
  });

  testWidgets('a build without PostSink Cloud signs in to your own', (
    tester,
  ) async {
    final prefs = await open(
      tester,
      {'onboarded': true, 'server': own},
      null,
      false,
    );
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Use PostSink Cloud'), findsNothing);
    expect(prefs.getString('server'), own);
  });

  testWidgets('a build without PostSink Cloud does not sign in to one', (
    tester,
  ) async {
    servers.own = 'accounts';
    await open(tester, {'onboarded': true, 'server': own}, null, false);
    expect(find.text('Continue with Google'), findsNothing);
    expect(
      find.textContaining('That is a PostSink Cloud address'),
      findsOneWidget,
    );
  });

  testWidgets('an old install without a saved address starts over there', (
    tester,
  ) async {
    // It was signed in to PostSink Cloud, which this build doesn't have.
    await open(tester, signedIn, null, false);
    expect(find.text('Every form lands in one inbox.'), findsOneWidget);
    await press(tester, 'Skip');
    expect(find.text('Connect your PostSink.'), findsOneWidget);
    expect(web.loaded, isEmpty);
  });

  testWidgets('a tapped notification opens its message', (tester) async {
    phone
      ..built = true
      ..permitted = true;
    await open(tester, signedIn);
    phone.taps.add((inbox: 'i1', message: 'm-1'));
    await wait(tester);
    expect(
      web.loaded.last,
      'https://mailless.harshalkudale.com/mail/inbox/i1?m=m-1',
    );
    // Nothing that isn't an id gets into the address.
    phone.taps.add((inbox: '../settings', message: 'm-1'));
    await wait(tester);
    expect(web.loaded.last, endsWith('?m=m-1'));
    expect(web.loaded, hasLength(2));
  });

  testWidgets('a server address is checked before it is used', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    var answers = false;
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => ServerScreen(
                  check: (_) async {
                    if (!answers) {
                      throw ApiError(
                        'That address didn\'t answer like a PostSink instance.',
                      );
                    }
                  },
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'http://mail.example.com');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use https://'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'mail.example.com');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('didn\'t answer like'), findsOneWidget);
    expect(find.text('Couldn\'t reach it.'), findsOneWidget);

    answers = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(chosen, 'https://mail.example.com');
  });
}
