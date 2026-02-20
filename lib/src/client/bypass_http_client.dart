import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/widgets.dart';

import '../cloudflare/cloudflare_webview.dart';
import '../cookies/persistent_cookie_jar.dart';
import '../interceptors/cloudflare_interceptor.dart';
import '../interceptors/common_headers_interceptor.dart';
import '../interceptors/rate_limit_interceptor.dart';
import '../proxy/proxy_interceptor.dart';
import '../proxy/proxy_service.dart' show ProxyResult, ProxyService;
import 'client_config.dart';

/// Callback for handling CloudFlare challenges.
///
/// This callback is invoked when a CloudFlare challenge is detected.
/// It should show the CloudFlareWebView and return the result.
typedef CloudFlareChallengeHandler = Future<bool> Function(
  BuildContext context,
  String url,
  Map<String, dynamic> headers,
);

/// HTTP client with built-in CloudFlare bypass support.
///
/// This client wraps Dio and adds:
/// - Automatic CloudFlare detection and bypass
/// - Cookie management with persistence
/// - Rate limiting with exponential backoff
/// - Common browser headers
///
/// Example:
/// ```dart
/// final client = await BypassHttpClient.create(
///   config: ClientConfig(
///     baseUrl: 'https://example.com',
///   ),
/// );
///
/// // Make requests with automatic CloudFlare handling
/// final response = await client.get('/api/data');
/// ```
class BypassHttpClient {
  /// The underlying Dio instance.
  final Dio dio;

  /// The cookie jar for managing cookies.
  final CookieJar cookieJar;

  /// The client configuration.
  final ClientConfig config;

  /// Handler for CloudFlare challenges.
  CloudFlareChallengeHandler? onCloudFlareChallenge;

  /// Current build context for showing bypass UI.
  BuildContext? _context;

  /// Proxy interceptor for routing requests through Proxyium.
  final ProxyInterceptor? _proxyInterceptor;

  /// Proxy service for direct proxy access.
  final ProxyService? _proxyService;

  BypassHttpClient._({
    required this.dio,
    required this.cookieJar,
    required this.config,
    this.onCloudFlareChallenge,
    ProxyInterceptor? proxyInterceptor,
    ProxyService? proxyService,
  })  : _proxyInterceptor = proxyInterceptor,
        _proxyService = proxyService;

  /// Creates a new BypassHttpClient with default configuration.
  static Future<BypassHttpClient> create({
    ClientConfig config = const ClientConfig(),
    CookieJar? cookieJar,
    CloudFlareChallengeHandler? onCloudFlareChallenge,
  }) async {
    // Create or use provided cookie jar
    final jar = cookieJar ?? await PersistentCookieJar.create();

    // Create Dio instance
    final dio = Dio(config.toBaseOptions());

    // Create proxy service and interceptor if proxy is configured
    ProxyService? proxyService;
    ProxyInterceptor? proxyInterceptor;

    if (config.proxyConfig.enabled) {
      proxyService = ProxyService(
        config: config.proxyConfig,
        cookieJar: jar,
        onLog: config.enableLogging ? (msg) => print(msg) : null,
      );
      proxyInterceptor = ProxyInterceptor(
        proxyService: proxyService,
        config: config.proxyConfig,
        onLog: config.enableLogging ? (msg) => print(msg) : null,
      );
    }

    // Create the client first so we can reference it in interceptors
    final client = BypassHttpClient._(
      dio: dio,
      cookieJar: jar,
      config: config,
      onCloudFlareChallenge: onCloudFlareChallenge,
      proxyInterceptor: proxyInterceptor,
      proxyService: proxyService,
    );

    // Add interceptors in order
    client._setupInterceptors();

    return client;
  }

