import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'cloudflare_webview_client.dart';

/// Result of the CloudFlare bypass operation.
class CloudFlareBypassResult {
  /// Whether the bypass was successful.
  final bool success;

  /// Error message if bypass failed.
  final String? error;

  /// The URL that was bypassed.
  final String url;

  const CloudFlareBypassResult({
    required this.success,
    this.error,
    required this.url,
  });
}

/// A full-screen WebView widget for solving CloudFlare challenges.
///
/// This widget displays a WebView that loads a CloudFlare-protected URL
/// and waits for the user to solve the challenge. Once the cf_clearance
/// cookie is obtained, it returns success.
///
/// Usage:
/// ```dart
/// final result = await Navigator.push<CloudFlareBypassResult>(
///   context,
///   MaterialPageRoute(
///     builder: (_) => CloudFlareWebView(
///       url: 'https://example.com',
///       cookieJar: myCookieJar,
///     ),
///   ),
/// );
/// ```
class CloudFlareWebView extends StatefulWidget {
  /// The URL to load and bypass.
  final String url;

  /// Cookie jar for storing cookies.
  final CookieJar cookieJar;

  /// Original request headers (for display purposes).
  final Map<String, dynamic>? headers;

  /// Whether to use the intercept client (filters headers).
  final bool useInterceptClient;

  /// Headers to block when using intercept client.
  final Set<String>? blockedHeaders;

  /// Custom title for the app bar.
  final String? title;

  /// Callback when bypass succeeds.
  final VoidCallback? onSuccess;

  /// Callback when bypass fails.
  final void Function(String error)? onFailure;

  /// Timeout for the bypass operation.
  final Duration timeout;

  const CloudFlareWebView({
    super.key,
    required this.url,
    required this.cookieJar,
    this.headers,
    this.useInterceptClient = false,
    this.blockedHeaders,
    this.title,
    this.onSuccess,
    this.onFailure,
    this.timeout = const Duration(minutes: 2),
  });

  @override
  State<CloudFlareWebView> createState() => _CloudFlareWebViewState();

  /// Shows the CloudFlare bypass page and returns the result.
  static Future<CloudFlareBypassResult> show(
    BuildContext context, {
    required String url,
    required CookieJar cookieJar,
    Map<String, dynamic>? headers,
    bool useInterceptClient = false,
    Set<String>? blockedHeaders,
    String? title,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final result = await Navigator.push<CloudFlareBypassResult>(
      context,
      MaterialPageRoute(
        builder: (_) => CloudFlareWebView(
          url: url,
          cookieJar: cookieJar,
          headers: headers,
          useInterceptClient: useInterceptClient,
          blockedHeaders: blockedHeaders,
          title: title,
          timeout: timeout,
        ),
      ),
    );

    return result ??
        CloudFlareBypassResult(
          success: false,
          error: 'Cancelled',
          url: url,
        );
  }
}

class _CloudFlareWebViewState extends State<CloudFlareWebView>
    implements CloudFlareCallback {
  late final WebViewController _webViewController;
  late final CloudFlareWebViewController _cfController;

  bool _isLoading = true;
  String _pageTitle = 'Solve Captcha';
  String? _error;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _initializeWebView();
  }

  Future<void> _initializeWebView() async {
    _webViewController = WebViewController();

    // Create the appropriate controller
    if (widget.useInterceptClient) {
      _cfController = CloudFlareInterceptWebViewController(
        targetUrl: widget.url,
        cookieJar: widget.cookieJar,
        callback: this,
        blockedHeaders: widget.blockedHeaders ??
            const {
              'sec-ch-ua',
              'sec-ch-ua-full-version-list',
              'sec-ch-ua-mobile',
              'x-requested-with',
            },
      );
    } else {
      _cfController = CloudFlareWebViewController(
        targetUrl: widget.url,
        cookieJar: widget.cookieJar,
        callback: this,
      );
    }

    await _cfController.initialize(_webViewController);
    await _cfController.loadUrl();

    // Set up timeout
    Future.delayed(widget.timeout, () {
      if (!_isDisposed && !_cfController.isCheckPassed) {
        _handleTimeout();
      }
    });
  }

  void _handleTimeout() {
    if (_isDisposed) return;

    _returnResult(CloudFlareBypassResult(
      success: false,
      error: 'Timeout exceeded',
      url: widget.url,
    ));
  }

  void _returnResult(CloudFlareBypassResult result) {
    if (_isDisposed) return;

    if (result.success) {
      widget.onSuccess?.call();
    } else if (result.error != null) {
      widget.onFailure?.call(result.error!);
    }

    Navigator.of(context).pop(result);
  }

  @override
  void dispose() {
    _isDisposed = true;
    _cfController.dispose();
    super.dispose();
  }

  // CloudFlareCallback implementations

  @override
  void onPageLoaded(String url) {
    if (_isDisposed) return;
    setState(() {
      _isLoading = false;
    });
  }

  @override
  void onCheckPassed() {
    if (_isDisposed) return;
    _returnResult(CloudFlareBypassResult(
      success: true,
      url: widget.url,
    ));
  }

  @override
  void onLoopDetected() {
    if (_isDisposed) return;
    // Show a retry option
    setState(() {
      _error = 'Loop detected. Please try again.';
    });
  }

  @override
  void onError(Object error) {
    if (_isDisposed) return;
    setState(() {
      _error = error.toString();
      _isLoading = false;
    });
  }

  @override
  void onTitleChanged(String title) {
    if (_isDisposed) return;
    setState(() {
      _pageTitle = title;
    });
  }

  Future<void> _retry() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    await _cfController.reset();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? _pageTitle),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => _returnResult(CloudFlareBypassResult(
            success: false,
            error: 'Cancelled by user',
            url: widget.url,
          )),
        ),
        actions: [
          if (_error != null || _cfController.loopCounter >= 2)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _retry,
              tooltip: 'Retry',
            ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _webViewController),
          if (_isLoading)
            const Center(
              child: CircularProgressIndicator(),
            ),
          if (_error != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: _retry,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A route for showing the CloudFlare bypass page.
///
/// This can be used with Navigator.push for more control over the navigation.
class CloudFlareBypassRoute extends MaterialPageRoute<CloudFlareBypassResult> {
  CloudFlareBypassRoute({
    required String url,
    required CookieJar cookieJar,
    Map<String, dynamic>? headers,
    bool useInterceptClient = false,
    Set<String>? blockedHeaders,
    String? title,
    Duration timeout = const Duration(minutes: 2),
    super.settings,
  }) : super(
          builder: (context) => CloudFlareWebView(
            url: url,
            cookieJar: cookieJar,
            headers: headers,
            useInterceptClient: useInterceptClient,
            blockedHeaders: blockedHeaders,
            title: title,
            timeout: timeout,
          ),
        );
}
