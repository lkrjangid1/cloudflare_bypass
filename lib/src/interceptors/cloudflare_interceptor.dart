import 'package:dio/dio.dart';

import '../cloudflare/cloudflare_exception.dart';
import '../cloudflare/cloudflare_helper.dart';

/// Callback type for handling CloudFlare challenges.
///
/// The callback receives the protected URL and original request headers,
/// and should return true if the challenge was successfully solved.
typedef CloudFlareChallengeCallback = Future<bool> Function(
  String url,
  Map<String, dynamic> headers,
);

/// Dio interceptor that detects CloudFlare protection and triggers bypass.
///
/// This interceptor checks responses for CloudFlare protection status codes
/// and HTML patterns. When protection is detected, it either:
/// - Throws a [CloudFlareProtectedException] for external handling, or
/// - Invokes a callback to resolve the challenge automatically
///
/// Ported from Kotatsu-Redo's CloudFlareInterceptor.kt
class CloudFlareInterceptor extends QueuedInterceptor {
  /// Callback to invoke when CloudFlare protection is detected.
  final CloudFlareChallengeCallback? onCloudFlareChallenge;

  /// Optional source identifier for tracking.
  final String? source;

  /// Whether to automatically retry after successful bypass.
  final bool autoRetry;

  /// Maximum number of retry attempts.
  final int maxRetries;

  CloudFlareInterceptor({
    this.onCloudFlareChallenge,
    this.source,
    this.autoRetry = true,
    this.maxRetries = 1,
  });

  int _retryCount = 0;

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final protectionState = CloudFlareHelper.checkResponseForProtection(response);

    switch (protectionState) {
      case CloudFlareHelper.protectionBlocked:
        _retryCount = 0;
        handler.reject(
          CloudFlareDioError(
            cloudFlareException: CloudFlareBlockedException(
              url: response.requestOptions.uri.toString(),
              source: source,
              response: response,
            ),
            requestOptions: response.requestOptions,
            response: response,
          ),
        );
        return;

      case CloudFlareHelper.protectionCaptcha:
        _handleCaptchaProtection(response, handler);
        return;

      default:
        _retryCount = 0;
        handler.next(response);
    }
  }

  Future<void> _handleCaptchaProtection(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    final url = response.requestOptions.uri.toString();
    final headers = Map<String, dynamic>.from(response.requestOptions.headers);

    // If no callback is set, just throw the exception
    if (onCloudFlareChallenge == null) {
      _retryCount = 0;
      handler.reject(
        CloudFlareDioError(
          cloudFlareException: CloudFlareProtectedException(
            url: url,
            source: source,
            headers: headers,
            response: response,
          ),
          requestOptions: response.requestOptions,
          response: response,
        ),
      );
      return;
    }

    // Try to resolve the challenge
    try {
      final resolved = await onCloudFlareChallenge!(url, headers);

      if (resolved && autoRetry && _retryCount < maxRetries) {
        _retryCount++;
        // Retry the original request
        // The cookie should now be set in the cookie jar
        final dio = Dio();
        dio.options = response.requestOptions.toBaseOptions();

        final retryResponse = await dio.fetch(response.requestOptions);
        _retryCount = 0;
        handler.next(retryResponse);
      } else if (resolved) {
        // Challenge resolved but no auto-retry, let caller handle it
        _retryCount = 0;
        handler.reject(
          CloudFlareDioError(
            cloudFlareException: CloudFlareProtectedException(
              url: url,
              source: source,
              headers: headers,
              response: response,
            ),
            requestOptions: response.requestOptions,
            response: response,
          ),
        );
      } else {
        // Challenge not resolved
        _retryCount = 0;
        handler.reject(
          CloudFlareDioError(
            cloudFlareException: CloudFlareBypassFailedException(
              url: url,
              source: source,
            ),
            requestOptions: response.requestOptions,
            response: response,
          ),
        );
      }
    } catch (e) {
      _retryCount = 0;
      handler.reject(
        CloudFlareDioError(
          cloudFlareException: CloudFlareBypassFailedException(
            url: url,
            source: source,
            error: e,
          ),
          requestOptions: response.requestOptions,
          response: response,
        ),
      );
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    // Check if the error response contains CloudFlare protection
    if (err.response != null) {
      final protectionState =
          CloudFlareHelper.checkResponseForProtection(err.response!);

      if (protectionState != CloudFlareHelper.protectionNotDetected) {
        // Convert to appropriate CloudFlare exception
        final exception = protectionState == CloudFlareHelper.protectionBlocked
            ? CloudFlareBlockedException(
                url: err.requestOptions.uri.toString(),
                source: source,
                response: err.response,
              )
            : CloudFlareProtectedException(
                url: err.requestOptions.uri.toString(),
                source: source,
                headers: err.requestOptions.headers,
                response: err.response,
              );

        handler.reject(
          CloudFlareDioError(
            cloudFlareException: exception,
            requestOptions: err.requestOptions,
            response: err.response,
          ),
        );
        return;
      }
    }

    handler.next(err);
  }
}

extension on RequestOptions {
  BaseOptions toBaseOptions() {
    return BaseOptions(
      method: method,
      baseUrl: baseUrl,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      sendTimeout: sendTimeout,
      extra: extra,
      headers: headers,
      responseType: responseType,
      contentType: contentType,
      validateStatus: validateStatus,
      receiveDataWhenStatusError: receiveDataWhenStatusError,
      followRedirects: followRedirects,
      maxRedirects: maxRedirects,
      persistentConnection: persistentConnection,
      listFormat: listFormat,
    );
  }
}
