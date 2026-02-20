import 'dart:convert';
import 'dart:io' as io;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import 'proxy_config.dart';
import 'proxy_exception.dart';

/// Result of a proxy request.
class ProxyResult {
  /// The final resolved URL after proxy redirection.
  final String resolvedUrl;

  /// The response body from the final URL.
  final String body;

  /// HTTP status code.
  final int statusCode;

  /// Response headers.
  final Map<String, List<String>> headers;

  /// Whether the request was successful.
  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  const ProxyResult({
    required this.resolvedUrl,
    required this.body,
    required this.statusCode,
    required this.headers,
  });
}

/// Cached proxy URL entry.
class _CacheEntry {
  final String proxyUrl;
  final DateTime expiry;

  _CacheEntry(this.proxyUrl, this.expiry);

  bool get isExpired => DateTime.now().isAfter(expiry);
}

/// Service for handling Proxyium proxy requests.
///
/// This service:
/// - Fetches proxy redirect URLs from Proxyium
/// - Handles the "Proxy is launching..." intermediate page
/// - Manages cookies across proxy requests
/// - Caches proxy URLs for performance
class ProxyService {
  /// Proxy configuration.
  final ProxyConfig config;

  /// Cookie jar for managing proxy cookies.
  final CookieJar cookieJar;

  /// Dio client for proxy requests.
  late final Dio _dio;

  /// Separate cookie jar for Proxyium service.
  final CookieJar _proxyiumCookieJar;

  /// Cache for proxy redirect URLs.
  final Map<String, _CacheEntry> _cache = {};

  /// Current country index for rotation.
  int _rotationIndex = 0;

  /// Logger callback.
  final void Function(String message)? onLog;

  ProxyService({
    required this.config,
    required this.cookieJar,
    CookieJar? proxyiumCookieJar,
    this.onLog,
  }) : _proxyiumCookieJar = proxyiumCookieJar ?? CookieJar() {
    _dio = _createDioClient();
  }

