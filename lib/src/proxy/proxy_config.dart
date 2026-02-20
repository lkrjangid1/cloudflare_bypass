/// Configuration for Proxyium proxy service.
class ProxyConfig {
  /// Whether proxy mode is enabled.
  final bool enabled;

  /// Proxy country code (e.g., 'us', 'uk', 'de', 'fr').
  /// Available: us, uk, de, fr, nl, jp, au, ca, sg, in
  final String proxyCountry;

  /// Timeout for proxy initialization (waiting for "Proxy is launching..." to resolve).
  final Duration proxyInitTimeout;

  /// Interval between polling attempts while waiting for proxy to initialize.
  final Duration pollInterval;

  /// Maximum number of poll attempts before giving up.
  final int maxPollAttempts;

  /// Whether to cache proxy redirect URLs.
  final bool enableCache;

  /// Cache TTL for proxy redirect URLs.
  final Duration cacheTtl;

  /// Whether to automatically rotate proxy country on failure.
  final bool autoRotateCountry;

  /// List of countries to rotate through when autoRotateCountry is enabled.
  final List<String> rotationCountries;

  const ProxyConfig({
    this.enabled = false,
    this.proxyCountry = 'us',
    this.proxyInitTimeout = const Duration(seconds: 60),
    this.pollInterval = const Duration(seconds: 2),
    this.maxPollAttempts = 30,
    this.enableCache = true,
    this.cacheTtl = const Duration(minutes: 10),
    this.autoRotateCountry = false,
    this.rotationCountries = const ['us', 'uk', 'de', 'fr', 'nl'],
  });

  /// Creates a copy with modified fields.
  ProxyConfig copyWith({
    bool? enabled,
    String? proxyCountry,
    Duration? proxyInitTimeout,
    Duration? pollInterval,
    int? maxPollAttempts,
    bool? enableCache,
    Duration? cacheTtl,
    bool? autoRotateCountry,
    List<String>? rotationCountries,
  }) {
    return ProxyConfig(
      enabled: enabled ?? this.enabled,
      proxyCountry: proxyCountry ?? this.proxyCountry,
      proxyInitTimeout: proxyInitTimeout ?? this.proxyInitTimeout,
      pollInterval: pollInterval ?? this.pollInterval,
      maxPollAttempts: maxPollAttempts ?? this.maxPollAttempts,
      enableCache: enableCache ?? this.enableCache,
      cacheTtl: cacheTtl ?? this.cacheTtl,
      autoRotateCountry: autoRotateCountry ?? this.autoRotateCountry,
      rotationCountries: rotationCountries ?? this.rotationCountries,
    );
  }

  /// Available proxy countries.
  static const List<String> availableCountries = [
    'us', // United States
    'uk', // United Kingdom
    'de', // Germany
    'fr', // France
    'nl', // Netherlands
    'jp', // Japan
    'au', // Australia
    'ca', // Canada
    'sg', // Singapore
    'in', // India
  ];
}

/// Builder for creating ProxyConfig with a fluent API.
class ProxyConfigBuilder {
  bool _enabled = false;
  String _proxyCountry = 'us';
  Duration _proxyInitTimeout = const Duration(seconds: 60);
  Duration _pollInterval = const Duration(seconds: 2);
  int _maxPollAttempts = 30;
  bool _enableCache = true;
  Duration _cacheTtl = const Duration(minutes: 10);
  bool _autoRotateCountry = false;
  List<String> _rotationCountries = const ['us', 'uk', 'de', 'fr', 'nl'];

  ProxyConfigBuilder enabled(bool value) {
    _enabled = value;
    return this;
  }

  ProxyConfigBuilder proxyCountry(String value) {
    _proxyCountry = value;
    return this;
  }

  ProxyConfigBuilder proxyInitTimeout(Duration value) {
    _proxyInitTimeout = value;
    return this;
  }

  ProxyConfigBuilder pollInterval(Duration value) {
    _pollInterval = value;
    return this;
  }

  ProxyConfigBuilder maxPollAttempts(int value) {
    _maxPollAttempts = value;
    return this;
  }

  ProxyConfigBuilder enableCache(bool value) {
    _enableCache = value;
    return this;
  }

  ProxyConfigBuilder cacheTtl(Duration value) {
    _cacheTtl = value;
    return this;
  }

  ProxyConfigBuilder autoRotateCountry(bool value) {
    _autoRotateCountry = value;
    return this;
  }

  ProxyConfigBuilder rotationCountries(List<String> value) {
    _rotationCountries = value;
    return this;
  }

  ProxyConfig build() {
    return ProxyConfig(
      enabled: _enabled,
      proxyCountry: _proxyCountry,
      proxyInitTimeout: _proxyInitTimeout,
      pollInterval: _pollInterval,
      maxPollAttempts: _maxPollAttempts,
      enableCache: _enableCache,
      cacheTtl: _cacheTtl,
      autoRotateCountry: _autoRotateCountry,
      rotationCountries: _rotationCountries,
    );
  }
}
