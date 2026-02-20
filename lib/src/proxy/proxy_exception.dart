import 'package:dio/dio.dart';

/// Base exception for proxy-related errors.
abstract class ProxyException implements Exception {
  /// Error message.
  final String message;

  /// The URL that was being proxied.
  final String? url;

  /// Underlying error if any.
  final Object? error;

  const ProxyException({
    required this.message,
    this.url,
    this.error,
  });

  @override
  String toString() => 'ProxyException: $message${url != null ? ' (URL: $url)' : ''}';
}

/// Exception thrown when proxy redirect URL cannot be obtained.
class ProxyRedirectException extends ProxyException {
  const ProxyRedirectException({
    required super.message,
    super.url,
    super.error,
  });

  @override
  String toString() => 'ProxyRedirectException: $message';
}

/// Exception thrown when proxy initialization times out.
class ProxyTimeoutException extends ProxyException {
  /// Number of poll attempts made.
  final int attempts;

  const ProxyTimeoutException({
    required super.message,
    super.url,
    this.attempts = 0,
  });

  @override
  String toString() => 'ProxyTimeoutException: $message (attempts: $attempts)';
}

/// Exception thrown when proxy request fails.
class ProxyRequestException extends ProxyException {
  /// HTTP status code if available.
  final int? statusCode;

  /// Response body if available.
  final String? responseBody;

  const ProxyRequestException({
    required super.message,
    super.url,
    super.error,
    this.statusCode,
    this.responseBody,
  });

  @override
  String toString() =>
      'ProxyRequestException: $message${statusCode != null ? ' (status: $statusCode)' : ''}';
}

/// Exception thrown when proxy country is not available.
class ProxyCountryException extends ProxyException {
  /// The requested country.
  final String country;

  const ProxyCountryException({
    required this.country,
    super.url,
  }) : super(message: 'Proxy country not available: $country');

  @override
  String toString() => 'ProxyCountryException: Country not available: $country';
}

/// DioException wrapper for proxy errors.
class ProxyDioError extends DioException {
  /// The underlying proxy exception.
  final ProxyException proxyException;

  ProxyDioError({
    required ProxyException proxyException,
    required RequestOptions requestOptions,
    Response? response,
    Object? error,
  })  : proxyException = proxyException,
        super(
          requestOptions: requestOptions,
          response: response,
          error: error,
          type: DioExceptionType.unknown,
          message: proxyException.message,
        );

  @override
  String toString() => 'ProxyDioError: ${proxyException.message}';
}