  Dio _createDioClient() {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
      sendTimeout: const Duration(seconds: 30),
      followRedirects: true,
      maxRedirects: 10,
      validateStatus: (status) => status != null && status < 500,
    ));

    // Add cookie manager for Proxyium cookies
    dio.interceptors.add(CookieManager(_proxyiumCookieJar));

    return dio;
  }

  void _log(String message) {
    onLog?.call('[ProxyService] $message');
  }

  /// Gets the current proxy country, considering rotation.
  String get currentCountry {
    if (config.autoRotateCountry && config.rotationCountries.isNotEmpty) {
      return config.rotationCountries[_rotationIndex % config.rotationCountries.length];
    }
    return config.proxyCountry;
  }

  /// Rotates to the next proxy country.
  void rotateCountry() {
    if (config.rotationCountries.isNotEmpty) {
      _rotationIndex = (_rotationIndex + 1) % config.rotationCountries.length;
      _log('Rotated to country: $currentCountry');
    }
  }

  /// Clears the proxy URL cache.
  void clearCache() {
    _cache.clear();
    _log('Cache cleared');
  }

  /// Gets proxy redirect URL for a target URL.
  ///
  /// This calls the Proxyium API and decodes the obfuscated redirect URL.
  Future<String> getProxyRedirectUrl(String targetUrl) async {
    // Check cache first
    if (config.enableCache) {
      final cached = _cache[targetUrl];
      if (cached != null && !cached.isExpired) {
        _log('Using cached proxy URL for: $targetUrl');
        return cached.proxyUrl;
      }
    }

    final country = currentCountry;
    _log('Getting proxy redirect URL for: $targetUrl (country: $country)');

    final uri = Uri.parse('https://cdn.proxyium.com/proxyrequest.php');

    final headers = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Origin': 'https://proxyium.com',
      'Referer': 'https://proxyium.com/',
      'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9',
      'Accept-Encoding': 'gzip, deflate, br',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache',
      'Sec-Ch-Ua': '"Not_A Brand";v="8", "Chromium";v="120", "Google Chrome";v="120"',
      'Sec-Ch-Ua-Mobile': '?0',
      'Sec-Ch-Ua-Platform': '"macOS"',
      'Sec-Fetch-Dest': 'document',
      'Sec-Fetch-Mode': 'navigate',
      'Sec-Fetch-Site': 'same-site',
      'Upgrade-Insecure-Requests': '1',
    };

    final body = {
      'type': '',
      'proxy_country': country,
      'url': targetUrl,
    };

    try {
      final response = await _dio.postUri(
        uri,
        data: body,
        options: Options(
          headers: headers,
          contentType: 'application/x-www-form-urlencoded',
        ),
      );

      if (response.statusCode != 200) {
        throw ProxyRequestException(
          message: 'Proxyium request failed',
          url: targetUrl,
          statusCode: response.statusCode,
          responseBody: response.data?.toString(),
        );
      }

      final html = response.data.toString();
      final proxyUrl = _extractRedirectUrl(html);

      if (proxyUrl == null) {
        throw ProxyRedirectException(
          message: 'Could not extract redirect URL from Proxyium response',
          url: targetUrl,
        );
      }

      // Cache the result
      if (config.enableCache) {
        _cache[targetUrl] = _CacheEntry(
          proxyUrl,
          DateTime.now().add(config.cacheTtl),
        );
      }

      _log('Got proxy redirect URL: $proxyUrl');
      return proxyUrl;
    } on DioException catch (e) {
      throw ProxyRequestException(
        message: 'Failed to get proxy redirect URL: ${e.message}',
        url: targetUrl,
        error: e,
        statusCode: e.response?.statusCode,
      );
    }
  }

  /// Extracts the redirect URL from Proxyium's obfuscated response.
  String? _extractRedirectUrl(String html) {
    // Extract base64 payload inside atob('...')
    final match = RegExp(r"atob\('([^']+)'\)").firstMatch(html);
    if (match == null) return null;

    final base64Payload = match.group(1)!;

    // Decode JS code
    final decodedJs = _decodeObfuscatedJs(base64Payload);

    // Extract redirect URL (location.href='...')
    final urlMatch = RegExp(r"location\.href\s*=\s*'([^']+)'").firstMatch(decodedJs);
    if (urlMatch == null) return null;

    return urlMatch.group(1);
  }

  /// Decodes Proxyium's obfuscated JS.
  String _decodeObfuscatedJs(String base64Input) {
    final hexString = utf8.decode(base64.decode(base64Input));

    final buffer = StringBuffer();
    for (int i = 0; i < hexString.length; i += 2) {
      final hex = hexString.substring(i, i + 2);
      buffer.writeCharCode(int.parse(hex, radix: 16));
    }

    return buffer.toString();
  }

  /// Fetches a URL through the proxy with retry logic for "Proxy is launching..." page.
  ///
  /// This method:
  /// 1. Gets the proxy redirect URL
  /// 2. Fetches the proxy URL
  /// 3. Polls until the real content is loaded (handles "Proxy is launching..." page)
  /// 4. Returns the final response
  Future<ProxyResult> fetch(
    String targetUrl, {
    Map<String, dynamic>? headers,
    String? method,
    dynamic data,
  }) async {
    if (!config.enabled) {
      throw ProxyRedirectException(
        message: 'Proxy is not enabled',
        url: targetUrl,
      );
    }

    _log('Fetching through proxy: $targetUrl');

    // Get proxy redirect URL
    final proxyUrl = await getProxyRedirectUrl(targetUrl);

    // Fetch through proxy with polling
    return _fetchWithPolling(proxyUrl, targetUrl, headers: headers, method: method, data: data);
  }

  /// Fetches the proxy URL with polling to handle "Proxy is launching..." page.
  Future<ProxyResult> _fetchWithPolling(
    String proxyUrl,
    String targetUrl, {
    Map<String, dynamic>? headers,
    String? method,
    dynamic data,
  }) async {
    final requestHeaders = <String, dynamic>{
      'User-Agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9',
      'Accept-Encoding': 'gzip, deflate, br',
      'Sec-Ch-Ua': '"Not_A Brand";v="8", "Chromium";v="120", "Google Chrome";v="120"',
      'Sec-Ch-Ua-Mobile': '?0',
      'Sec-Ch-Ua-Platform': '"macOS"',
      'Sec-Fetch-Dest': 'document',
      'Sec-Fetch-Mode': 'navigate',
      'Sec-Fetch-Site': 'none',
      'Sec-Fetch-User': '?1',
      'Upgrade-Insecure-Requests': '1',
      ...?headers,
    };

    int attempts = 0;
    final startTime = DateTime.now();

    while (attempts < config.maxPollAttempts) {
      // Check timeout
      if (DateTime.now().difference(startTime) > config.proxyInitTimeout) {
        throw ProxyTimeoutException(
          message: 'Proxy initialization timed out',
          url: targetUrl,
          attempts: attempts,
        );
      }

      _log('Polling proxy URL (attempt ${attempts + 1}/${config.maxPollAttempts})');

      try {
        final response = await _dio.request(
          proxyUrl,
          data: data,
          options: Options(
            method: method ?? 'GET',
            headers: requestHeaders,
            followRedirects: true,
            maxRedirects: 10,
            validateStatus: (status) => true,
          ),
        );

        final body = response.data?.toString() ?? '';
        final resolvedUrl = response.realUri.toString();

        // Check if this is still the "Proxy is launching..." page
        if (_isProxyLaunchingPage(body)) {
          _log('Proxy is still launching, waiting...');
          attempts++;
          await Future.delayed(config.pollInterval);
          continue;
        }

        // Check for proxy error pages
        if (_isProxyErrorPage(body)) {
          _log('Proxy error page detected');
          if (config.autoRotateCountry) {
            rotateCountry();
            // Clear cache for this URL and retry with new country
            _cache.remove(targetUrl);
            return fetch(targetUrl, headers: headers, method: method, data: data);
          }
          throw ProxyRequestException(
            message: 'Proxy returned an error page',
            url: targetUrl,
            statusCode: response.statusCode,
            responseBody: body,
          );
        }

        _log('Successfully fetched through proxy: $resolvedUrl');

        // Sync cookies from proxy response to main cookie jar
        await _syncCookies(response);

        return ProxyResult(
          resolvedUrl: resolvedUrl,
          body: body,
          statusCode: response.statusCode ?? 200,
          headers: response.headers.map,
        );
      } on DioException catch (e) {
        _log('Proxy request error: ${e.message}');
        if (attempts >= config.maxPollAttempts - 1) {
          throw ProxyRequestException(
            message: 'Proxy request failed: ${e.message}',
            url: targetUrl,
            error: e,
            statusCode: e.response?.statusCode,
          );
        }
        attempts++;
        await Future.delayed(config.pollInterval);
      }
    }

    throw ProxyTimeoutException(
      message: 'Max poll attempts reached',
      url: targetUrl,
      attempts: attempts,
    );
  }

  /// Checks if the response is a "Proxy is launching..." page.
  bool _isProxyLaunchingPage(String body) {
    final lowerBody = body.toLowerCase();
    return lowerBody.contains('proxy is launching') ||
        lowerBody.contains('please wait') ||
        lowerBody.contains('initializing proxy') ||
        lowerBody.contains('loading proxy') ||
        (lowerBody.contains('proxyium') && lowerBody.contains('loading'));
  }

  /// Checks if the response is a proxy error page.
  bool _isProxyErrorPage(String body) {
    final lowerBody = body.toLowerCase();
    return lowerBody.contains('proxy error') ||
        lowerBody.contains('failed to connect') ||
        lowerBody.contains('connection refused') ||
        lowerBody.contains('service unavailable') ||
        (lowerBody.contains('proxyium') && lowerBody.contains('error'));
  }

  /// Syncs cookies from proxy response to main cookie jar.
  Future<void> _syncCookies(Response response) async {
    try {
      final setCookieHeaders = response.headers['set-cookie'];
      if (setCookieHeaders != null && setCookieHeaders.isNotEmpty) {
        final uri = response.realUri;
        final cookies = <io.Cookie>[];

        for (final header in setCookieHeaders) {
          final cookie = _parseCookie(header, uri);
          if (cookie != null) {
            cookies.add(cookie);
          }
        }

        if (cookies.isNotEmpty) {
          await cookieJar.saveFromResponse(uri, cookies);
          _log('Synced ${cookies.length} cookies to main cookie jar');
        }
      }
    } catch (e) {
      _log('Error syncing cookies: $e');
    }
  }

  /// Parses a Set-Cookie header into a Cookie object.
  io.Cookie? _parseCookie(String header, Uri uri) {
    try {
      final parts = header.split(';');
      if (parts.isEmpty) return null;

      final nameValue = parts[0].split('=');
      if (nameValue.length < 2) return null;

      final name = nameValue[0].trim();
      final value = nameValue.sublist(1).join('=').trim();

      final cookie = io.Cookie(name, value);

      // Parse other attributes
      for (int i = 1; i < parts.length; i++) {
        final attrParts = parts[i].split('=');
        final attrName = attrParts[0].trim().toLowerCase();
        final attrValue = attrParts.length > 1 ? attrParts[1].trim() : '';

        switch (attrName) {
          case 'domain':
            cookie.domain = attrValue;
            break;
          case 'path':
            cookie.path = attrValue;
            break;
          case 'secure':
            cookie.secure = true;
            break;
          case 'httponly':
            cookie.httpOnly = true;
            break;
          case 'expires':
            try {
              cookie.expires = io.HttpDate.parse(attrValue);
            } catch (_) {}
            break;
          case 'max-age':
            try {
              final maxAge = int.parse(attrValue);
              cookie.expires = DateTime.now().add(Duration(seconds: maxAge));
            } catch (_) {}
            break;
        }
      }

      // Default domain to request host if not specified
      cookie.domain ??= uri.host;

      return cookie;
    } catch (e) {
      return null;
    }
  }

  /// Disposes of resources.
  void dispose() {
    _dio.close();
    clearCache();
  }
}