  /// Creates a simple in-memory client without persistence.
  static BypassHttpClient createSimple({
    ClientConfig config = const ClientConfig(),
    CloudFlareChallengeHandler? onCloudFlareChallenge,
  }) {
    final jar = CookieJar();
    final dio = Dio(config.toBaseOptions());

    // Create proxy service and interceptor if proxy is configured
    ProxyService? proxyService;
    ProxyInterceptor? proxyInterceptor;

    if (config.proxyConfig.enabled) {
      proxyService = ProxyService(
        config: config.proxyConfig,
        cookieJar: jar,
        onLog: config.enableLogging ? (msg) => print(msg) : null,
      );
      proxyInterceptor = ProxyInterceptor(
        proxyService: proxyService,
        config: config.proxyConfig,
        onLog: config.enableLogging ? (msg) => print(msg) : null,
      );
    }

    final client = BypassHttpClient._(
      dio: dio,
      cookieJar: jar,
      config: config,
      onCloudFlareChallenge: onCloudFlareChallenge,
      proxyInterceptor: proxyInterceptor,
      proxyService: proxyService,
    );

    client._setupInterceptors();

    return client;
  }

  void _setupInterceptors() {
    // 0. Proxy interceptor (first, to route requests through proxy)
    if (_proxyInterceptor != null) {
      dio.interceptors.add(_proxyInterceptor!);
    }

    // 1. Common headers interceptor
    if (config.addCommonHeaders) {
      dio.interceptors.add(
        CommonHeadersInterceptor(
          userAgent: config.userAgent,
          additionalHeaders: config.headers,
          blockedHeaders: config.blockedHeaders,
        ),
      );
    }

    // 2. Cookie manager
    dio.interceptors.add(CookieManager(cookieJar));

    // 3. Rate limit interceptor
    if (config.enableRateLimiting) {
      dio.interceptors.add(
        RateLimitInterceptor(
          maxRetries: config.rateLimitMaxRetries,
          baseDelayMs: config.rateLimitBaseDelayMs,
        ),
      );
    }

    // 4. CloudFlare interceptor
    dio.interceptors.add(
      CloudFlareInterceptor(
        source: config.source,
        onCloudFlareChallenge: _handleCloudFlareChallenge,
        autoRetry: true,
      ),
    );

    // 5. Logging interceptor
    if (config.enableLogging) {
      dio.interceptors.add(
        LogInterceptor(
          requestBody: true,
          responseBody: true,
        ),
      );
    }
  }

  Future<bool> _handleCloudFlareChallenge(
    String url,
    Map<String, dynamic> headers,
  ) async {
    // Try custom handler first
    if (onCloudFlareChallenge != null && _context != null) {
      return onCloudFlareChallenge!(_context!, url, headers);
    }

    // If we have a context, use the default handler
    if (_context != null) {
      return _showDefaultBypass(url, headers);
    }

    // No context, can't show UI
    return false;
  }

  Future<bool> _showDefaultBypass(
    String url,
    Map<String, dynamic> headers,
  ) async {
    if (_context == null) return false;

    final result = await CloudFlareWebView.show(
      _context!,
      url: url,
      cookieJar: cookieJar,
      headers: headers,
      useInterceptClient: config.useInterceptClient,
      blockedHeaders: config.blockedHeaders,
      timeout: config.cloudFlareBypassTimeout,
    );

    return result.success;
  }

  /// Sets the current build context for showing bypass UI.
  ///
  /// This should be called from a widget's build method or similar
  /// to provide a context for showing the CloudFlare bypass page.
  void setContext(BuildContext context) {
    _context = context;
  }

  /// Clears the current build context.
  void clearContext() {
    _context = null;
  }

  // Convenience methods wrapping Dio

