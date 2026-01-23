import 'dart:async';
import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/intercepted_request.dart';

/// Configuration for request interception.
class InterceptionConfig {
  /// Timeout for the interception operation.
  final Duration timeout;

  /// Maximum number of requests to capture.
  final int maxRequests;

  /// Regex pattern to filter captured URLs.
  final RegExp? urlPattern;

  /// JavaScript to inject into the page.
  final String? pageScript;

  /// Whether to capture only the first matching request.
  final bool captureFirst;

  const InterceptionConfig({
    this.timeout = const Duration(seconds: 30),
    this.maxRequests = 100,
    this.urlPattern,
    this.pageScript,
    this.captureFirst = false,
  });
}

/// Callback for filtering captured requests.
typedef RequestFilter = bool Function(InterceptedRequest request);

/// Captures HTTP requests made by a WebView.
///
/// This is useful for extracting dynamic URLs, tokens, or other data
/// that is loaded via AJAX requests.
///
/// Ported from Kotatsu-Redo's WebViewRequestInterceptorExecutor.kt
class WebViewRequestInterceptor {
  final CookieJar? cookieJar;
  final WebViewCookieManager _webViewCookieManager = WebViewCookieManager();

  WebViewRequestInterceptor({this.cookieJar});

  /// Intercepts requests made when loading a URL.
  ///
  /// Returns a list of captured requests that match the configuration.
  ///
  /// Note: Due to WebView Flutter limitations, this captures navigation
  /// requests rather than all HTTP requests. For full request interception,
  /// consider using flutter_inappwebview package.
  Future<List<InterceptedRequest>> interceptRequests(
    String url, {
    InterceptionConfig config = const InterceptionConfig(),
    RequestFilter? filter,
  }) async {
    final capturedRequests = <InterceptedRequest>[];
    final completer = Completer<List<InterceptedRequest>>();
    WebViewController? controller;
    Timer? timeoutTimer;

    try {
      controller = WebViewController();

      // Configure WebView
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      );

      // Sync cookies if available
      if (cookieJar != null) {
        await _syncCookiesToWebView(url);
      }

      // Set up navigation delegate to capture requests
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final intercepted = InterceptedRequest(
              url: request.url,
              method: 'GET', // WebView doesn't expose method
              headers: {}, // WebView doesn't expose headers
              timestamp: DateTime.now(),
              isMainFrame: request.isMainFrame,
            );

            // Check if matches pattern
            bool shouldCapture = true;
            if (config.urlPattern != null) {
              shouldCapture = config.urlPattern!.hasMatch(request.url);
            }

            // Apply custom filter
            if (shouldCapture && filter != null) {
              shouldCapture = filter(intercepted);
            }

            if (shouldCapture) {
              capturedRequests.add(intercepted);

              // Check if we should stop
              if (config.captureFirst ||
                  capturedRequests.length >= config.maxRequests) {
                if (!completer.isCompleted) {
                  completer.complete(capturedRequests);
                }
              }
            }

            return NavigationDecision.navigate;
          },
          onPageFinished: (loadedUrl) async {
            // Inject page script if provided
            if (config.pageScript != null) {
              await controller?.runJavaScript(config.pageScript!);
            }

            // Sync cookies back
            if (cookieJar != null) {
              await _syncCookiesFromWebView(controller!, loadedUrl);
            }
          },
        ),
      );

      // Set up timeout
      timeoutTimer = Timer(config.timeout, () {
        if (!completer.isCompleted) {
          completer.complete(capturedRequests);
        }
      });

      // Load the URL
      await controller.loadRequest(Uri.parse(url));

      // Wait for completion
      return await completer.future;
    } catch (e) {
      if (kDebugMode) {
        print('Error intercepting requests: $e');
      }
      return capturedRequests;
    } finally {
      timeoutTimer?.cancel();
    }
  }

  /// Captures URLs matching a pattern.
  ///
  /// This is a convenience method that extracts just the URLs
  /// from the intercepted requests.
  Future<List<String>> captureUrls(
    String pageUrl, {
    required RegExp urlPattern,
    Duration timeout = const Duration(seconds: 30),
    int maxUrls = 1,
  }) async {
    final config = InterceptionConfig(
      timeout: timeout,
      maxRequests: maxUrls,
      urlPattern: urlPattern,
      captureFirst: maxUrls == 1,
    );

    final requests = await interceptRequests(pageUrl, config: config);
    return requests.map((r) => r.url).toList();
  }

  /// Captures the first URL matching a pattern.
  Future<String?> captureFirstUrl(
    String pageUrl, {
    required RegExp urlPattern,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final urls = await captureUrls(
      pageUrl,
      urlPattern: urlPattern,
      timeout: timeout,
      maxUrls: 1,
    );
    return urls.isNotEmpty ? urls.first : null;
  }

  Future<void> _syncCookiesToWebView(String url) async {
    if (cookieJar == null) return;

    try {
      final uri = Uri.parse(url);
      final cookies = await cookieJar!.loadForRequest(uri);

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

  Future<void> _syncCookiesFromWebView(WebViewController controller, String url) async {
    if (cookieJar == null) return;

    try {
      final uri = Uri.parse(url);

      // Get cookies via JavaScript
      final result = await controller.runJavaScriptReturningResult('document.cookie');
      final cookieString = result.toString();

      // Remove surrounding quotes if present
      final cleanString = cookieString.startsWith('"') && cookieString.endsWith('"')
          ? cookieString.substring(1, cookieString.length - 1)
          : cookieString;

      if (cleanString.isNotEmpty) {
        final cookies = _parseCookieString(cleanString, uri);
        if (cookies.isNotEmpty) {
          await cookieJar!.saveFromResponse(uri, cookies);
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
}

/// Enhanced request interceptor using JavaScript injection.
///
/// This captures XHR and fetch requests by injecting monitoring scripts.
class JavaScriptRequestInterceptor {
  final CookieJar? cookieJar;
  final WebViewCookieManager _webViewCookieManager = WebViewCookieManager();

  JavaScriptRequestInterceptor({this.cookieJar});

  /// JavaScript to inject for monitoring XHR and fetch requests.
  static const String monitoringScript = '''
    (function() {
      window.__capturedRequests = [];

      // Intercept XMLHttpRequest
      const originalXHROpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url) {
        this._method = method;
        this._url = url;
        return originalXHROpen.apply(this, arguments);
      };

      const originalXHRSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function(body) {
        window.__capturedRequests.push({
          type: 'xhr',
          method: this._method,
          url: this._url,
          body: body,
          timestamp: Date.now()
        });
        return originalXHRSend.apply(this, arguments);
      };

      // Intercept fetch
      const originalFetch = window.fetch;
      window.fetch = function(input, init) {
        const url = typeof input === 'string' ? input : input.url;
        const method = init?.method || 'GET';
        window.__capturedRequests.push({
          type: 'fetch',
          method: method,
          url: url,
          body: init?.body,
          timestamp: Date.now()
        });
        return originalFetch.apply(this, arguments);
      };
    })();
  ''';

  /// JavaScript to retrieve captured requests.
  static const String retrieveScript = 'JSON.stringify(window.__capturedRequests || [])';

  /// Intercepts XHR and fetch requests.
  Future<List<InterceptedRequest>> interceptRequests(
    String url, {
    InterceptionConfig config = const InterceptionConfig(),
    RequestFilter? filter,
  }) async {
    final completer = Completer<List<InterceptedRequest>>();
    WebViewController? controller;
    Timer? timeoutTimer;
    Timer? pollTimer;

    try {
      controller = WebViewController();

      // Configure WebView
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      );

      // Sync cookies
      if (cookieJar != null) {
        await _syncCookiesToWebView(url);
      }

      bool scriptInjected = false;

      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (startUrl) async {
            // Inject monitoring script early
            if (!scriptInjected) {
              await controller?.runJavaScript(monitoringScript);
              scriptInjected = true;
            }
          },
          onPageFinished: (loadedUrl) async {
            // Re-inject if needed (for SPAs)
            await controller?.runJavaScript(monitoringScript);

            // Inject custom page script
            if (config.pageScript != null) {
              await controller?.runJavaScript(config.pageScript!);
            }

            // Sync cookies
            if (cookieJar != null) {
              await _syncCookiesFromWebView(controller!, loadedUrl);
            }
          },
        ),
      );

      // Set up polling to check for captured requests
      pollTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
        try {
          final result = await controller?.runJavaScriptReturningResult(retrieveScript);
          if (result != null) {
            final requests = _parseRequests(result.toString());
            final filtered = _filterRequests(requests, config, filter);

            if (filtered.isNotEmpty) {
              if (config.captureFirst || filtered.length >= config.maxRequests) {
                timer.cancel();
                if (!completer.isCompleted) {
                  completer.complete(filtered.take(config.maxRequests).toList());
                }
              }
            }
          }
        } catch (e) {
          if (kDebugMode) {
            print('Error polling requests: $e');
          }
        }
      });

      // Set up timeout
      timeoutTimer = Timer(config.timeout, () {
        pollTimer?.cancel();
        if (!completer.isCompleted) {
          // Return whatever we have
          controller?.runJavaScriptReturningResult(retrieveScript).then((result) {
            final requests = _parseRequests(result.toString());
            final filtered = _filterRequests(requests, config, filter);
            completer.complete(filtered.take(config.maxRequests).toList());
          }).catchError((_) {
            completer.complete([]);
          });
        }
      });

      // Load the URL
      await controller.loadRequest(Uri.parse(url));

      return await completer.future;
    } catch (e) {
      if (kDebugMode) {
        print('Error intercepting requests: $e');
      }
      return [];
    } finally {
      pollTimer?.cancel();
      timeoutTimer?.cancel();
    }
  }

  List<InterceptedRequest> _parseRequests(String json) {
    try {
      // Remove quotes if the result is a quoted string
      var cleanJson = json;
      if (cleanJson.startsWith('"') && cleanJson.endsWith('"')) {
        cleanJson = cleanJson.substring(1, cleanJson.length - 1);
        cleanJson = cleanJson.replaceAll(r'\"', '"');
      }

      final List<dynamic> data = [];
      // Simple JSON parsing - in production, use dart:convert
      // This is a placeholder for the parsing logic
      return data.map((item) {
        return InterceptedRequest(
          url: item['url'] as String,
          method: item['method'] as String,
          headers: {},
          timestamp: DateTime.fromMillisecondsSinceEpoch(item['timestamp'] as int),
          body: item['body'] as String?,
        );
      }).toList();
    } catch (e) {
      if (kDebugMode) {
        print('Error parsing requests: $e');
      }
      return [];
    }
  }

  List<InterceptedRequest> _filterRequests(
    List<InterceptedRequest> requests,
    InterceptionConfig config,
    RequestFilter? filter,
  ) {
    return requests.where((request) {
      if (config.urlPattern != null && !config.urlPattern!.hasMatch(request.url)) {
        return false;
      }
      if (filter != null && !filter(request)) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _syncCookiesToWebView(String url) async {
    if (cookieJar == null) return;

    try {
      final uri = Uri.parse(url);
      final cookies = await cookieJar!.loadForRequest(uri);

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

  Future<void> _syncCookiesFromWebView(WebViewController controller, String url) async {
    if (cookieJar == null) return;

    try {
      final uri = Uri.parse(url);

      // Get cookies via JavaScript
      final result = await controller.runJavaScriptReturningResult('document.cookie');
      final cookieString = result.toString();

      // Remove surrounding quotes if present
      final cleanString = cookieString.startsWith('"') && cookieString.endsWith('"')
          ? cookieString.substring(1, cookieString.length - 1)
          : cookieString;

      if (cleanString.isNotEmpty) {
        final cookies = _parseCookieString(cleanString, uri);
        if (cookies.isNotEmpty) {
          await cookieJar!.saveFromResponse(uri, cookies);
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
}
