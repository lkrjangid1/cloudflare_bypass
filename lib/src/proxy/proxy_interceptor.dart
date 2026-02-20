import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';

import 'proxy_config.dart';
import 'proxy_exception.dart';
import 'proxy_service.dart';

/// Dio interceptor that routes requests through Proxyium proxy when enabled.
///
/// This interceptor:
/// - Intercepts outgoing requests when proxy is enabled
/// - Routes them through Proxyium for anonymity/bypass
/// - Handles the proxy initialization delay
/// - Syncs cookies between proxy and main cookie jar
class ProxyInterceptor extends Interceptor {
  /// Proxy service for making proxy requests.
  final ProxyService proxyService;

  /// Proxy configuration.
  ProxyConfig _config;

  /// Logger callback.
  final void Function(String message)? onLog;

  /// URL patterns to exclude from proxying.
  final List<RegExp>? excludePatterns;

  /// URL patterns to include for proxying (if set, only these are proxied).
  final List<RegExp>? includePatterns;

  ProxyConfig get config => _config;

  ProxyInterceptor({
    required this.proxyService,
    required ProxyConfig config,
    this.onLog,
    this.excludePatterns,
    this.includePatterns,
  }) : _config = config;

  /// Creates a ProxyInterceptor with a new ProxyService.
  factory ProxyInterceptor.create({
    required ProxyConfig config,
    required CookieJar cookieJar,
    void Function(String message)? onLog,
    List<RegExp>? excludePatterns,
    List<RegExp>? includePatterns,
  }) {
    final service = ProxyService(
      config: config,
      cookieJar: cookieJar,
      onLog: onLog,
    );

    return ProxyInterceptor(
      proxyService: service,
      config: config,
      onLog: onLog,
      excludePatterns: excludePatterns,
      includePatterns: includePatterns,
    );
  }

  void _log(String message) {
    onLog?.call('[ProxyInterceptor] $message');
  }

  /// Checks if a URL should be proxied.
  bool shouldProxy(String url) {
    if (!_config.enabled) return false;

    // Check exclude patterns
    if (excludePatterns != null) {
      for (final pattern in excludePatterns!) {
        if (pattern.hasMatch(url)) {
          _log('URL excluded from proxy: $url');
          return false;
        }
      }
    }

    // Check include patterns
    if (includePatterns != null && includePatterns!.isNotEmpty) {
      for (final pattern in includePatterns!) {
        if (pattern.hasMatch(url)) {
          return true;
        }
      }
      _log('URL not in include patterns: $url');
      return false;
    }

    return true;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final url = options.uri.toString();

    if (!shouldProxy(url)) {
      handler.next(options);
      return;
    }

    _log('Proxying request: $url');

    try {
      final result = await proxyService.fetch(
        url,
        headers: options.headers,
        method: options.method,
        data: options.data,
      );

      // Create a response from the proxy result
      final response = Response(
        requestOptions: options,
        data: result.body,
        statusCode: result.statusCode,
        headers: Headers.fromMap(result.headers),
      );

      handler.resolve(response);
    } on ProxyException catch (e) {
      _log('Proxy error: ${e.message}');
      handler.reject(
        ProxyDioError(
          proxyException: e,
          requestOptions: options,
          error: e,
        ),
      );
    } catch (e) {
      _log('Unexpected proxy error: $e');
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.unknown,
          error: e,
          message: 'Proxy error: $e',
        ),
      );
    }
  }

  /// Updates the proxy configuration dynamically.
  void updateConfig(ProxyConfig newConfig) {
    _config = newConfig;
    _log('Proxy config updated: enabled=${newConfig.enabled}, country=${newConfig.proxyCountry}');
  }

  /// Enables or disables proxy mode.
  void setEnabled(bool enabled) {
    _config = _config.copyWith(enabled: enabled);
    _log('Proxy ${enabled ? 'enabled' : 'disabled'}');
  }

  /// Sets the proxy country.
  void setCountry(String country) {
    _config = _config.copyWith(proxyCountry: country);
    _log('Proxy country set to: $country');
  }

  /// Clears the proxy URL cache.
  void clearCache() {
    proxyService.clearCache();
  }

  /// Rotates to the next proxy country.
  void rotateCountry() {
    proxyService.rotateCountry();
  }

  /// Disposes of resources.
  void dispose() {
    proxyService.dispose();
  }
}

/// Extension on Dio to easily add proxy support.
extension DioProxyExtension on Dio {
  /// Adds proxy interceptor to this Dio instance.
  ProxyInterceptor addProxyInterceptor({
    required ProxyConfig config,
    required CookieJar cookieJar,
    void Function(String message)? onLog,
    List<RegExp>? excludePatterns,
    List<RegExp>? includePatterns,
  }) {
    final interceptor = ProxyInterceptor.create(
      config: config,
      cookieJar: cookieJar,
      onLog: onLog,
      excludePatterns: excludePatterns,
      includePatterns: includePatterns,
    );

    interceptors.add(interceptor);
    return interceptor;
  }
}
