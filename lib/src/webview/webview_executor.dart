import 'dart:async';
import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Configuration for WebView JavaScript execution.
class WebViewExecutorConfig {
  /// Timeout for the execution.
  final Duration timeout;

  /// JavaScript to execute after page loads.
  final String? pageScript;

  /// Whether to wait for page load before executing script.
  final bool waitForPageLoad;

  /// User agent to use.
  final String? userAgent;

  const WebViewExecutorConfig({
    this.timeout = const Duration(seconds: 30),
    this.pageScript,
    this.waitForPageLoad = true,
    this.userAgent,
  });
}

/// Result of WebView JavaScript execution.
class WebViewExecutorResult {
  /// Whether the execution was successful.
  final bool success;

  /// The result of the JavaScript execution.
  final dynamic result;

  /// Error message if execution failed.
  final String? error;

  /// Final URL after any redirects.
  final String? finalUrl;

  /// Page title.
  final String? title;

  const WebViewExecutorResult({
    required this.success,
    this.result,
    this.error,
    this.finalUrl,
    this.title,
  });
}

/// Executes JavaScript in a headless-like WebView context.
///
/// This is useful for extracting dynamic content that requires
/// JavaScript execution, such as VRF tokens or signed URLs.
///
/// Ported from Kotatsu-Redo's WebViewExecutor.kt
class WebViewExecutor {
  final CookieJar? cookieJar;
  final WebViewCookieManager _webViewCookieManager = WebViewCookieManager();

  WebViewExecutor({this.cookieJar});

  /// Executes JavaScript on a page and returns the result.
  ///
  /// The [script] should be a JavaScript expression that returns a value.
  /// For example: `document.querySelector('meta[name="token"]').content`
  Future<WebViewExecutorResult> execute(
    String url,
    String script, {
    WebViewExecutorConfig config = const WebViewExecutorConfig(),
  }) async {
    final completer = Completer<WebViewExecutorResult>();
    WebViewController? controller;

    try {
      controller = WebViewController();

      // Configure WebView
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

      if (config.userAgent != null) {
        await controller.setUserAgent(config.userAgent!);
      } else {
        await controller.setUserAgent(
          'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        );
      }

      // Sync cookies if available
      if (cookieJar != null) {
        await _syncCookiesToWebView(url);
      }

      String? finalUrl;
      String? title;
      var pageLoaded = false;

      // Set up navigation delegate
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (loadedUrl) async {
            finalUrl = loadedUrl;
            pageLoaded = true;

            // Get page title
            title = await controller?.getTitle();

            // Execute page script if provided
            if (config.pageScript != null) {
              await controller?.runJavaScript(config.pageScript!);
            }

            // Execute the main script
            if (!completer.isCompleted) {
              try {
                final result = await controller?.runJavaScriptReturningResult(script);

                // Sync cookies back
                if (cookieJar != null) {
                  await _syncCookiesFromWebView(controller!, loadedUrl);
                }

                completer.complete(WebViewExecutorResult(
                  success: true,
                  result: result,
                  finalUrl: finalUrl,
                  title: title,
                ));
              } catch (e) {
                completer.complete(WebViewExecutorResult(
                  success: false,
                  error: e.toString(),
                  finalUrl: finalUrl,
                  title: title,
                ));
              }
            }
          },
          onWebResourceError: (error) {
            if (!completer.isCompleted && !pageLoaded) {
              completer.complete(WebViewExecutorResult(
                success: false,
                error: error.description,
                finalUrl: finalUrl,
              ));
            }
          },
        ),
      );

      // Load the URL
      await controller.loadRequest(Uri.parse(url));

      // Set up timeout
      return await completer.future.timeout(
        config.timeout,
        onTimeout: () => WebViewExecutorResult(
          success: false,
          error: 'Execution timed out',
          finalUrl: finalUrl,
          title: title,
        ),
      );
    } catch (e) {
      return WebViewExecutorResult(
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Loads a page and returns the HTML content.
  Future<WebViewExecutorResult> getPageContent(
    String url, {
    WebViewExecutorConfig config = const WebViewExecutorConfig(),
  }) async {
    return execute(
      url,
      'document.documentElement.outerHTML',
      config: config,
    );
  }

  /// Extracts a value using a CSS selector.
  Future<WebViewExecutorResult> extractBySelector(
    String url,
    String selector, {
    String attribute = 'textContent',
    WebViewExecutorConfig config = const WebViewExecutorConfig(),
  }) async {
    final script = '''
      (function() {
        const el = document.querySelector('$selector');
        if (el) {
          return el.$attribute;
        }
        return null;
      })()
    ''';
    return execute(url, script, config: config);
  }

  /// Extracts multiple values using a CSS selector.
  Future<WebViewExecutorResult> extractAllBySelector(
    String url,
    String selector, {
    String attribute = 'textContent',
    WebViewExecutorConfig config = const WebViewExecutorConfig(),
  }) async {
    final script = '''
      (function() {
        const elements = document.querySelectorAll('$selector');
        return Array.from(elements).map(el => el.$attribute);
      })()
    ''';
    return execute(url, script, config: config);
  }

  /// Waits for an element to appear and extracts its value.
  Future<WebViewExecutorResult> waitForElement(
    String url,
    String selector, {
    String attribute = 'textContent',
    Duration pollInterval = const Duration(milliseconds: 100),
    WebViewExecutorConfig config = const WebViewExecutorConfig(),
  }) async {
    final script = '''
      new Promise((resolve, reject) => {
        const startTime = Date.now();
        const timeout = ${config.timeout.inMilliseconds};
        const interval = ${pollInterval.inMilliseconds};

        function check() {
          const el = document.querySelector('$selector');
          if (el) {
            resolve(el.$attribute);
          } else if (Date.now() - startTime > timeout) {
            reject('Element not found: $selector');
          } else {
            setTimeout(check, interval);
          }
        }

        check();
      })
    ''';
    return execute(url, script, config: config);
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
