import 'dart:convert';
import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:path_provider/path_provider.dart';

import '../cloudflare/cloudflare_helper.dart';
import 'cookie_manager.dart';

/// A persistent cookie jar that stores cookies to disk.
///
/// Cookies are stored in JSON format in the app's document directory.
/// This implementation automatically handles cookie expiration and
/// provides methods for managing CloudFlare-specific cookies.
///
/// Implements the same interface as [CookieJar] for compatibility.
class PersistentCookieJar implements CookieJar {
  final String _storagePath;
  bool _isInitialized = false;
  final Map<String, Map<String, _StoredCookie>> _hostCookies = {};

  PersistentCookieJar._(this._storagePath);

  /// Creates a new [PersistentCookieJar] with the given storage directory.
  ///
  /// If [storagePath] is null, it defaults to the app's document directory.
  static Future<PersistentCookieJar> create({String? storagePath}) async {
    final path = storagePath ?? await _getDefaultStoragePath();
    final jar = PersistentCookieJar._(path);
    await jar._initialize();
    return jar;
  }

  static Future<String> _getDefaultStoragePath() async {
    final directory = await getApplicationDocumentsDirectory();
    return '${directory.path}/cookies';
  }

  Future<void> _initialize() async {
    if (_isInitialized) return;

    final directory = io.Directory(_storagePath);
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }

