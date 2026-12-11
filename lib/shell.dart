import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'browsing.dart';
import 'server.dart';

/// What the page has to tell the app: that it made a file, which a web view can't
/// save itself, or that it changed between light and dark.
const _tellTheApp = '''
(() => {
  if (window.mailLessTells) return;
  window.mailLessTells = true;
  new MutationObserver(() => MailLessApp.postMessage('{"theme":true}'))
    .observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  const make = URL.createObjectURL.bind(URL), made = new Map();
  URL.createObjectURL = (blob) => { const url = make(blob); made.set(url, blob); return url; };
  document.addEventListener('click', (e) => {
    const a = e.target.closest && e.target.closest('a[download]');
    const blob = a && made.get(a.href);
    if (!blob) return;
    e.preventDefault();
    const name = a.download, reader = new FileReader();
    reader.onload = () => MailLessApp.postMessage(JSON.stringify({ name, data: reader.result.slice(reader.result.indexOf(',') + 1) }));
    reader.readAsDataURL(blob);
  }, true);
})()
''';

/// Back closes what is open on the page before it leaves the page.
const _closeWhatIsOpen = '''
(() => {
  if (!document.querySelector('[role=dialog],[role=alertdialog],[role=menu],[role=listbox]')) return false;
  (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }));
  return true;
})()
''';

/// The page's own background, as `r,g,b`, for the strips above and below it.
const _paperColour = '''
(() => {
  const page = document.querySelector('.public') || document.body;
  if (!page) return '';
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 1;
  const draw = canvas.getContext('2d');
  draw.fillStyle = getComputedStyle(page).backgroundColor;
  draw.fillRect(0, 0, 1, 1);
  const [r, g, b, a] = draw.getImageData(0, 0, 1, 1).data;
  return a ? [r, g, b].join(',') : '';
})()
''';

/// Whether MailLess Cloud's front page is showing. The address `/` alone doesn't
/// say: signed in, it is also where the page waits before moving on.
const _onFrontPage =
    "location.pathname === '/' && !!document.querySelector('.public')";

