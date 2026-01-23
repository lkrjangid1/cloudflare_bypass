import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';

import '../cloudflare/cloudflare_helper.dart';

/// Abstract interface for cookie management operations.
///
/// This provides a unified interface for managing cookies across
/// both Dio HTTP client and WebView.
abstract class CookieManagerInterface {
  /// Loads cookies for the given URL.
  Future<List<io.Cookie>> loadForRequest(Uri uri);

  /// Saves cookies from a response for the given URL.
  Future<void> saveFromResponse(Uri uri, List<io.Cookie> cookies);

  /// Removes cookies matching the predicate for the given URL.
  Future<void> removeCookies(Uri uri, {bool Function(io.Cookie)? predicate});

  /// Removes all bypass cookies (CloudFlare/DDoS-Guard) for the given URL.
  Future<void> removeCloudFlareCookies(Uri uri);

  /// Clears all cookies.
  Future<void> clear();

  /// Gets the cf_clearance cookie value for the given URL.
  Future<String?> getClearanceCookie(Uri uri);

  /// Checks if the cf_clearance cookie exists for the given URL.
  Future<bool> hasClearanceCookie(Uri uri);
}

/// Default implementation of [CookieManagerInterface] using [CookieJar].
class CookieManager implements CookieManagerInterface {
  final CookieJar _cookieJar;

  CookieManager(this._cookieJar);

  /// Creates a new [CookieManager] with an in-memory cookie jar.
  factory CookieManager.memory() {
    return CookieManager(CookieJar());
  }

  /// Gets the underlying cookie jar.
  CookieJar get cookieJar => _cookieJar;

  @override
  Future<List<io.Cookie>> loadForRequest(Uri uri) async {
    return _cookieJar.loadForRequest(uri);
  }

  @override
  Future<void> saveFromResponse(Uri uri, List<io.Cookie> cookies) async {
    await _cookieJar.saveFromResponse(uri, cookies);
  }

  @override
  Future<void> removeCookies(Uri uri, {bool Function(io.Cookie)? predicate}) async {
    final cookies = await loadForRequest(uri);
    final toKeep = <io.Cookie>[];

    for (final cookie in cookies) {
      if (predicate != null && !predicate(cookie)) {
        toKeep.add(cookie);
      }
    }

    // Clear and re-add non-matching cookies
    await _cookieJar.delete(uri);
    if (toKeep.isNotEmpty) {
      await _cookieJar.saveFromResponse(uri, toKeep);
    }
  }

  @override
  Future<void> removeCloudFlareCookies(Uri uri) async {
    await removeCookies(
      uri,
      predicate: (cookie) => CloudFlareHelper.isBypassCookie(cookie.name),
    );
  }

  @override
  Future<void> clear() async {
    await _cookieJar.deleteAll();
  }

  @override
  Future<String?> getClearanceCookie(Uri uri) async {
    final cookies = await loadForRequest(uri);
    for (final cookie in cookies) {
      if (cookie.name == CloudFlareHelper.cfClearanceCookie) {
        return cookie.value;
      }
    }
    return null;
  }

  @override
  Future<bool> hasClearanceCookie(Uri uri) async {
    return await getClearanceCookie(uri) != null;
  }

  /// Converts cookies to a header string format.
  Future<String> getCookieHeader(Uri uri) async {
    final cookies = await loadForRequest(uri);
    return cookies.map((c) => '${c.name}=${c.value}').join('; ');
  }

  /// Parses a cookie header string and saves the cookies.
  Future<void> saveCookiesFromHeader(Uri uri, String cookieHeader) async {
    final cookies = <io.Cookie>[];

    for (final part in cookieHeader.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;

      final equalsIndex = trimmed.indexOf('=');
      if (equalsIndex > 0) {
        final name = trimmed.substring(0, equalsIndex).trim();
        final value = trimmed.substring(equalsIndex + 1).trim();
        cookies.add(io.Cookie(name, value));
      }
    }

    if (cookies.isNotEmpty) {
      await saveFromResponse(uri, cookies);
    }
  }
}