    await _loadFromDisk();
    _isInitialized = true;
  }

  @override
  bool get ignoreExpires => false;

  @override
  Future<List<io.Cookie>> loadForRequest(Uri uri) async {
    await _ensureInitialized();
    _removeExpiredCookies();

    final host = _normalizeHost(uri.host);
    final cookies = <io.Cookie>[];

    // Check exact host match
    if (_hostCookies.containsKey(host)) {
      cookies.addAll(_getCookiesForPath(_hostCookies[host]!, uri.path));
    }

    // Check domain cookies (e.g., .example.com matches sub.example.com)
    for (final entry in _hostCookies.entries) {
      if (entry.key.startsWith('.') && host.endsWith(entry.key.substring(1))) {
        cookies.addAll(_getCookiesForPath(entry.value, uri.path));
      }
    }

    return cookies;
  }

  List<io.Cookie> _getCookiesForPath(
    Map<String, _StoredCookie> hostCookies,
    String path,
  ) {
    final cookies = <io.Cookie>[];
    for (final stored in hostCookies.values) {
      if (_pathMatches(path, stored.path)) {
        cookies.add(stored.toCookie());
      }
    }
    return cookies;
  }

  bool _pathMatches(String requestPath, String cookiePath) {
    if (cookiePath == '/') return true;
    if (requestPath == cookiePath) return true;
    if (requestPath.startsWith(cookiePath)) {
      if (cookiePath.endsWith('/')) return true;
      if (requestPath.length > cookiePath.length &&
          requestPath[cookiePath.length] == '/') {
        return true;
      }
    }
    return false;
  }

  @override
  Future<void> saveFromResponse(Uri uri, List<io.Cookie> cookies) async {
    await _ensureInitialized();

    for (final cookie in cookies) {
      final domain = cookie.domain ?? uri.host;
      final host = _normalizeHost(domain);

      _hostCookies.putIfAbsent(host, () => {});

      final stored = _StoredCookie(
        name: cookie.name,
        value: cookie.value,
        domain: host,
        path: cookie.path ?? '/',
        secure: cookie.secure,
        httpOnly: cookie.httpOnly,
        expires: cookie.expires,
      );

      _hostCookies[host]![_cookieKey(stored)] = stored;
    }

    await _saveToDisk();
  }

  @override
  Future<void> delete(Uri uri, [bool withDomainSharedCookie = false]) async {
    await _ensureInitialized();

    final host = _normalizeHost(uri.host);
    _hostCookies.remove(host);

    if (withDomainSharedCookie) {
      final keysToRemove = <String>[];
      for (final key in _hostCookies.keys) {
        if (key.startsWith('.') && host.endsWith(key.substring(1))) {
          keysToRemove.add(key);
        }
      }
      for (final key in keysToRemove) {
        _hostCookies.remove(key);
      }
    }

    await _saveToDisk();
  }

  @override
  Future<void> deleteAll() async {
    await _ensureInitialized();
    _hostCookies.clear();
    await _saveToDisk();
  }

  /// Removes all CloudFlare cookies for the given URL.
  Future<void> removeCloudFlareCookies(Uri uri) async {
    await _ensureInitialized();

    final host = _normalizeHost(uri.host);

    if (_hostCookies.containsKey(host)) {
      final toRemove = <String>[];
      for (final entry in _hostCookies[host]!.entries) {
        if (CloudFlareHelper.isCloudFlareCookie(entry.value.name)) {
          toRemove.add(entry.key);
        }
      }
      for (final key in toRemove) {
        _hostCookies[host]!.remove(key);
      }
    }

    await _saveToDisk();
  }

  /// Gets the cf_clearance cookie value for the given URL.
  Future<String?> getClearanceCookie(Uri uri) async {
    final cookies = await loadForRequest(uri);
    for (final cookie in cookies) {
      if (cookie.name == CloudFlareHelper.cfClearanceCookie) {
        return cookie.value;
      }
    }
    return null;
  }

  /// Removes all cookies matching the predicate.
  Future<void> removeCookies(
    Uri uri, {
    bool Function(io.Cookie)? predicate,
  }) async {
    await _ensureInitialized();

    final host = _normalizeHost(uri.host);

    if (_hostCookies.containsKey(host)) {
      if (predicate != null) {
        final toRemove = <String>[];
        for (final entry in _hostCookies[host]!.entries) {
          if (predicate(entry.value.toCookie())) {
            toRemove.add(entry.key);
          }
        }
        for (final key in toRemove) {
          _hostCookies[host]!.remove(key);
        }
      } else {
        _hostCookies[host]!.clear();
      }
    }

    await _saveToDisk();
  }

  String _normalizeHost(String host) {
    return host.toLowerCase();
  }

  String _cookieKey(_StoredCookie cookie) {
    return '${cookie.name}|${cookie.path}';
  }

  void _removeExpiredCookies() {
    final now = DateTime.now();
    for (final hostCookies in _hostCookies.values) {
      hostCookies.removeWhere((_, cookie) => cookie.isExpired(now));
    }
  }

  Future<void> _ensureInitialized() async {
    if (!_isInitialized) {
      await _initialize();
    }
  }

  Future<void> _loadFromDisk() async {
    final file = io.File('$_storagePath/cookies.json');
    if (!file.existsSync()) return;

    try {
      final content = await file.readAsString();
      final data = json.decode(content) as Map<String, dynamic>;

      for (final hostEntry in data.entries) {
        final hostCookies = <String, _StoredCookie>{};
        final cookiesData = hostEntry.value as Map<String, dynamic>;

        for (final cookieEntry in cookiesData.entries) {
          final cookieData = cookieEntry.value as Map<String, dynamic>;
          final stored = _StoredCookie.fromJson(cookieData);
          hostCookies[cookieEntry.key] = stored;
        }

        _hostCookies[hostEntry.key] = hostCookies;
      }

      _removeExpiredCookies();
    } catch (_) {
      // Ignore load errors, start fresh
    }
  }

  Future<void> _saveToDisk() async {
    final file = io.File('$_storagePath/cookies.json');

    final data = <String, Map<String, Map<String, dynamic>>>{};
    for (final hostEntry in _hostCookies.entries) {
      final hostData = <String, Map<String, dynamic>>{};
      for (final cookieEntry in hostEntry.value.entries) {
        hostData[cookieEntry.key] = cookieEntry.value.toJson();
      }
      data[hostEntry.key] = hostData;
    }

    await file.writeAsString(json.encode(data));
  }

  /// Creates a [CookieManager] wrapper for this jar.
  CookieManager toCookieManager() {
    return CookieManager(this);
  }
}

class _StoredCookie {
  final String name;
  final String value;
  final String domain;
  final String path;
  final bool secure;
  final bool httpOnly;
  final DateTime? expires;

  _StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
    this.secure = false,
    this.httpOnly = false,
    this.expires,
  });

  factory _StoredCookie.fromJson(Map<String, dynamic> json) {
    return _StoredCookie(
      name: json['name'] as String,
      value: json['value'] as String,
      domain: json['domain'] as String,
      path: json['path'] as String? ?? '/',
      secure: json['secure'] as bool? ?? false,
      httpOnly: json['httpOnly'] as bool? ?? false,
      expires: json['expires'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['expires'] as int)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'value': value,
      'domain': domain,
      'path': path,
      'secure': secure,
      'httpOnly': httpOnly,
      if (expires != null) 'expires': expires!.millisecondsSinceEpoch,
    };
  }

  bool isExpired(DateTime now) {
    return expires != null && now.isAfter(expires!);
  }

  io.Cookie toCookie() {
    final cookie = io.Cookie(name, value)
      ..domain = domain
      ..path = path
      ..secure = secure
      ..httpOnly = httpOnly;

    if (expires != null) {
      cookie.expires = expires;
    }

    return cookie;
  }
}