/// The website of one MailLess, filling the screen. Signed out, a line under it
/// offers the other kind of server.
class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.home,
    required this.cloud,
    required this.signedIn,
    required this.onSignedIn,
    required this.onServer,
  });

  final Uri home;
  final bool cloud;

  /// As it was when the app was last open.
  final bool signedIn;
  final ValueChanged<bool> onSignedIn;

  /// Null for MailLess Cloud, otherwise the origin of your own.
  final ValueChanged<String?> onServer;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _browsing = Browsing(widget.home);
  late WebViewController _web;

  /// The page of its own the app was last on, to go back to from anywhere else.
  Uri? _left;
  late bool _signedOut = !widget.signedIn;
  bool _loading = true;
  bool _failed = false;
  Color? _paper;
  Timer? _atRoot;
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    _web = _open(widget.home.resolve(widget.signedIn ? '/mail' : '/login'));
  }

  WebViewController _open(Uri page) {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // The website also looks for this name, to tell it is inside the app.
      ..addJavaScriptChannel('MailLessApp', onMessageReceived: _fromPage)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _decide,
          onPageStarted: (_) => setState(() => _failed = false),
          onPageFinished: _loaded,
          onUrlChange: (change) => _moved(change.url),
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) {
              // The web view's own error page has no colour to match.
              setState(() {
                _failed = true;
                _paper = null;
              });
            }
          },
        ),
      )
      ..loadRequest(page);
  }

  @override
  void dispose() {
    _atRoot?.cancel();
    _settled?.cancel();
    super.dispose();
  }

  NavigationDecision _decide(NavigationRequest request) {
    // Frames inside a page, such as the Turnstile check, are the page's business.
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final url = Uri.tryParse(request.url);
    if (url == null) return NavigationDecision.prevent;
    switch (_browsing.decide(url)) {
      case Where.inside:
        return NavigationDecision.navigate;
      case Where.google:
        _say(
          'Google sign-in doesn\'t work inside apps. Use your email and '
          'password; “Forgot it?” sets one.',
        );
      case Where.outside:
        unawaited(_openOutside(url));
    }
    return NavigationDecision.prevent;
  }

  Future<void> _openOutside(Uri url) async {
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Nothing on the phone takes this kind of link.
    }
    if (!opened) _say('Nothing on this phone can open that link.');
  }

  void _moved(String? address) {
    final url = Uri.tryParse(address ?? '');
    if (url == null || !mounted) return;
    _browsing.arrived(url);
    if (!_browsing.isHome(url)) return;
    _left = url;
    _atRoot?.cancel();
    final signedOut = signedOutPage(url.path);
    if (signedOut == null) {
      // The app has no use for the front page.
      if (widget.cloud) {
        _atRoot = Timer.periodic(const Duration(seconds: 1), (timer) async {
          final front = await _web.runJavaScriptReturningResult(_onFrontPage);
          if (!mounted || !timer.isActive || '$front' != 'true') return;
          timer.cancel();
          await _web.loadRequest(widget.home.resolve('/login'));
        });
      }
    } else if (signedOut != _signedOut) {
      setState(() => _signedOut = signedOut);
      widget.onSignedIn(!signedOut);
    }
    // Once more after the page has drawn itself: it may still be waiting to know
    // who is signed in.
    unawaited(_matchColour());
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 900), _matchColour);
  }

  Future<void> _loaded(String address) async {
    if (!mounted) return;
    setState(() => _loading = false);
    _moved(address);
    final url = Uri.tryParse(address);
    if (url != null && _browsing.isHome(url)) {
      await _web.runJavaScript(_tellTheApp);
    }
  }

  Future<void> _matchColour() async {
    try {
      final result = await _web.runJavaScriptReturningResult(_paperColour);
      final parts = '$result'
          .replaceAll('"', '')
          .split(',')
          .map(int.parse)
          .toList();
      final colour = Color.fromARGB(255, parts[0], parts[1], parts[2]);
      if (mounted && !_failed && colour != _paper) {
        setState(() => _paper = colour);
      }
    } catch (_) {
      // The theme's own colour will do.
    }
  }

  Future<void> _fromPage(JavaScriptMessage message) async {
    final url = Uri.tryParse(await _web.currentUrl() ?? '');
    if (url == null || !_browsing.isHome(url)) return;
    Directory? folder;
    try {
      final told = jsonDecode(message.message) as Map<String, dynamic>;
      if (told['theme'] == true) return await _matchColour();
      // An export: the phone's share sheet is where it is saved or sent from.
      final name = (told['name'] as String).replaceAll(
        RegExp(r'[^A-Za-z0-9._-]'),
        '-',
      );
      folder = await Directory.systemTemp.createTemp('export');
      final file = await File('${folder.path}/$name')
          .writeAsBytes(base64Decode(told['data'] as String));
      final type = name.endsWith('.json') ? 'application/json' : 'text/csv';
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: type)]),
      );
    } catch (_) {
      _say('Couldn\'t save the file.');
    } finally {
      // The share sheet works from its own copy; messages don't stay behind here.
      await folder?.delete(recursive: true);
    }
  }

  Future<void> _back() async {
    if (_failed) return SystemNavigator.pop();
    final url = Uri.tryParse(await _web.currentUrl() ?? '');
    final home = url != null && _browsing.isHome(url);
    if (url != null && !home) return _comeBack();
    if (home) {
      try {
        final closed = await _web.runJavaScriptReturningResult(
          _closeWhatIsOpen,
        );
        if ('$closed' == 'true') return;
      } catch (_) {
        // A page still loading has nothing open.
      }
      if (isFirstScreen(url)) return SystemNavigator.pop();
    }
    if (await _web.canGoBack()) return _web.goBack();
    if (home && !_signedOut) {
      return _web.loadRequest(widget.home.resolve('/mail'));
    }
    await SystemNavigator.pop();
  }

  /// Out of a sign-in elsewhere. Its pages send you forward again when you step
  /// back through them, so this starts over where the app was, without them.
  Future<void> _comeBack() async {
    final page = _left;
    if (page == null) return SystemNavigator.pop();
    _left = null;
    _browsing.arrived(page);
    setState(() {
      _loading = true;
      _web = _open(page);
    });
  }

  Future<void> _switch() async {
    if (!widget.cloud) return widget.onServer(null);
    final server = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ServerScreen()),
    );
    // MailLess Cloud's own address is not a self-deployed one.
    if (server != null && server != widget.home.origin) {
      widget.onServer(server);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = _paper ?? theme.scaffoldBackgroundColor;
    final dark = ThemeData.estimateBrightnessForColor(paper) == Brightness.dark;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_back());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: paper,
            ),
        child: Scaffold(
          backgroundColor: paper,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      WebViewWidget(key: ObjectKey(_web), controller: _web),
                      if (_loading)
                        ColoredBox(
                          color: paper,
                          child: const Center(
                            child: CircularProgressIndicator(),
                          ),
                        ),
                      if (_failed) _unreachable(theme, paper),
                    ],
                  ),
                ),
                if ((_signedOut || _failed) && !typing)
                  TextButton(
                    onPressed: _switch,
                    child: Text(
                      widget.cloud ? 'Use self deployed' : 'Use MailLess Cloud',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _unreachable(ThemeData theme, Color paper) => ColoredBox(
    color: paper,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 40),
            const SizedBox(height: 14),
            Text('Can\'t reach MailLess', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '${widget.home.host} didn\'t answer. Check your connection.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                setState(() {
                  _failed = false;
                  _loading = true;
                });
                _web.loadRequest(
                  widget.home.resolve(_signedOut ? '/login' : '/mail'),
                );
              },
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    ),
  );
}
