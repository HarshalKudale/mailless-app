// Drives the whole app against a real Worker with an EMPTY database. It sets the
// password and creates data, so only ever point it at a throwaway instance:
//
//   npx wrangler dev --port 8787 --persist-to /tmp/throwaway   # in a MailLess checkout
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart --dart-define=SERVER=http://10.0.2.2:8787
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:mailless/logic/export.dart';
import 'package:mailless/main.dart';
import 'package:mailless/state.dart';
import 'package:mailless/widgets/common.dart';
import 'package:material_ui/material_ui.dart' hide Page;

const server = String.fromEnvironment('SERVER');
const password = 'integration-test-passphrase';
const newPassword = 'integration-test-passphrase-2';

class MemoryVault implements Vault {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('connect, set up, read mail, manage an inbox and settings', (
    tester,
  ) async {
    expect(server, isNotEmpty, reason: 'pass --dart-define=SERVER=…');
    final vault = MemoryVault();
    final app = AppState(vault: vault)..start();
    await tester.pumpWidget(MailLessApp(state: app));
    await binding.convertFlutterSurfaceToImage();

    Future<void> settle([int ms = 600]) async {
      for (var i = 0; i < ms ~/ 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(f, findsWidgets);
    }

    Future<void> tap(Finder f) async {
      await waitFor(f);
      await tester.ensureVisible(f.first);
      await settle(200);
      await tester.tap(f.first);
      await settle();
    }

    Future<void> type(String label, String value) async {
      final field = find.widgetWithText(TextField, label);
      await waitFor(field);
      await tester.ensureVisible(field.first);
      await tester.enterText(field.first, value);
      await settle(200);
    }

    Future<void> shot(String name) async {
      FocusManager.instance.primaryFocus?.unfocus();
      messengerKey.currentState?.removeCurrentSnackBar();
      await settle(900);
      await binding.takeScreenshot(name);
    }

    Future<void> back() async {
      await tester.pageBack();
      await settle();
    }

    Future<void> drawer(String item) async {
      await tap(find.byTooltip('Open navigation menu'));
      await tap(
        find.descendant(of: find.byType(Drawer), matching: find.text(item)),
      );
    }

    // ---- connect and first-launch setup
    await tap(find.text('Use my own server'));
    await type('Domain or URL', server);
    await shot('01-connect');
    await tap(find.text('Connect'));
    await waitFor(find.text('Set up your dashboard'));
    await type('New password', password);
    await type('Confirm password', password);
    await tap(find.text('Set password and continue'));
    await waitFor(find.text('Create your first inbox'));
    expect(vault.values['session_cookie'], startsWith('cmfr_session='));

    // ---- a webhook inbox, with its one-time key
    await tap(find.widgetWithText(FilledButton, 'New inbox'));
    await tap(find.text('Webhook'));
    await tap(find.text('Create inbox'));
    await waitFor(find.text('Webhook is ready'));
    final key = tester
        .widgetList<CopyBox>(find.byType(CopyBox))
        .firstWhere((b) => b.label == 'Secret key')
        .value;
    await shot('02-inbox-created');
    await tap(find.text('Open inbox'));
    final hook = app.inboxes!.single;

    // ---- a form inbox, created through the API for brevity
    final made = await app.api.post('/inboxes', {
      'name': 'Contact form',
      'mode': 'browser',
      'kind': 'form',
      'allowed_origins': ['https://example.com'],
      'honeypot_field': 'website',
    });
    final formSlug = (made['inbox'] as Map)['slug'];

    Future<void> send(
      String slug,
      Map<String, Object> body,
      Map<String, String> headers,
    ) async {
      final r = await http.post(
        Uri.parse('$server/v1/send/$slug'),
        headers: {'content-type': 'application/json', ...headers},
        body: jsonEncode(body),
      );
      expect(r.statusCode, lessThan(300), reason: r.body);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    final auth = {'authorization': 'Bearer $key'};
    await send(hook.slug, {
      'title': 'Nightly report',
      'message': 'All 42 checks passed.',
      'status': 'ok',
      'results': {'passed': 42, 'failed': 0},
    }, auth);
    await send(hook.slug, {
      'title': 'Long log',
      'message': 'line of log output\n' * 600,
      'status': 'error',
    }, auth);
    await send(
      hook.slug,
      {
        'action': 'opened',
        'issue': {
          'number': 12,
          'title': 'Crash on start',
          'body': 'It fails every time.',
          'state': 'open',
          'html_url': 'https://github.com/octo/app/issues/12',
        },
        'repository': {'full_name': 'octo/app'},
        'sender': {'login': 'octocat'},
      },
      {...auth, 'x-github-event': 'issues'},
    );
    const origin = {'origin': 'https://example.com'};
    await send(formSlug as String, {
      'name': 'Priya Sharma',
      'email': 'priya@example.com',
      'message': 'Hello! I would like a quote for a small website. When are you free to talk?',
    }, origin);
    await send(formSlug, {
      'name': 'Bot',
      'email': 'bot@example.com',
      'message': 'buy now',
      'website': 'http://spam.example',
    }, origin);

    // ---- the list
    await drawer('All inboxes');
    await app.refreshInboxes();
    await waitFor(find.text('Priya Sharma'));
    await waitFor(find.textContaining('4 unread'));
    expect(find.textContaining('4 unread'), findsOneWidget);
    await shot('03-all-inboxes');
    await tap(find.byTooltip('Open navigation menu'));
    await shot('04-drawer');
    await tester.tapAt(const Offset(380, 400));
    await settle();

    // ---- reading marks as read; star; GitHub and data layouts
    await tap(find.text('Priya Sharma'));
    await waitFor(find.textContaining('to Contact form'));
    await settle(1000);
    expect(app.inboxes!.fold(0, (n, i) => n + i.stats.unread), 3);
    await shot('05-form-message');
    await tap(find.byTooltip('Star'));
    await back();
    await tap(find.textContaining('Issue opened'));
    await waitFor(find.text('Open on GitHub'));
    await shot('06-github-message');
    await back();
    await tap(find.text('Nightly report'));
    await waitFor(find.text('Data'));
    await tap(find.text('results'));
    await shot('07-data-message');
    await back();
    await tap(find.text('Long log'));
    await waitFor(
      find.text('Data').evaluate().isEmpty
          ? find.text('Fields')
          : find.text('Data'),
    );
    await back();

    await drawer('Starred');
    await waitFor(find.text('Priya Sharma'));

    // ---- spam: release it, then delete it
    await drawer('Spam');
    await tap(find.text('Bot'));
    await waitFor(find.textContaining('kept in Spam'));
    await shot('08-spam');
    await tap(find.byTooltip('Not spam'));
    await waitFor(find.text('No spam'));

    // ---- search and bulk actions
    await drawer('All inboxes');
    await tap(find.byTooltip('Search'));
    await tester.enterText(find.byType(TextField), 'quote');
    await settle(1200);
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(find.text('Nightly report'), findsNothing);
    await tap(find.byTooltip('Close search'));
    await waitFor(find.text('Bot'));
    await tester.longPress(find.text('Bot'));
    await settle();
    await shot('09-selection');
    await tap(find.byTooltip('Delete selected'));
    await tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(1000);
    expect(find.text('Bot'), findsNothing);

    // ---- inbox settings: all three tabs
    await drawer('Webhook');
    await tap(find.byTooltip('Inbox settings'));
    await waitFor(find.text('Send messages to this inbox'));
    await shot('10-connect-tab');
    await tap(find.text('New read key'));
    await waitFor(find.textContaining('copy it now'));
    await tap(find.text('GitHub or similar'));
    await tap(find.text('Turn on signed webhooks'));
    await waitFor(find.textContaining('Signing secret: copy it now'));

    await tap(find.widgetWithText(Tab, 'Forward'));
    await waitFor(find.text('Chat and push'));
    await shot('11-forward-tab');
    await tap(find.text('Add destination'));
    await tap(find.widgetWithText(ChoiceChip, 'ntfy'));
    await tap(find.text('Generate a topic'));
    await tap(find.text('Add condition'));
    await type('Field', 'status');
    await type('Value', 'error');
    await tap(find.widgetWithText(FilledButton, 'Add destination'));
    await waitFor(find.text('Conditions (1)'));

    await tap(find.widgetWithText(Tab, 'Settings'));
    await type('Name', 'CI reports');
    await waitFor(find.text('You have unsaved changes.'));
    await shot('12-settings-tab');
    await tap(find.text('Save changes'));
    await waitFor(find.text('All changes saved.'));
    expect(app.inboxes!.any((i) => i.name == 'CI reports'), isTrue);
    await back();

    // ---- insights
    await drawer('Insights');
    await waitFor(find.text('Submissions over time'));
    await shot('13-insights');
    await tap(find.text('24 h'));
    await waitFor(find.text('Submissions over time'));
    await back();

    // ---- export pages and unpacks long messages
    final rows = await fetchExportRows(app.api, includeSpam: true);
    expect(buildCsv(rows).split('line of log output').length, greaterThan(500));

    // ---- account settings
    await drawer('Account settings');
    await type('Keep messages for (days)', '45');
    await tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(1000);
    expect(app.instance!.defaultRetentionDays, 45);
    await shot('14-account');
    await tap(find.widgetWithText(Tab, 'Cloudflare'));
    await waitFor(find.text('Create token on Cloudflare'));
    await tap(find.widgetWithText(Tab, 'Resend'));
    await waitFor(find.text('Create API key on Resend'));
    await tap(find.widgetWithText(Tab, 'Access'));
    await type('Current password', password);
    await type('New password', newPassword);
    await type('Confirm new password', newPassword);
    await tap(find.widgetWithText(FilledButton, 'Change password'));
    await settle(1500);
    await app.refreshInboxes(); // still signed in with the new cookie
    await back();

    // ---- sign out, sign back in, and an expired session returns to sign-in
    await drawer('Sign out');
    await waitFor(find.text('Sign in'));
    expect(vault.values['session_cookie'], isNull);
    await type('Password', 'wrong-password-entirely');
    await tap(find.widgetWithText(FilledButton, 'Sign in'));
    await waitFor(find.text('Incorrect password'));
    await type('Password', newPassword);
    await tap(find.widgetWithText(FilledButton, 'Sign in'));
    await waitFor(find.text('All inboxes'));

    await drawer('Insights');
    app.api.cookie = 'cmfr_session=1.expired';
    await tap(find.text('30 days'));
    await waitFor(find.text('Your session ended. Sign in again.'));
    expect(find.text('Insights'), findsNothing);
  });
}
