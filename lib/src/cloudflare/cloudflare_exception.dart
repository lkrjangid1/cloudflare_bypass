import 'package:dio/dio.dart';

/// Base exception for CloudFlare-related errors.
abstract class CloudFlareException implements Exception {
  /// The URL that triggered the CloudFlare protection.
  final String url;

  /// The protection state (captcha or blocked).
  final int state;

  /// Optional source identifier for tracking which source triggered this.
  final String? source;

  /// The error message.
  final String message;

  const CloudFlareException({
    required this.url,
    required this.state,
    required this.message,
    this.source,
  });

  @override
  String toString() => 'CloudFlareException: $message (url: $url, state: $state)';
}

/// Exception thrown when CloudFlare captcha/challenge protection is detected.
///
/// This exception indicates that the user needs to solve a captcha to proceed.
/// The application should show a WebView to let the user complete the challenge.
class CloudFlareProtectedException extends CloudFlareException {
  /// The original request headers that can be used for retry.
  final Map<String, dynamic>? headers;

  /// The original Dio response.
  final Response? response;

  const CloudFlareProtectedException({
    required super.url,
    super.source,
    this.headers,
    this.response,
  }) : super(
          state: 1, // PROTECTION_CAPTCHA
          message: 'Protected by CloudFlare - captcha required',
        );

  @override
  String toString() =>
      'CloudFlareProtectedException: Captcha required for $url';
}

/// Exception thrown when CloudFlare has blocked the IP address.
///
/// This exception indicates that the IP is banned and cannot access the site.
/// The user may need to use a VPN or wait for the ban to be lifted.
class CloudFlareBlockedException extends CloudFlareException {
  /// The original Dio response.
  final Response? response;

  const CloudFlareBlockedException({
    required super.url,
    super.source,
    this.response,
  }) : super(
          state: 2, // PROTECTION_BLOCKED
          message: 'Blocked by CloudFlare',
        );

  @override
  String toString() => 'CloudFlareBlockedException: IP blocked for $url';
}

/// Exception thrown when the CloudFlare bypass operation failed.
class CloudFlareBypassFailedException extends CloudFlareException {
  /// The underlying error that caused the failure.
  final Object? error;

  const CloudFlareBypassFailedException({
    required super.url,
    super.source,
    this.error,
    String? message,
  }) : super(
          state: -1,
          message: message ?? 'Failed to bypass CloudFlare protection',
        );

  @override
  String toString() =>
      'CloudFlareBypassFailedException: $message (url: $url, error: $error)';
}

/// Exception thrown when the CloudFlare bypass operation timed out.
class CloudFlareTimeoutException extends CloudFlareException {
  /// The timeout duration that was exceeded.
  final Duration timeout;

  const CloudFlareTimeoutException({
    required super.url,
    required this.timeout,
    super.source,
  }) : super(
          state: -2,
          message: 'CloudFlare bypass timed out',
        );

  @override
  String toString() =>
      'CloudFlareTimeoutException: Bypass timed out after ${timeout.inSeconds}s for $url';
}

/// Exception thrown when a loop is detected during CloudFlare bypass.
///
/// This typically happens when the page keeps reloading without successfully
/// obtaining the cf_clearance cookie.
class CloudFlareLoopException extends CloudFlareException {
  /// The number of attempts made before detecting the loop.
  final int attempts;

  const CloudFlareLoopException({
    required super.url,
    required this.attempts,
    super.source,
  }) : super(
          state: -3,
          message: 'Loop detected during CloudFlare bypass',
        );

  @override
  String toString() =>
      'CloudFlareLoopException: Loop detected after $attempts attempts for $url';
}

/// Dio error type for CloudFlare exceptions.
///
/// This allows CloudFlare exceptions to be properly handled in the Dio
/// interceptor chain.
class CloudFlareDioError extends DioException {
  /// The CloudFlare exception that caused this error.
  final CloudFlareException cloudFlareException;

  CloudFlareDioError({
    required this.cloudFlareException,
    required super.requestOptions,
    super.response,
  }) : super(
          type: DioExceptionType.badResponse,
          error: cloudFlareException,
          message: cloudFlareException.message,
        );

  @override
  String toString() => cloudFlareException.toString();
}
