import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Stands in for the platform's web view: records what is loaded and lets a test
/// say where the page has moved to.
class FakeWebViews extends WebViewPlatform {
  final loaded = <String>[];
  _Delegate? _delegate;
  final _channels = <String, void Function(JavaScriptMessage)>{};

  /// The page posting to one of the app's channels.
  void post(String channel, [String message = '']) =>
      _channels[channel]!(JavaScriptMessage(message: message));

  void moveTo(String url) => _delegate!.urlChanged!(UrlChange(url: url));

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller(params, this);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _delegate = _Delegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _View(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params, this.views) : super.implementation();
  final FakeWebViews views;

  @override
  Future<void> loadRequest(LoadRequestParams params) async =>
      views.loaded.add('${params.uri}');
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async =>
      views._channels[params.name] = params.onMessageReceived;
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async =>
      '"255,255,255"';
  @override
  Future<String?> currentUrl() async => views.loaded.lastOrNull;
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  UrlChangeCallback? urlChanged;

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async =>
      urlChanged = onUrlChange;
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback c) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback c) async {}
  @override
  Future<void> setOnPageFinished(PageEventCallback c) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback c) async {}
}

class _View extends PlatformWebViewWidget {
  _View(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
