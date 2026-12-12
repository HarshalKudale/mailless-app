import 'package:flutter_test/flutter_test.dart';
import 'package:mailless/addresses.dart';
import 'package:mailless/browsing.dart';

void main() {
  test('addresses are tidied into an origin', () {
    expect(
      normalizeServerUrl(' mail.example.com '),
      'https://mail.example.com',
    );
    expect(
      normalizeServerUrl('https://x.workers.dev/mail?a=1'),
      'https://x.workers.dev',
    );
    expect(
      normalizeServerUrl('http://192.168.1.5:8787'),
      'http://192.168.1.5:8787',
    );
    for (final bad in [
      '',
      'http://mail.example.com',
      'ftp://x.example.com',
      'https://a@b.example.com',
      'not a url',
    ]) {
      expect(() => normalizeServerUrl(bad), throwsFormatException, reason: bad);
    }
  });

  test('a saved address is checked again before it is used', () {
    expect(savedServer(null), isNull);
    expect(savedServer('https://mail.example.com'), 'https://mail.example.com');
    expect(savedServer('http://10.0.0.4:8787'), 'http://10.0.0.4:8787');
    expect(savedServer('http://mail.example.com'), isNull);
    expect(savedServer('nonsense address'), isNull);
  });

  test('the cloud address must be https unless it is local', () {
    expect(
      cloudOrigin('https://usemailless.com')!.toString(),
      'https://usemailless.com',
    );
    expect(
      cloudOrigin('http://localhost:8787')!.toString(),
      'http://localhost:8787',
    );
    expect(() => cloudOrigin('http://usemailless.com'), throwsFormatException);
    // A build without one has none.
    expect(cloudOrigin(''), isNull);
  });

  Where go(Browsing b, String url) => b.decide(Uri.parse(url));

  test('stays on its own MailLess; everything else goes to the phone', () {
    final b = Browsing(Uri.parse('https://mail.example.com'));
    expect(go(b, 'https://mail.example.com/settings'), Where.inside);
    expect(go(b, 'https://mail.example.com.evil.test/'), Where.outside);
    expect(go(b, 'http://mail.example.com/'), Where.outside);
    expect(go(b, 'mailto:someone@example.com'), Where.outside);
    expect(go(b, 'https://resend.com/domains'), Where.outside);
    expect(go(b, 'https://dash.cloudflare.com/profile'), Where.outside);
    expect(go(b, 'https://checkout.dodopayments.com/buy/x'), Where.outside);
  });

  test('a sign-in that leaves and comes back is followed', () {
    final b = Browsing(Uri.parse('https://mail.example.com'));
    expect(go(b, 'https://dash.cloudflare.com/oauth2/auth?x=1'), Where.inside);
    expect(go(b, 'https://dash.cloudflare.com/login'), Where.inside);
    expect(go(b, 'https://mail.example.com/api/cf/callback'), Where.inside);
    // Over: other sites are the phone's again.
    expect(go(b, 'https://dash.cloudflare.com/login'), Where.outside);

    expect(go(b, 'https://team.cloudflareaccess.com/login'), Where.inside);
    b.arrived(Uri.parse('https://mail.example.com/mail')); // came back by Back
    expect(go(b, 'https://github.com/'), Where.outside);
  });

  test('which pages are signed out, and where Back leaves', () {
    for (final path in ['/login', '/signup', '/reset', '/set-password']) {
      expect(signedOutPage(path), true, reason: path);
    }
    for (final path in ['/', '/mail', '/inboxes/new']) {
      expect(signedOutPage(path), false, reason: path);
    }
    bool first(String path) =>
        isFirstScreen(Uri.parse('https://m.example.com$path'));
    expect(first('/mail'), true);
    expect(first('/mail?m=abc'), false); // an open message closes first
    expect(first('/settings'), false);
  });

  test('only MailLess Cloud\'s set-password link carries a token', () {
    final cloud = Uri.parse('https://mailless.example.com');
    String? token(String link) => passwordToken(Uri.parse(link), cloud);
    expect(token('https://mailless.example.com/set-password#token=abc'), 'abc');
    for (final other in [
      'https://mailless.example.com/set-password',
      'https://mailless.example.com/set-password#token=',
      'https://mailless.example.com/login#token=abc',
      'https://evil.example.com/set-password#token=abc',
      'http://mailless.example.com/set-password#token=abc',
    ]) {
      expect(token(other), null, reason: other);
    }
  });
}
