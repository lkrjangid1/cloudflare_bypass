import 'dart:async';
import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'cloudflare_helper.dart';

/// Callback interface for CloudFlare WebView events.
abstract class CloudFlareCallback {
  /// Called when the page has finished loading.
  void onPageLoaded(String url);

  /// Called when the CloudFlare challenge has been solved.
  void onCheckPassed();

  /// Called when a loop is detected (page keeps reloading without success).
  void onLoopDetected();

  /// Called when an error occurs.
  void onError(Object error);

  /// Called when the page title changes.
  void onTitleChanged(String title);
}

/// Controller for CloudFlare WebView bypass.
///
/// This class manages the WebView state and monitors for successful
/// bypass by checking for clearance/challenge cookies.
///
/// Ported from Kotatsu-Redo's CloudFlareClient.kt
class CloudFlareWebViewController {
  /// Maximum number of page loads before detecting a loop.
  static const int maxLoopCounter = 3;

  /// The target URL to bypass.
  final String targetUrl;

  /// Cookie jar for storing cookies.
  final CookieJar cookieJar;

  /// Callback for bypass events.
  final CloudFlareCallback callback;

  /// Headers to filter out from WebView requests.
  final Set<String> blockedHeaders;

  /// Whether to intercept and filter requests.
  final bool interceptRequests;

  final WebViewCookieManager _webViewCookieManager = WebViewCookieManager();

  WebViewController? _controller;
  String? _oldBypassCookie;
  int _counter = 0;
  bool _checkPassed = false;
  Timer? _checkTimer;

  CloudFlareWebViewController({
    required this.targetUrl,
    required this.cookieJar,
    required this.callback,
    this.blockedHeaders = const {
      'sec-ch-ua',
      'sec-ch-ua-full-version-list',
      'sec-ch-ua-mobile',
      'x-requested-with',
    },
    this.interceptRequests = false,
  });

