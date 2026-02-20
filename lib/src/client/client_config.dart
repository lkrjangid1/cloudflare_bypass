import 'package:dio/dio.dart';

import '../proxy/proxy_config.dart';

/// Configuration for the BypassHttpClient.
class ClientConfig {
  /// Base URL for all requests.
  final String? baseUrl;

  /// User agent string to use.
  final String userAgent;

  /// Connection timeout.
  final Duration connectTimeout;

  /// Receive timeout.
  final Duration receiveTimeout;

  /// Send timeout.
  final Duration sendTimeout;

  /// Additional headers to include in all requests.
  final Map<String, String>? headers;

  /// Whether to follow redirects.
  final bool followRedirects;

  /// Maximum number of redirects to follow.
  final int maxRedirects;

  /// Whether to enable logging.
  final bool enableLogging;

  /// Whether to enable rate limiting.
  final bool enableRateLimiting;

  /// Maximum retries for rate limit errors.
  final int rateLimitMaxRetries;

  /// Base delay for rate limit backoff (milliseconds).
  final int rateLimitBaseDelayMs;

  /// Whether to add common browser headers.
  final bool addCommonHeaders;

  /// Headers to block (for CloudFlare bypass).
  final Set<String>? blockedHeaders;

  /// Timeout for CloudFlare bypass operation.
  final Duration cloudFlareBypassTimeout;

  /// Whether to use intercept client for CloudFlare bypass.
  final bool useInterceptClient;

  /// Source identifier for tracking.
  final String? source;

  /// Proxy configuration for Proxyium proxy support.
  final ProxyConfig proxyConfig;

  const ClientConfig({
    this.baseUrl,
    this.userAgent = defaultUserAgent,
    this.connectTimeout = const Duration(seconds: 20),
    this.receiveTimeout = const Duration(seconds: 60),
    this.sendTimeout = const Duration(seconds: 20),
    this.headers,
    this.followRedirects = true,
    this.maxRedirects = 5,
    this.enableLogging = false,
    this.enableRateLimiting = true,
    this.rateLimitMaxRetries = 3,
    this.rateLimitBaseDelayMs = 1000,
    this.addCommonHeaders = true,
    this.blockedHeaders,
    this.cloudFlareBypassTimeout = const Duration(minutes: 2),
    this.useInterceptClient = false,
    this.source,
    this.proxyConfig = const ProxyConfig(),
  });

  /// Default Chrome mobile user agent.
  static const String defaultUserAgent =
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

  /// Creates Dio BaseOptions from this config.
  BaseOptions toBaseOptions() {
    return BaseOptions(
      baseUrl: baseUrl ?? '',
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      sendTimeout: sendTimeout,
      headers: headers,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
    );
  }

  /// Creates a copy with modified fields.
  ClientConfig copyWith({
    String? baseUrl,
    String? userAgent,
    Duration? connectTimeout,
    Duration? receiveTimeout,
    Duration? sendTimeout,
    Map<String, String>? headers,
    bool? followRedirects,
    int? maxRedirects,
    bool? enableLogging,
    bool? enableRateLimiting,
    int? rateLimitMaxRetries,
    int? rateLimitBaseDelayMs,
    bool? addCommonHeaders,
    Set<String>? blockedHeaders,
    Duration? cloudFlareBypassTimeout,
    bool? useInterceptClient,
    String? source,
    ProxyConfig? proxyConfig,
  }) {
    return ClientConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      userAgent: userAgent ?? this.userAgent,
      connectTimeout: connectTimeout ?? this.connectTimeout,
      receiveTimeout: receiveTimeout ?? this.receiveTimeout,
      sendTimeout: sendTimeout ?? this.sendTimeout,
      headers: headers ?? this.headers,
      followRedirects: followRedirects ?? this.followRedirects,
      maxRedirects: maxRedirects ?? this.maxRedirects,
      enableLogging: enableLogging ?? this.enableLogging,
      enableRateLimiting: enableRateLimiting ?? this.enableRateLimiting,
      rateLimitMaxRetries: rateLimitMaxRetries ?? this.rateLimitMaxRetries,
      rateLimitBaseDelayMs: rateLimitBaseDelayMs ?? this.rateLimitBaseDelayMs,
      addCommonHeaders: addCommonHeaders ?? this.addCommonHeaders,
      blockedHeaders: blockedHeaders ?? this.blockedHeaders,
      cloudFlareBypassTimeout: cloudFlareBypassTimeout ?? this.cloudFlareBypassTimeout,
      useInterceptClient: useInterceptClient ?? this.useInterceptClient,
      source: source ?? this.source,
      proxyConfig: proxyConfig ?? this.proxyConfig,
    );
  }
}

