import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'browsing.dart';
import 'splash.dart';
import 'theme.dart';
import 'ui.dart';

/// What the page has to tell the app: that it made a file, which a web view can't
/// save itself, or that it changed between light and dark.
const _tellTheApp = '''
(() => {
  if (window.postSinkTells) return;
  window.postSinkTells = true;
  new MutationObserver(() => PostSinkApp.postMessage('{"theme":true}'))
    .observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  const make = URL.createObjectURL.bind(URL), made = new Map();
  URL.createObjectURL = (blob) => { const url = make(blob); made.set(url, blob); return url; };
  document.addEventListener('click', (e) => {
    const a = e.target.closest && e.target.closest('a[download]');
    const blob = a && made.get(a.href);
    if (!blob) return;
    e.preventDefault();
    const name = a.download, reader = new FileReader();
    reader.onload = () => PostSinkApp.postMessage(JSON.stringify({ name, data: reader.result.slice(reader.result.indexOf(',') + 1) }));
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

/// The website of one PostSink, signed in, filling the screen. Signing in is not
/// its job: the moment the website asks for it, the app takes over.
class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.home,
    required this.cloud,
    this.hasCloud = true,
    required this.onSignedOut,
    required this.onLeave,
    required this.onAppSettings,
    required this.goTo,
  });

  final Uri home;
  final bool cloud;

  /// Whether this build has a PostSink Cloud to go to.
  final bool hasCloud;
  final VoidCallback onSignedOut;

  /// To the other kind of server, offered when this one can't be used.
  final VoidCallback onLeave;

  /// Asked for from the dashboard's menu.
  final VoidCallback onAppSettings;

  /// A page to move to, from a tapped notification. Taken once.
  final ValueNotifier<Uri?> goTo;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final _browsing = Browsing(widget.home);
  late WebViewController _web;

  /// The page of its own the app was last on, to go back to from anywhere else.
  Uri? _left;
  bool _gone = false;

  /// On Cloudflare Access's sign-in, which only the web view can show.
  bool _atAccess = false;
  bool _loading = true;
  bool _failed = false;
  Color? _paper;
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    _web = _open(widget.goTo.value ?? widget.home.resolve('/mail'));
    widget.goTo.value = null;
    widget.goTo.addListener(_go);
  }

  void _go() {
    final page = widget.goTo.value;
    if (page == null) return;
    widget.goTo.value = null;
    setState(() => _failed = false);
    _web.loadRequest(page);
  }

  WebViewController _open(Uri page) {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      // The website also looks for this name, to tell it is inside the app.
      ..addJavaScriptChannel('PostSinkApp', onMessageReceived: _fromPage)
      // The website shows a way to the app's settings where it finds this one.
      ..addJavaScriptChannel(
        'PostSinkAppSettings',
        onMessageReceived: (_) => _settings(),
      )
      // The same two under their names from before the rename, for a server
      // that hasn't been updated yet.
      ..addJavaScriptChannel('MailLessApp', onMessageReceived: _fromPage)
      ..addJavaScriptChannel(
        'MailLessAppSettings',
        onMessageReceived: (_) => _settings(),
      )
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

  Future<void> _settings() async {
    final url = Uri.tryParse(await _web.currentUrl() ?? '');
    if (mounted && url != null && _browsing.isHome(url)) {
      widget.onAppSettings();
    }
  }

  @override
  void dispose() {
    widget.goTo.removeListener(_go);
    _settled?.cancel();
    super.dispose();
  }

  NavigationDecision _decide(NavigationRequest request) {
    // Frames inside a page, such as the Turnstile check, are the page's business.
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final url = Uri.tryParse(request.url);
    if (url == null) return NavigationDecision.prevent;
    if (_browsing.decide(url) == Where.inside) {
      return NavigationDecision.navigate;
    }
    unawaited(_openOutside(url));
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
    final access = url.host.endsWith('.cloudflareaccess.com');
    if (access != _atAccess) setState(() => _atAccess = access);
    if (!_browsing.isHome(url)) return;
    _left = url;
    if (signedOutPage(url.path)) {
      if (!_gone) {
        _gone = true;
        widget.onSignedOut();
      }
      return;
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
    if (home) return _web.loadRequest(widget.home.resolve('/mail'));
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
                        const ColoredBoxOfPage(
                          child: Column(
                            children: [
                              Expanded(child: SplashBody()),
                              AirEdge(),
                            ],
                          ),
                        ),
                      if (_failed) _unreachable(),
                    ],
                  ),
                ),
                if ((_atAccess || _failed) && !typing)
                  TextButton(
                    onPressed: widget.onLeave,
                    child: Text(
                      widget.cloud
                          ? 'Use self deployed'
                          : widget.hasCloud
                          ? 'Use PostSink Cloud'
                          : 'Use another address',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _unreachable() => ColoredBoxOfPage(
    child: Column(
      children: [
        const AirEdge(),
        Expanded(child: _undelivered()),
      ],
    ),
  );

  Widget _undelivered() => Fill(
    children: [
      const Spacer(),
      const Center(child: Stamp('NOT\nDELIVERED')),
      const SizedBox(height: 30),
      Text(
        'Can\'t reach PostSink',
        textAlign: TextAlign.center,
        style: headline(context, 30),
      ),
      const SizedBox(height: 10),
      Text(
        '${widget.home.host} didn\'t answer. Check your connection.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 17, color: context.paint.muted),
      ),
      const Spacer(),
      FilledButton(
        onPressed: () {
          setState(() {
            _failed = false;
            _loading = true;
          });
          _web.loadRequest(widget.home.resolve('/mail'));
        },
        child: const Text('Try again'),
      ),
    ],
  );
}

/// The app's page colour behind what stands in for the website.
class ColoredBoxOfPage extends StatelessWidget {
  const ColoredBoxOfPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: context.paint.bg, child: child);
}
