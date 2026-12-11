import 'package:flutter_test/flutter_test.dart';
import 'package:mailless/main.dart';
import 'package:mailless/server.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fake_web_view.dart';

void main() {
  late FakeWebViews web;
  setUp(() => WebViewPlatform.instance = web = FakeWebViews());

  Future<SharedPreferences> open(
    WidgetTester tester, [
    Map<String, Object> stored = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(MailLessApp(prefs: prefs));
    return prefs;
  }

  testWidgets('first launch: onboarding, then signing in to MailLess Cloud', (
    tester,
  ) async {
    await open(tester);
    expect(web.loaded, isEmpty);
    await tester.tap(find.text('Get started'));
    await tester.pump();
    expect(web.loaded.single, 'https://mailless.harshalkudale.com/login');
    expect(find.text('Use self deployed'), findsOneWidget);
  });

  testWidgets('signed in is the whole screen, and is remembered', (
    tester,
  ) async {
    final prefs = await open(tester, {'onboarded': true});
    web.moveTo('https://mailless.harshalkudale.com/mail');
    await tester.pump();
    expect(find.byType(TextButton), findsNothing);
    expect(prefs.getBool('signed_in'), true);

    // Signing out brings the way to a server of your own back.
    web.moveTo('https://mailless.harshalkudale.com/login');
    await tester.pump();
    expect(find.text('Use self deployed'), findsOneWidget);
    expect(prefs.getBool('signed_in'), false);
  });

  testWidgets('opens on the mail when it was signed in', (tester) async {
    await open(tester, {
      'onboarded': true,
      'signed_in': true,
      'server': 'https://mail.example.com',
    });
    expect(web.loaded.single, 'https://mail.example.com/mail');
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('from your own server back to MailLess Cloud', (tester) async {
    final prefs = await open(tester, {
      'onboarded': true,
      'server': 'https://mail.example.com',
    });
    await tester.tap(find.text('Use MailLess Cloud'));
    await tester.pump();
    expect(prefs.getString('server'), null);
    expect(web.loaded.last, 'https://mailless.harshalkudale.com/login');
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
                builder: (_) => ServerScreen(check: (_) async => answers),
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
