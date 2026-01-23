import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';

/// Dio interceptor that handles rate limiting (HTTP 429) responses.
///
/// This interceptor:
/// - Parses Retry-After headers
/// - Implements exponential backoff
/// - Queues requests to prevent overwhelming servers
///
/// Ported from Kotatsu-Redo's RateLimitInterceptor.kt
class RateLimitInterceptor extends QueuedInterceptor {
  /// Maximum number of automatic retries.
  final int maxRetries;

  /// Base delay for exponential backoff (in milliseconds).
  final int baseDelayMs;

  /// Maximum delay between retries (in milliseconds).
  final int maxDelayMs;

  /// Minimum requests per period (for rate limiting).
  final int? requestsPerPeriod;

  /// Period duration for rate limiting.
  final Duration? periodDuration;

  /// Map of host to request timestamps for rate limiting.
  final Map<String, List<DateTime>> _requestTimestamps = {};

  /// Map of host to current retry count.
  final Map<String, int> _retryCounts = {};

  RateLimitInterceptor({
    this.maxRetries = 3,
    this.baseDelayMs = 1000,
    this.maxDelayMs = 30000,
    this.requestsPerPeriod,
    this.periodDuration,
  });

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final host = options.uri.host;

    // Apply rate limiting if configured
    if (requestsPerPeriod != null && periodDuration != null) {
      await _applyRateLimit(host);
    }

    handler.next(options);
  }

  Future<void> _applyRateLimit(String host) async {
    final now = DateTime.now();
    final timestamps = _requestTimestamps[host] ?? [];

    // Remove old timestamps outside the period
    final cutoff = now.subtract(periodDuration!);
    timestamps.removeWhere((t) => t.isBefore(cutoff));

    // Check if we're at the limit
    if (timestamps.length >= requestsPerPeriod!) {
      // Calculate wait time
      final oldestInPeriod = timestamps.first;
      final waitUntil = oldestInPeriod.add(periodDuration!);
      final waitDuration = waitUntil.difference(now);

      if (waitDuration.isNegative == false) {
        await Future.delayed(waitDuration);
      }
    }

    // Record this request
    timestamps.add(now);
    _requestTimestamps[host] = timestamps;
  }

  @override
  Future<void> onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    final host = response.requestOptions.uri.host;

    if (response.statusCode == HttpStatus.tooManyRequests) {
      final currentRetry = _retryCounts[host] ?? 0;

      if (currentRetry < maxRetries) {
        _retryCounts[host] = currentRetry + 1;

        final delay = _calculateDelay(response, currentRetry);
        await Future.delayed(delay);

        // Retry the request
        try {
          final dio = Dio();
          dio.options = response.requestOptions.toBaseOptions();
          final retryResponse = await dio.fetch(response.requestOptions);

          _retryCounts[host] = 0;
          handler.next(retryResponse);
        } catch (e) {
          _retryCounts[host] = 0;
          if (e is DioException) {
            handler.reject(e);
          } else {
            handler.reject(
              DioException(
                requestOptions: response.requestOptions,
                error: e,
                type: DioExceptionType.unknown,
              ),
            );
          }
        }
        return;
      }

      _retryCounts[host] = 0;
      handler.reject(
        RateLimitException(
          requestOptions: response.requestOptions,
          response: response,
          retryAfter: _parseRetryAfter(response),
        ),
      );
      return;
    }

    // Success - reset retry count
    _retryCounts[host] = 0;
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (err.response?.statusCode == HttpStatus.tooManyRequests) {
      final host = err.requestOptions.uri.host;
      final currentRetry = _retryCounts[host] ?? 0;

      if (currentRetry < maxRetries) {
        _retryCounts[host] = currentRetry + 1;

        final delay = _calculateDelay(err.response, currentRetry);
        await Future.delayed(delay);

        // Retry the request
        try {
          final dio = Dio();
          dio.options = err.requestOptions.toBaseOptions();
          final retryResponse = await dio.fetch(err.requestOptions);

          _retryCounts[host] = 0;
          handler.resolve(retryResponse);
        } catch (e) {
          _retryCounts[host] = 0;
          if (e is DioException) {
            handler.next(e);
          } else {
            handler.next(
              DioException(
                requestOptions: err.requestOptions,
                error: e,
                type: DioExceptionType.unknown,
              ),
            );
          }
        }
        return;
      }

      _retryCounts[host] = 0;
      handler.next(
        RateLimitException(
          requestOptions: err.requestOptions,
          response: err.response,
          retryAfter: _parseRetryAfter(err.response),
        ),
      );
      return;
    }

    handler.next(err);
  }

  Duration _calculateDelay(Response? response, int retryCount) {
    // Check for Retry-After header
    final retryAfter = _parseRetryAfter(response);
    if (retryAfter != null) {
      return retryAfter;
    }

    // Use exponential backoff
    final delayMs = min(
      baseDelayMs * pow(2, retryCount).toInt(),
      maxDelayMs,
    );

    // Add jitter (0-25% of delay)
    final jitter = Random().nextInt((delayMs * 0.25).toInt());
    return Duration(milliseconds: delayMs + jitter);
  }

  Duration? _parseRetryAfter(Response? response) {
    if (response == null) return null;

    final retryAfterHeader = response.headers.value('retry-after');
    if (retryAfterHeader == null) return null;

    // Try to parse as seconds
    final seconds = int.tryParse(retryAfterHeader);
    if (seconds != null) {
      return Duration(seconds: seconds);
    }

    // Try to parse as HTTP date
    try {
      final date = HttpDate.parse(retryAfterHeader);
      final now = DateTime.now().toUtc();
      if (date.isAfter(now)) {
        return date.difference(now);
      }
    } catch (_) {}

    return null;
  }

  /// Clears all rate limiting state.
  void clear() {
    _requestTimestamps.clear();
    _retryCounts.clear();
  }
}

/// Exception thrown when rate limit is exceeded and retries are exhausted.
class RateLimitException extends DioException {
  /// The suggested time to wait before retrying.
  final Duration? retryAfter;

  RateLimitException({
    required super.requestOptions,
    super.response,
    this.retryAfter,
  }) : super(
          type: DioExceptionType.badResponse,
          message: 'Rate limit exceeded',
        );

  @override
  String toString() {
    final retryStr = retryAfter != null
        ? ', retry after ${retryAfter!.inSeconds}s'
        : '';
    return 'RateLimitException: Rate limit exceeded for ${requestOptions.uri}$retryStr';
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
