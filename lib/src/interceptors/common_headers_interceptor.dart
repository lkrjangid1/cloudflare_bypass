import 'dart:io';

import 'package:dio/dio.dart';

/// Dio interceptor that adds common browser-like headers to requests.
///
/// This helps avoid detection as a bot by mimicking real browser requests.
/// Headers include User-Agent, Accept, Accept-Language, etc.
///
/// Ported from Kotatsu-Redo's CommonHeadersInterceptor.kt
class CommonHeadersInterceptor extends Interceptor {
  /// The User-Agent string to use.
  final String userAgent;

  /// Additional headers to add to every request.
  final Map<String, String>? additionalHeaders;

  /// Whether to add Accept headers.
  final bool addAcceptHeaders;

  /// Whether to add Accept-Language header.
  final bool addAcceptLanguage;

  /// Whether to add Accept-Encoding header.
  final bool addAcceptEncoding;

  /// Whether to add Sec-Fetch headers (for HTTPS requests).
  final bool addSecFetchHeaders;

  /// Headers to filter/remove from requests.
  final Set<String>? blockedHeaders;

  CommonHeadersInterceptor({
    String? userAgent,
    this.additionalHeaders,
    this.addAcceptHeaders = true,
    this.addAcceptLanguage = true,
    this.addAcceptEncoding = true,
    this.addSecFetchHeaders = false,
    this.blockedHeaders,
  }) : userAgent = userAgent ?? _defaultUserAgent;

  /// Default Chrome user agent for Android.
  static const String _defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// Chrome desktop user agent.
  static const String chromeDesktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// Firefox desktop user agent.
  static const String firefoxDesktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:121.0) '
      'Gecko/20100101 Firefox/121.0';

  /// Safari iOS user agent.
  static const String safariIOSUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // Remove blocked headers first
    if (blockedHeaders != null) {
      for (final header in blockedHeaders!) {
        options.headers.remove(header);
        // Also try lowercase version
        options.headers.remove(header.toLowerCase());
      }
    }

    // Add User-Agent
    options.headers.putIfAbsent(HttpHeaders.userAgentHeader, () => userAgent);

    // Add Accept headers
    if (addAcceptHeaders) {
      options.headers.putIfAbsent(
        HttpHeaders.acceptHeader,
        () => 'text/html,application/xhtml+xml,application/xml;q=0.9,'
            'image/avif,image/webp,image/apng,*/*;q=0.8,'
            'application/signed-exchange;v=b3;q=0.7',
      );
    }

    // Add Accept-Language
    if (addAcceptLanguage) {
      options.headers.putIfAbsent(
        HttpHeaders.acceptLanguageHeader,
        () => 'en-US,en;q=0.9',
      );
    }

    // Add Accept-Encoding
    // Note: Brotli (br) is not included because Dio doesn't support it natively
    if (addAcceptEncoding) {
      options.headers.putIfAbsent(
        HttpHeaders.acceptEncodingHeader,
        () => 'gzip, deflate',
      );
    }

    // Add Sec-Fetch headers for HTTPS requests
    if (addSecFetchHeaders && options.uri.scheme == 'https') {
      options.headers.putIfAbsent('Sec-Fetch-Dest', () => 'document');
      options.headers.putIfAbsent('Sec-Fetch-Mode', () => 'navigate');
      options.headers.putIfAbsent('Sec-Fetch-Site', () => 'none');
      options.headers.putIfAbsent('Sec-Fetch-User', () => '?1');
    }

    // Add upgrade-insecure-requests
    options.headers.putIfAbsent('Upgrade-Insecure-Requests', () => '1');

    // Add any additional headers
    if (additionalHeaders != null) {
      for (final entry in additionalHeaders!.entries) {
        options.headers.putIfAbsent(entry.key, () => entry.value);
      }
    }

    handler.next(options);
  }
}

/// Headers commonly blocked by CloudFlare bypass implementations.
///
/// These headers can reveal that the request is from an app rather than
/// a browser, triggering CloudFlare protection.
class BlockedHeaders {
  BlockedHeaders._();

  /// Client hints headers that reveal browser/device info.
  static const Set<String> clientHints = {
    'sec-ch-ua',
    'sec-ch-ua-arch',
    'sec-ch-ua-bitness',
    'sec-ch-ua-full-version',
    'sec-ch-ua-full-version-list',
    'sec-ch-ua-mobile',
    'sec-ch-ua-model',
    'sec-ch-ua-platform',
    'sec-ch-ua-platform-version',
    'sec-ch-ua-wow64',
  };

  /// Headers that indicate XMLHttpRequest.
  static const Set<String> xmlHttpRequest = {
    'x-requested-with',
  };

  /// All commonly blocked headers.
  static const Set<String> all = {
    ...clientHints,
    ...xmlHttpRequest,
  };

  /// Headers to block for CloudFlare bypass.
  static const Set<String> forCloudFlareBypass = {
    'sec-ch-ua',
    'sec-ch-ua-full-version-list',
    'sec-ch-ua-mobile',
    'x-requested-with',
  };
}
