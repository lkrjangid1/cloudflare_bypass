/// Represents an HTTP request that was intercepted from a WebView.
///
/// This model captures request details including URL, method, headers,
/// and optional body content.
class InterceptedRequest {
  /// The request URL.
  final String url;

  /// The HTTP method (GET, POST, etc.).
  final String method;

  /// The request headers.
  final Map<String, String> headers;

  /// The timestamp when the request was made.
  final DateTime timestamp;

  /// The request body (for POST/PUT requests).
  final String? body;

  /// Whether this is a main frame navigation request.
  final bool isMainFrame;

  /// The referrer URL if available.
  final String? referrer;

  const InterceptedRequest({
    required this.url,
    required this.method,
    required this.headers,
    required this.timestamp,
    this.body,
    this.isMainFrame = true,
    this.referrer,
  });

  /// The URI parsed from the URL.
  Uri get uri => Uri.parse(url);

  /// The host from the URL.
  String get host => uri.host;

  /// The path from the URL.
  String get path => uri.path;

  /// The query parameters from the URL.
  Map<String, String> get queryParameters => uri.queryParameters;

  /// Checks if the URL matches the given pattern.
  bool matchesPattern(RegExp pattern) => pattern.hasMatch(url);

  /// Checks if the URL contains the given substring.
  bool containsInUrl(String substring) =>
      url.toLowerCase().contains(substring.toLowerCase());

  /// Gets a header value (case-insensitive).
  String? getHeader(String name) {
    final lowerName = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerName) {
        return entry.value;
      }
    }
    return null;
  }

  /// Creates a copy with modified fields.
  InterceptedRequest copyWith({
    String? url,
    String? method,
    Map<String, String>? headers,
    DateTime? timestamp,
    String? body,
    bool? isMainFrame,
    String? referrer,
  }) {
    return InterceptedRequest(
      url: url ?? this.url,
      method: method ?? this.method,
      headers: headers ?? this.headers,
      timestamp: timestamp ?? this.timestamp,
      body: body ?? this.body,
      isMainFrame: isMainFrame ?? this.isMainFrame,
      referrer: referrer ?? this.referrer,
    );
  }

  /// Converts to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'url': url,
      'method': method,
      'headers': headers,
      'timestamp': timestamp.millisecondsSinceEpoch,
      if (body != null) 'body': body,
      'isMainFrame': isMainFrame,
      if (referrer != null) 'referrer': referrer,
    };
  }

  /// Creates an instance from a JSON map.
  factory InterceptedRequest.fromJson(Map<String, dynamic> json) {
    return InterceptedRequest(
      url: json['url'] as String,
      method: json['method'] as String,
      headers: Map<String, String>.from(json['headers'] as Map? ?? {}),
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int),
      body: json['body'] as String?,
      isMainFrame: json['isMainFrame'] as bool? ?? true,
      referrer: json['referrer'] as String?,
    );
  }

  @override
  String toString() {
    return 'InterceptedRequest($method $url at $timestamp)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is InterceptedRequest &&
        other.url == url &&
        other.method == method &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(url, method, timestamp);
}

/// Collection of intercepted requests with utility methods.
class InterceptedRequestCollection {
  final List<InterceptedRequest> requests;

  const InterceptedRequestCollection(this.requests);

  /// Number of requests in the collection.
  int get length => requests.length;

  /// Whether the collection is empty.
  bool get isEmpty => requests.isEmpty;

  /// Whether the collection is not empty.
  bool get isNotEmpty => requests.isNotEmpty;

  /// Gets the first request or null if empty.
  InterceptedRequest? get firstOrNull => isEmpty ? null : requests.first;

  /// Filters requests by URL pattern.
  InterceptedRequestCollection whereUrlMatches(RegExp pattern) {
    return InterceptedRequestCollection(
      requests.where((r) => r.matchesPattern(pattern)).toList(),
    );
  }

  /// Filters requests by method.
  InterceptedRequestCollection whereMethod(String method) {
    return InterceptedRequestCollection(
      requests.where((r) => r.method.toUpperCase() == method.toUpperCase()).toList(),
    );
  }

  /// Filters requests containing a URL substring.
  InterceptedRequestCollection whereUrlContains(String substring) {
    return InterceptedRequestCollection(
      requests.where((r) => r.containsInUrl(substring)).toList(),
    );
  }

  /// Gets only the URLs from the requests.
  List<String> get urls => requests.map((r) => r.url).toList();

  /// Gets the first URL or null if empty.
  String? get firstUrl => firstOrNull?.url;

  /// Converts to JSON.
  List<Map<String, dynamic>> toJson() {
    return requests.map((r) => r.toJson()).toList();
  }

  /// Creates from JSON.
  factory InterceptedRequestCollection.fromJson(List<dynamic> json) {
    return InterceptedRequestCollection(
      json.map((item) => InterceptedRequest.fromJson(item as Map<String, dynamic>)).toList(),
    );
  }
}
