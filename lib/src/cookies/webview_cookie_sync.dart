import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../cloudflare/cloudflare_helper.dart';

/// Synchronizes cookies between a CookieJar (used by Dio) and
/// WebView's native cookie manager.
///
/// This is essential for CloudFlare bypass, as the challenge is solved
/// in WebView but the resulting cookies need to be used by Dio.
class WebViewCookieSync {
  final CookieJar _cookieJar;
  final WebViewCookieManager _webViewCookieManager;

  WebViewCookieSync(this._cookieJar)
      : _webViewCookieManager = WebViewCookieManager();

  /// Gets the WebView cookie manager instance.
  WebViewCookieManager get webViewCookieManager => _webViewCookieManager;

  /// Syncs cookies from WebView to the CookieJar.
  ///
  /// This should be called after a WebView session completes to
  /// capture any cookies set by the website (including cf_clearance).
  Future<void> syncFromWebView(Uri uri) async {
    // Note: webview_flutter doesn't provide a direct method to get all cookies
    // for a URL. We rely on the WebViewController's runJavaScript to extract
    // cookies when needed, or use platform-specific implementations.
    // For now, this is a no-op as the cookies are already in the WebView.
  }

  /// Syncs cookies from the CookieJar to WebView.
  ///
  /// This should be called before loading a URL in WebView to
  /// ensure any existing session cookies are available.
  Future<void> syncToWebView(Uri uri) async {
    final cookies = await _cookieJar.loadForRequest(uri);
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
  }

  /// Gets the cf_clearance cookie from the CookieJar for the given URL.
  Future<String?> getClearanceFromJar(Uri uri) async {
    final cookies = await _cookieJar.loadForRequest(uri);
    for (final cookie in cookies) {
      if (cookie.name == CloudFlareHelper.cfClearanceCookie) {
        return cookie.value;
      }
    }
    return null;
  }

  /// Clears all CloudFlare cookies from the CookieJar.
  Future<void> clearCloudFlareCookies(Uri uri) async {
    // Clear from CookieJar
    final jarCookies = await _cookieJar.loadForRequest(uri);
    final toKeep = jarCookies
        .where((c) => !CloudFlareHelper.isCloudFlareCookie(c.name))
        .toList();

    await _cookieJar.delete(uri);
    if (toKeep.isNotEmpty) {
      await _cookieJar.saveFromResponse(uri, toKeep);
    }

    // Clear from WebView by setting expired cookies
    for (final cookie in jarCookies) {
      if (CloudFlareHelper.isCloudFlareCookie(cookie.name)) {
        // WebView doesn't have a direct delete method, but clearing all works
        await _webViewCookieManager.clearCookies();
        // Re-add non-CF cookies
        for (final keepCookie in toKeep) {
          await _webViewCookieManager.setCookie(
            WebViewCookie(
              name: keepCookie.name,
              value: keepCookie.value,
              domain: keepCookie.domain ?? uri.host,
              path: keepCookie.path ?? '/',
            ),
          );
        }
        break;
      }
    }
  }

  /// Clears all cookies from both WebView and CookieJar.
  Future<void> clearAll() async {
    await _webViewCookieManager.clearCookies();
    await _cookieJar.deleteAll();
  }

  /// Gets all cookies from the CookieJar for the given URL.
  Future<List<io.Cookie>> getJarCookies(Uri uri) async {
    return _cookieJar.loadForRequest(uri);
  }

  /// Converts cookies to a cookie header string.
  String cookiesToHeader(List<io.Cookie> cookies) {
    return cookies.map((c) => '${c.name}=${c.value}').join('; ');
  }

  /// Sets a single cookie in both WebView and CookieJar.
  Future<void> setCookie(Uri uri, io.Cookie cookie) async {
    await _cookieJar.saveFromResponse(uri, [cookie]);
    await _webViewCookieManager.setCookie(
      WebViewCookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain ?? uri.host,
        path: cookie.path ?? '/',
      ),
    );
  }

  /// Checks if the cf_clearance cookie exists in the cookie jar.
  Future<bool> hasClearanceCookie(Uri uri) async {
    final fromJar = await getClearanceFromJar(uri);
    return fromJar != null;
  }

  /// Saves cookies from a JavaScript document.cookie string to the jar.
  Future<void> saveCookiesFromJsString(Uri uri, String jsCookieString) async {
    if (jsCookieString.isEmpty) return;

    final cookies = <io.Cookie>[];
    for (final part in jsCookieString.split(';')) {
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

    if (cookies.isNotEmpty) {
      await _cookieJar.saveFromResponse(uri, cookies);
    }
  }
}