/// Builder for creating ClientConfig with a fluent API.
class ClientConfigBuilder {
  String? _baseUrl;
  String _userAgent = ClientConfig.defaultUserAgent;
  Duration _connectTimeout = const Duration(seconds: 20);
  Duration _receiveTimeout = const Duration(seconds: 60);
  Duration _sendTimeout = const Duration(seconds: 20);
  Map<String, String>? _headers;
  bool _followRedirects = true;
  int _maxRedirects = 5;
  bool _enableLogging = false;
  bool _enableRateLimiting = true;
  int _rateLimitMaxRetries = 3;
  int _rateLimitBaseDelayMs = 1000;
  bool _addCommonHeaders = true;
  Set<String>? _blockedHeaders;
  Duration _cloudFlareBypassTimeout = const Duration(minutes: 2);
  bool _useInterceptClient = false;
  String? _source;
  ProxyConfig _proxyConfig = const ProxyConfig();

  ClientConfigBuilder baseUrl(String url) {
    _baseUrl = url;
    return this;
  }

  ClientConfigBuilder userAgent(String ua) {
    _userAgent = ua;
    return this;
  }

  ClientConfigBuilder connectTimeout(Duration timeout) {
    _connectTimeout = timeout;
    return this;
  }

  ClientConfigBuilder receiveTimeout(Duration timeout) {
    _receiveTimeout = timeout;
    return this;
  }

  ClientConfigBuilder sendTimeout(Duration timeout) {
    _sendTimeout = timeout;
    return this;
  }

  ClientConfigBuilder headers(Map<String, String> headers) {
    _headers = headers;
    return this;
  }

  ClientConfigBuilder followRedirects(bool follow) {
    _followRedirects = follow;
    return this;
  }

  ClientConfigBuilder maxRedirects(int max) {
    _maxRedirects = max;
    return this;
  }

  ClientConfigBuilder enableLogging(bool enable) {
    _enableLogging = enable;
    return this;
  }

  ClientConfigBuilder enableRateLimiting(bool enable) {
    _enableRateLimiting = enable;
    return this;
  }

  ClientConfigBuilder rateLimitMaxRetries(int retries) {
    _rateLimitMaxRetries = retries;
    return this;
  }

  ClientConfigBuilder rateLimitBaseDelayMs(int delayMs) {
    _rateLimitBaseDelayMs = delayMs;
    return this;
  }

  ClientConfigBuilder addCommonHeaders(bool add) {
    _addCommonHeaders = add;
    return this;
  }

  ClientConfigBuilder blockedHeaders(Set<String> headers) {
    _blockedHeaders = headers;
    return this;
  }

  ClientConfigBuilder cloudFlareBypassTimeout(Duration timeout) {
    _cloudFlareBypassTimeout = timeout;
    return this;
  }

  ClientConfigBuilder useInterceptClient(bool use) {
    _useInterceptClient = use;
    return this;
  }

  ClientConfigBuilder source(String source) {
    _source = source;
    return this;
  }

  ClientConfigBuilder proxyConfig(ProxyConfig config) {
    _proxyConfig = config;
    return this;
  }

  /// Enables proxy mode with optional country.
  ClientConfigBuilder useProxy({bool enabled = true, String country = 'us'}) {
    _proxyConfig = _proxyConfig.copyWith(enabled: enabled, proxyCountry: country);
    return this;
  }

  ClientConfig build() {
    return ClientConfig(
      baseUrl: _baseUrl,
      userAgent: _userAgent,
      connectTimeout: _connectTimeout,
      receiveTimeout: _receiveTimeout,
      sendTimeout: _sendTimeout,
      headers: _headers,
      followRedirects: _followRedirects,
      maxRedirects: _maxRedirects,
      enableLogging: _enableLogging,
      enableRateLimiting: _enableRateLimiting,
      rateLimitMaxRetries: _rateLimitMaxRetries,
      rateLimitBaseDelayMs: _rateLimitBaseDelayMs,
      addCommonHeaders: _addCommonHeaders,
      blockedHeaders: _blockedHeaders,
      cloudFlareBypassTimeout: _cloudFlareBypassTimeout,
      useInterceptClient: _useInterceptClient,
      source: _source,
      proxyConfig: _proxyConfig,
    );
  }
}