  /// Sends a GET request.
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) {
    return dio.get<T>(
      path,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// Sends a POST request.
  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) {
    return dio.post<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// Sends a PUT request.
  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) {
    return dio.put<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// Sends a DELETE request.
  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return dio.delete<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
    );
  }

  /// Sends a PATCH request.
  Future<Response<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) {
    return dio.patch<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// Sends a HEAD request.
  Future<Response<T>> head<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return dio.head<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
      cancelToken: cancelToken,
    );
  }

  /// Sends a request with custom options.
  Future<Response<T>> request<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) {
    return dio.request<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: options,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );
  }

  /// Downloads a file.
  Future<Response> download(
    String urlPath,
    dynamic savePath, {
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    bool deleteOnError = true,
    String lengthHeader = Headers.contentLengthHeader,
    dynamic data,
    Options? options,
  }) {
    return dio.download(
      urlPath,
      savePath,
      onReceiveProgress: onReceiveProgress,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      deleteOnError: deleteOnError,
      lengthHeader: lengthHeader,
      data: data,
      options: options,
    );
  }

  /// Fetches a request with full control.
  Future<Response<T>> fetch<T>(RequestOptions requestOptions) {
    return dio.fetch<T>(requestOptions);
  }

  // Proxy management methods

  /// Returns true if proxy is currently enabled.
  bool get isProxyEnabled => _proxyInterceptor?.config.enabled ?? false;

  /// Gets the current proxy country.
  String? get proxyCountry => _proxyInterceptor?.config.proxyCountry;

  /// Enables or disables proxy mode at runtime.
  void setProxyEnabled(bool enabled) {
    _proxyInterceptor?.setEnabled(enabled);
  }

  /// Sets the proxy country at runtime.
  void setProxyCountry(String country) {
    _proxyInterceptor?.setCountry(country);
  }

  /// Rotates to the next proxy country (if auto-rotation is configured).
  void rotateProxyCountry() {
    _proxyInterceptor?.rotateCountry();
  }

  /// Clears the proxy URL cache.
  void clearProxyCache() {
    _proxyInterceptor?.clearCache();
  }

  /// Gets a URL through proxy directly (bypasses interceptor chain).
  /// Useful when you want to proxy a specific request without affecting others.
  Future<ProxyResult?> fetchThroughProxy(
    String url, {
    Map<String, dynamic>? headers,
    String? method,
    dynamic data,
  }) async {
    if (_proxyService == null) return null;
    return _proxyService!.fetch(url, headers: headers, method: method, data: data);
  }

  // Cookie management methods

  /// Gets cookies for a URL.
  Future<List<dynamic>> getCookies(Uri uri) {
    return cookieJar.loadForRequest(uri);
  }

  /// Clears all cookies.
  Future<void> clearCookies() {
    return cookieJar.deleteAll();
  }

  /// Clears cookies for a specific URL.
  Future<void> clearCookiesForUrl(Uri uri) {
    return cookieJar.delete(uri);
  }

  /// Closes the client and releases resources.
  void close({bool force = false}) {
    _proxyInterceptor?.dispose();
    dio.close(force: force);
  }
}

/// Extension to make it easier to use BypassHttpClient with widgets.
extension BypassHttpClientWidgetExtension on BypassHttpClient {
  /// Creates a widget that provides the context to the client.
  Widget withContext({required Widget child}) {
    return _BypassHttpClientProvider(
      client: this,
      child: child,
    );
  }
}

class _BypassHttpClientProvider extends StatefulWidget {
  final BypassHttpClient client;
  final Widget child;

  const _BypassHttpClientProvider({
    required this.client,
    required this.child,
  });

  @override
  State<_BypassHttpClientProvider> createState() =>
      _BypassHttpClientProviderState();
}

class _BypassHttpClientProviderState extends State<_BypassHttpClientProvider> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.client.setContext(context);
  }

  @override
  void dispose() {
    widget.client.clearContext();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// Mixin for StatefulWidget that provides context to BypassHttpClient.
mixin BypassHttpClientMixin<T extends StatefulWidget> on State<T> {
  BypassHttpClient? _httpClient;

  /// Gets the HTTP client, creating it if necessary.
  BypassHttpClient get httpClient {
    if (_httpClient == null) {
      throw StateError('HTTP client not initialized. Call initHttpClient first.');
    }
    return _httpClient!;
  }

  /// Initializes the HTTP client with context.
  void initHttpClient(BypassHttpClient client) {
    _httpClient = client;
    _httpClient!.setContext(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _httpClient?.setContext(context);
  }

  @override
  void dispose() {
    _httpClient?.clearContext();
    super.dispose();
  }
}
