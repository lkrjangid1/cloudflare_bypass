import 'dart:io' as io;

/// Result of a CloudFlare bypass operation.
class BypassResult {
  /// Whether the bypass was successful.
  final bool success;

  /// The URL that was bypassed.
  final String url;

  /// Error message if bypass failed.
  final String? error;

  /// The cf_clearance cookie value if obtained.
  final String? clearanceCookie;

  /// All cookies obtained during the bypass.
  final List<io.Cookie>? cookies;

  /// Time taken for the bypass operation.
  final Duration? duration;

  /// Number of attempts made.
  final int attempts;

  const BypassResult({
    required this.success,
    required this.url,
    this.error,
    this.clearanceCookie,
    this.cookies,
    this.duration,
    this.attempts = 1,
  });

  /// Creates a successful result.
  factory BypassResult.success({
    required String url,
    String? clearanceCookie,
    List<io.Cookie>? cookies,
    Duration? duration,
    int attempts = 1,
  }) {
    return BypassResult(
      success: true,
      url: url,
      clearanceCookie: clearanceCookie,
      cookies: cookies,
      duration: duration,
      attempts: attempts,
    );
  }

  /// Creates a failed result.
  factory BypassResult.failure({
    required String url,
    required String error,
    Duration? duration,
    int attempts = 1,
  }) {
    return BypassResult(
      success: false,
      url: url,
      error: error,
      duration: duration,
      attempts: attempts,
    );
  }

  /// Creates a cancelled result.
  factory BypassResult.cancelled({
    required String url,
    Duration? duration,
    int attempts = 0,
  }) {
    return BypassResult(
      success: false,
      url: url,
      error: 'Cancelled by user',
      duration: duration,
      attempts: attempts,
    );
  }

  /// Creates a timeout result.
  factory BypassResult.timeout({
    required String url,
    required Duration timeout,
    int attempts = 1,
  }) {
    return BypassResult(
      success: false,
      url: url,
      error: 'Bypass timed out after ${timeout.inSeconds} seconds',
      duration: timeout,
      attempts: attempts,
    );
  }

  /// Creates a blocked result.
  factory BypassResult.blocked({
    required String url,
    Duration? duration,
    int attempts = 1,
  }) {
    return BypassResult(
      success: false,
      url: url,
      error: 'IP address is blocked by CloudFlare',
      duration: duration,
      attempts: attempts,
    );
  }

  /// Whether the bypass was cancelled by the user.
  bool get isCancelled => error == 'Cancelled by user';

  /// Whether the bypass timed out.
  bool get isTimeout => error?.contains('timed out') ?? false;

  /// Whether the IP is blocked.
  bool get isBlocked => error?.contains('blocked') ?? false;

  /// Creates a copy with modified fields.
  BypassResult copyWith({
    bool? success,
    String? url,
    String? error,
    String? clearanceCookie,
    List<io.Cookie>? cookies,
    Duration? duration,
    int? attempts,
  }) {
    return BypassResult(
      success: success ?? this.success,
      url: url ?? this.url,
      error: error ?? this.error,
      clearanceCookie: clearanceCookie ?? this.clearanceCookie,
      cookies: cookies ?? this.cookies,
      duration: duration ?? this.duration,
      attempts: attempts ?? this.attempts,
    );
  }

  /// Converts to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return {
      'success': success,
      'url': url,
      if (error != null) 'error': error,
      if (clearanceCookie != null) 'clearanceCookie': clearanceCookie,
      if (cookies != null)
        'cookies': cookies!.map((c) => '${c.name}=${c.value}').toList(),
      if (duration != null) 'durationMs': duration!.inMilliseconds,
      'attempts': attempts,
    };
  }

  @override
  String toString() {
    if (success) {
      return 'BypassResult.success(url: $url, clearance: ${clearanceCookie != null})';
    } else {
      return 'BypassResult.failure(url: $url, error: $error)';
    }
  }
}

/// Status of the bypass operation.
enum BypassStatus {
  /// Bypass not started.
  idle,

  /// Bypass in progress.
  loading,

  /// Waiting for user to solve captcha.
  waitingForUser,

  /// Bypass completed successfully.
  success,

  /// Bypass failed.
  failed,

  /// Bypass cancelled by user.
  cancelled,

  /// Bypass timed out.
  timeout,

  /// IP is blocked.
  blocked,
}

/// Progress information for the bypass operation.
class BypassProgress {
  /// Current status.
  final BypassStatus status;

  /// Progress message.
  final String message;

  /// Current attempt number.
  final int attempt;

  /// Maximum attempts allowed.
  final int maxAttempts;

  /// Elapsed time.
  final Duration elapsed;

  /// Timeout duration.
  final Duration timeout;

  const BypassProgress({
    required this.status,
    required this.message,
    this.attempt = 1,
    this.maxAttempts = 3,
    this.elapsed = Duration.zero,
    this.timeout = const Duration(minutes: 2),
  });

  /// Progress as a fraction (0.0 to 1.0).
  double get progress {
    if (timeout.inMilliseconds == 0) return 0;
    return (elapsed.inMilliseconds / timeout.inMilliseconds).clamp(0.0, 1.0);
  }

  /// Whether the operation is complete (success or failure).
  bool get isComplete {
    return status == BypassStatus.success ||
        status == BypassStatus.failed ||
        status == BypassStatus.cancelled ||
        status == BypassStatus.timeout ||
        status == BypassStatus.blocked;
  }

  /// Whether the operation is in progress.
  bool get isInProgress {
    return status == BypassStatus.loading ||
        status == BypassStatus.waitingForUser;
  }

  /// Creates a copy with modified fields.
  BypassProgress copyWith({
    BypassStatus? status,
    String? message,
    int? attempt,
    int? maxAttempts,
    Duration? elapsed,
    Duration? timeout,
  }) {
    return BypassProgress(
      status: status ?? this.status,
      message: message ?? this.message,
      attempt: attempt ?? this.attempt,
      maxAttempts: maxAttempts ?? this.maxAttempts,
      elapsed: elapsed ?? this.elapsed,
      timeout: timeout ?? this.timeout,
    );
  }
}
