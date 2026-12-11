import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mailless/api.dart';
import 'package:mailless/device.dart';
import 'package:mailless/main.dart';
import 'package:mailless/server.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fake_web_view.dart';

const _session =
    'cmfr_session=s; Max-Age=604800; Path=/; HttpOnly; Secure; SameSite=Strict';

/// MailLess Cloud at one address, an instance of your own at any other.
class _Servers {
  /// Each request, as "METHOD url body".
  final asked = <String>[];
  var own = 'password';
  var google = true;
  Reply? refuse;

  Future<Reply> send(String method, Uri url, Object? body) async {
    asked.add('$method $url ${body ?? ''}'.trim());
    if (url.path == '/api/admin/session') {
      final cloud = url.host == 'mailless.harshalkudale.com';
      return Reply(
        200,
        body: {
          'mode': cloud ? 'accounts' : own,
          'version': '1.0.0',
          if (cloud)
            'extension': {
              'email': true,
              'google_client_id': google ? 'web-client' : null,
            },
        },
      );
    }
    return refuse ?? const Reply(200, body: {'ok': true}, cookies: [_session]);
  }
}

void main() {
  late FakeWebViews web;
  late _Servers servers;
  late StreamController<Uri> links;

  /// What was given to Android's cookie store.
  late List<Object?> kept;

  setUp(() {
    WebViewPlatform.instance = web = FakeWebViews();
    servers = _Servers();
    links = StreamController<Uri>.broadcast();
    kept = [];
  });

  Future<SharedPreferences> open(
    WidgetTester tester, [
    Map<String, Object> stored = const {},
    AskGoogle? google,
  ]) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      cookieChannel,
      (MethodCall call) async {
        kept.add(call.arguments);
        return null;
      },
    );
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MailLessApp(
        prefs: prefs,
        links: links.stream,
        send: servers.send,
        google: google ?? (clientId) async => 'token-for-$clientId',
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  /// Taps, and lets the request and the new screen happen. The web view's own
  /// spinner never settles, so this doesn't wait for that.
  Future<void> press(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder field(int n) => find.byType(TextField).at(n);

  testWidgets('first launch: onboarding, then a native sign-in, no web view', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Get started');
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Use self deployed'), findsOneWidget);
    expect(web.loaded, isEmpty);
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
    await press(tester, 'Use MailLess Cloud');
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
      MailLessApp(prefs: prefs, links: links.stream, send: servers.send),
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
      MailLessApp(prefs: prefs, links: links.stream, send: servers.send),
    );
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/mail');
    expect(find.byType(TextButton), findsNothing);
    expect(servers.asked, isEmpty);
  });

  testWidgets('a server address is checked before it is used', (tester) async {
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
                        'That address didn\'t answer like a MailLess instance.',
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

    answers = true;
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(chosen, 'https://mail.example.com');
  });
}
