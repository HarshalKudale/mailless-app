/// Where the web view goes, and what the address says about the page on it.
library;

/// What to do with a page the web view is asked to open.
enum Where {
  inside,

  /// Handed to the phone: the browser, or the mail app.
  outside,
}

/// Keeps the web view on one MailLess. The exception is a sign-in that leaves and
/// comes back (connecting a Cloudflare account, or Cloudflare Access): in the
/// phone's browser it would come back to a browser that isn't signed in.
class Browsing {
  Browsing(this.home);
  final Uri home;
  bool _away = false;

  bool isHome(Uri url) =>
      url.scheme == home.scheme &&
      url.host == home.host &&
      url.port == home.port;

  Where decide(Uri url) {
    if (isHome(url)) {
      _away = false;
      return Where.inside;
    }
    if (url.scheme != 'https') return Where.outside;
    if ((url.host == 'dash.cloudflare.com' &&
            url.path.startsWith('/oauth2/')) ||
        url.host.endsWith('.cloudflareaccess.com')) {
      _away = true;
    }
    return _away ? Where.inside : Where.outside;
  }

  /// A page is showing. Going back from such a sign-in ends it without a request.
  void arrived(Uri url) {
    if (isHome(url)) _away = false;
  }
}

/// Whether the website is asking someone to sign in, which is the app's job.
bool signedOutPage(String path) =>
    const {'/login', '/signup', '/reset', '/set-password'}.contains(path);

/// Where Back leaves the app rather than going to an earlier page.
bool isFirstScreen(Uri url) => url.path == '/mail' && !url.hasQuery;

/// The token of an emailed set-password link to MailLess Cloud, or null for any
/// other link.
String? passwordToken(Uri link, Uri cloud) {
  if (link.scheme != cloud.scheme ||
      link.host != cloud.host ||
      link.path != '/set-password') {
    return null;
  }
  final token = Uri.splitQueryString(link.fragment)['token'];
  return token == null || token.isEmpty ? null : token;
}