  /// Initializes the controller with a WebViewController.
  Future<void> initialize(WebViewController controller) async {
    _controller = controller;
    _oldBypassCookie = await _getBypassCookieFromJar();
    _counter = 0;
    _checkPassed = false;

    // Set up navigation delegate
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: _onPageStarted,
        onPageFinished: _onPageFinished,
        onWebResourceError: _onWebResourceError,
        onNavigationRequest: interceptRequests ? _onNavigationRequest : null,
      ),
    );

    // Enable JavaScript
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

    // Set user agent
    await controller.setUserAgent(
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    );
  }

  /// Loads the target URL in the WebView.
  Future<void> loadUrl() async {
    if (_controller == null) {
      throw StateError('Controller not initialized');
    }

    // Sync cookies to WebView before loading
    await _syncCookiesToWebView();

    await _controller!.loadRequest(Uri.parse(targetUrl));
  }

  /// Resets the bypass state and reloads the page.
  Future<void> reset() async {
    _counter = 0;
    _checkPassed = false;
    _checkTimer?.cancel();

    // Clear bypass cookies
    await _clearCloudFlareCookies();

    // Reload the page
    await loadUrl();
  }

  /// Disposes of resources.
  void dispose() {
    _checkTimer?.cancel();
  }

  void _onPageStarted(String url) {
    _checkTimer?.cancel();
    _scheduleCheck();
  }

  void _onPageFinished(String url) {
    callback.onPageLoaded(url);
    _scheduleCheck();

    // Also update title
    _controller?.getTitle().then((title) {
      if (title != null) {
        callback.onTitleChanged(title);
      }
    });
  }

  void _onWebResourceError(WebResourceError error) {
    if (kDebugMode) {
      print('CloudFlare WebView error: ${error.description}');
    }
    callback.onError(error);
  }

  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    // Allow all navigations during bypass
    return NavigationDecision.navigate;
  }

  void _scheduleCheck() {
    _checkTimer?.cancel();
    _checkTimer = Timer(const Duration(milliseconds: 500), _checkClearance);
  }

  Future<void> _checkClearance() async {
    if (_checkPassed) return;

    // Get cookies from JavaScript
    final bypassCookie = await _getBypassCookieFromJs();

    if (bypassCookie != null && bypassCookie != _oldBypassCookie) {
      // Bypass successful!
      _checkPassed = true;

      // Sync cookies back to the jar
      await _syncCookiesFromWebView();

      callback.onCheckPassed();
    } else {
      _counter++;
      if (_counter >= maxLoopCounter) {
        // Loop detected
        callback.onLoopDetected();
      }
    }
  }

  Future<String?> _getBypassCookieFromJs() async {
    if (_controller == null) return null;

    try {
      // Get cookies via JavaScript
      final result = await _controller!.runJavaScriptReturningResult(
        'document.cookie',
      );

      final cookieString = result.toString();
      // Remove surrounding quotes if present
      final cleanString = cookieString.startsWith('"') && cookieString.endsWith('"')
          ? cookieString.substring(1, cookieString.length - 1)
          : cookieString;

      return CloudFlareHelper.getBypassCookieFromCookieString(cleanString);
    } catch (e) {
      if (kDebugMode) {
        print('Error getting cookies from JavaScript: $e');
      }
      return null;
    }
  }

  Future<String?> _getBypassCookieFromJar() async {
    try {
      final uri = Uri.parse(targetUrl);
      final jarCookies = await cookieJar.loadForRequest(uri);
      final cookieString =
          jarCookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
      return CloudFlareHelper.getBypassCookieFromCookieString(cookieString);
    } catch (e) {
      if (kDebugMode) {
        print('Error getting bypass cookies from jar: $e');
      }
    }
    return null;
  }

  Future<void> _syncCookiesToWebView() async {
    try {
      final uri = Uri.parse(targetUrl);
      final cookies = await cookieJar.loadForRequest(uri);

      for (final cookie in cookies) {
        await _webViewCookieManager.setCookie(
          WebViewCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain ?? uri.host,
            path: cookie.path ?? '/',
          ),
        );
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error syncing cookies to WebView: $e');
      }
    }
  }

  Future<void> _syncCookiesFromWebView() async {
    if (_controller == null) return;

    try {
      final uri = Uri.parse(targetUrl);

      // Get cookies via JavaScript
      final result = await _controller!.runJavaScriptReturningResult(
        'document.cookie',
      );

      final cookieString = result.toString();
      // Remove surrounding quotes if present
      final cleanString = cookieString.startsWith('"') && cookieString.endsWith('"')
          ? cookieString.substring(1, cookieString.length - 1)
          : cookieString;

      if (cleanString.isNotEmpty) {
        final cookies = _parseCookieString(cleanString, uri);
        if (cookies.isNotEmpty) {
          await cookieJar.saveFromResponse(uri, cookies);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error syncing cookies from WebView: $e');
      }
    }
  }

  List<io.Cookie> _parseCookieString(String cookieString, Uri uri) {
    final cookies = <io.Cookie>[];
    for (final part in cookieString.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;

      final equalsIndex = trimmed.indexOf('=');
      if (equalsIndex > 0) {
        final name = trimmed.substring(0, equalsIndex).trim();
        final value = trimmed.substring(equalsIndex + 1).trim();
        final cookie = io.Cookie(name, value)
          ..domain = uri.host
          ..path = '/';
        cookies.add(cookie);
      }
    }
    return cookies;
  }

  Future<void> _clearCloudFlareCookies() async {
    try {
      // Clear from WebView
      await _webViewCookieManager.clearCookies();

      // Clear from cookie jar
      final uri = Uri.parse(targetUrl);
      final jarCookies = await cookieJar.loadForRequest(uri);
      final toKeep = jarCookies
          .where((c) => !CloudFlareHelper.isBypassCookie(c.name))
          .toList();

      await cookieJar.delete(uri);
      if (toKeep.isNotEmpty) {
        await cookieJar.saveFromResponse(uri, toKeep);
        // Re-add non-bypass cookies to WebView
        for (final cookie in toKeep) {
          await _webViewCookieManager.setCookie(
            WebViewCookie(
              name: cookie.name,
              value: cookie.value,
              domain: cookie.domain ?? uri.host,
              path: cookie.path ?? '/',
            ),
          );
        }
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error clearing bypass cookies: $e');
      }
    }
  }

  /// Gets the current cookies from the cookie jar.
  Future<List<io.Cookie>> getCookies() async {
    final uri = Uri.parse(targetUrl);
    return cookieJar.loadForRequest(uri);
  }

  /// Checks if the bypass was successful.
  bool get isCheckPassed => _checkPassed;

  /// Gets the current loop counter.
  int get loopCounter => _counter;
}

/// Enhanced controller that intercepts requests and filters headers.
///
/// This is equivalent to Kotatsu's CloudFlareInterceptClient.
class CloudFlareInterceptWebViewController extends CloudFlareWebViewController {
  CloudFlareInterceptWebViewController({
    required super.targetUrl,
    required super.cookieJar,
    required super.callback,
    super.blockedHeaders,
  }) : super(interceptRequests: true);

  // Note: WebView Flutter doesn't provide a way to modify request headers
  // directly in the navigation delegate. For advanced header filtering,
  // consider using flutter_inappwebview package instead.
  //
  // The blockedHeaders are included for API compatibility, but actual
  // header filtering would require a more advanced WebView implementation.
}
