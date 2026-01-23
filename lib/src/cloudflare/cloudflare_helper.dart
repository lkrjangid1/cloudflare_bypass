import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;

/// Helper class for detecting CloudFlare protection and managing CF cookies.
///
/// Ported from Kotatsu-Redo's CloudFlareHelper.kt
class CloudFlareHelper {
  CloudFlareHelper._();

  /// No CloudFlare protection detected
  static const int protectionNotDetected = 0;

  /// CloudFlare captcha/challenge protection detected
  static const int protectionCaptcha = 1;

  /// CloudFlare has blocked the IP address
  static const int protectionBlocked = 2;

  /// The name of the CloudFlare clearance cookie
  static const String cfClearanceCookie = 'cf_clearance';

  /// Prefix for DDoS-Guard cookies
  static const String ddosGuardCookiePrefix = '__ddg';

  /// HTTP status code for Forbidden
  static const int httpForbidden = 403;

  /// HTTP status code for Service Unavailable
  static const int httpUnavailable = 503;

  /// Checks a Dio response for CloudFlare protection.
  ///
  /// Returns one of:
  /// - [protectionNotDetected] - No CF protection
  /// - [protectionCaptcha] - Challenge/captcha required
  /// - [protectionBlocked] - IP is blocked
  static int checkResponseForProtection(Response response) {
    final statusCode = response.statusCode;

    if (statusCode != httpForbidden && statusCode != httpUnavailable) {
      return protectionNotDetected;
    }

    // Try to parse the response body as HTML
    final String? body = _getResponseBody(response);
    if (body == null || body.isEmpty) {
      return protectionNotDetected;
    }

    try {
      final lowerBody = body.toLowerCase();
      if (lowerBody.contains('ddos-guard') ||
          lowerBody.contains('/.well-known/ddos-guard/') ||
          lowerBody.contains('check.ddos-guard.net')) {
        return protectionCaptcha;
      }

      final document = html_parser.parse(body);

      // Check for CloudFlare blocked page
      final blockedElement = document.querySelector(
        'h2[data-translate="blocked_why_headline"]',
      );
      if (blockedElement != null) {
        return protectionBlocked;
      }

      // Check for challenge/captcha page
      final challengeTitle = document.getElementById('challenge-error-title');
      final challengeText = document.getElementById('challenge-error-text');
      final challengeForm = document.getElementById('challenge-form');
      final turnstileWidget = document.querySelector('.cf-turnstile');

      if (challengeTitle != null ||
          challengeText != null ||
          challengeForm != null ||
          turnstileWidget != null) {
        return protectionCaptcha;
      }

      // Check for JavaScript challenge
      final jsChallenge = document.querySelector('noscript');
      if (jsChallenge != null &&
          body.contains('Just a moment') &&
          body.contains('Enable JavaScript')) {
        return protectionCaptcha;
      }

      // Check for Turnstile CAPTCHA
      if (body.contains('challenges.cloudflare.com') ||
          body.contains('cdn-cgi/challenge-platform')) {
        return protectionCaptcha;
      }

      return protectionNotDetected;
    } catch (_) {
      return protectionNotDetected;
    }
  }

  /// Extracts the response body as a string.
  static String? _getResponseBody(Response response) {
    final data = response.data;
    if (data == null) return null;

    if (data is String) {
      return data;
    } else if (data is List<int>) {
      return String.fromCharCodes(data);
    }

    return data.toString();
  }

  /// Checks if a cookie name belongs to CloudFlare.
  ///
  /// CloudFlare cookies typically start with:
  /// - `cf_`
  /// - `_cf`
  /// - `__cf`
  /// - Or are named `csrftoken`
  static bool isCloudFlareCookie(String name) {
    return name.startsWith('cf_') ||
        name.startsWith('_cf') ||
        name.startsWith('__cf') ||
        name == 'csrftoken';
  }

  /// Checks if a cookie name belongs to DDoS-Guard.
  static bool isDdosGuardCookie(String name) {
    return name.toLowerCase().startsWith(ddosGuardCookiePrefix);
  }

  /// Checks if a cookie name is used by challenge/bypass systems.
  static bool isBypassCookie(String name) {
    return isCloudFlareCookie(name) || isDdosGuardCookie(name);
  }

  /// Extracts the cf_clearance cookie value from a list of cookies.
  ///
  /// Returns null if the cookie is not found.
  static String? getClearanceCookie(List<Cookie> cookies) {
    for (final cookie in cookies) {
      if (cookie.name == cfClearanceCookie) {
        return cookie.value;
      }
    }
    return null;
  }

  /// Extracts the cf_clearance cookie value from a cookie string.
  ///
  /// The cookie string format is: `name1=value1; name2=value2; ...`
  static String? getClearanceFromCookieString(String? cookieString) {
    if (cookieString == null || cookieString.isEmpty) {
      return null;
    }

    final cookies = cookieString.split(';');
    for (final cookie in cookies) {
      final parts = cookie.trim().split('=');
      if (parts.length >= 2 && parts[0].trim() == cfClearanceCookie) {
        return parts.sublist(1).join('=').trim();
      }
    }
    return null;
  }

  /// Extracts a bypass marker from a cookie string.
  ///
  /// For CloudFlare this is the cf_clearance value. For DDoS-Guard this is a
  /// stable fingerprint of all __ddg* cookies.
  static String? getBypassCookieFromCookieString(String? cookieString) {
    final clearance = getClearanceFromCookieString(cookieString);
    if (clearance != null) {
      return '${cfClearanceCookie}=$clearance';
    }

    return _getDdosGuardFingerprint(cookieString);
  }

  static String? _getDdosGuardFingerprint(String? cookieString) {
    if (cookieString == null || cookieString.isEmpty) {
      return null;
    }

    final ddgPairs = <String>[];
    for (final cookie in cookieString.split(';')) {
      final trimmed = cookie.trim();
      if (trimmed.isEmpty) continue;

      final equalsIndex = trimmed.indexOf('=');
      if (equalsIndex <= 0) continue;

      final name = trimmed.substring(0, equalsIndex).trim();
      final value = trimmed.substring(equalsIndex + 1).trim();
      final lowerName = name.toLowerCase();

      if (lowerName.startsWith(ddosGuardCookiePrefix)) {
        ddgPairs.add('$lowerName=$value');
      }
    }

    if (ddgPairs.isEmpty) {
      return null;
    }

    ddgPairs.sort();
    return ddgPairs.join(';');
  }

  /// Parses a Set-Cookie header into a Cookie object.
  static Cookie? parseCookie(String setCookieHeader, Uri uri) {
    try {
      final parts = setCookieHeader.split(';');
      if (parts.isEmpty) return null;

      final nameValue = parts[0].split('=');
      if (nameValue.length < 2) return null;

      final name = nameValue[0].trim();
      final value = nameValue.sublist(1).join('=').trim();

      String? domain;
      String path = '/';
      bool secure = false;
      bool httpOnly = false;
      DateTime? expires;

      for (int i = 1; i < parts.length; i++) {
        final attr = parts[i].trim().toLowerCase();
        if (attr.startsWith('domain=')) {
          domain = attr.substring(7);
        } else if (attr.startsWith('path=')) {
          path = attr.substring(5);
        } else if (attr == 'secure') {
          secure = true;
        } else if (attr == 'httponly') {
          httpOnly = true;
        } else if (attr.startsWith('expires=')) {
          try {
            expires = _parseExpiresDate(attr.substring(8));
          } catch (_) {}
        } else if (attr.startsWith('max-age=')) {
          try {
            final maxAge = int.parse(attr.substring(8));
            expires = DateTime.now().add(Duration(seconds: maxAge));
          } catch (_) {}
        }
      }

      return Cookie(
        name: name,
        value: value,
        domain: domain ?? uri.host,
        path: path,
        secure: secure,
        httpOnly: httpOnly,
        expires: expires,
      );
    } catch (_) {
      return null;
    }
  }

  static DateTime? _parseExpiresDate(String dateStr) {
    // Common HTTP date formats
    final formats = [
      // RFC 1123
      RegExp(
          r'(\w+),\s+(\d+)\s+(\w+)\s+(\d+)\s+(\d+):(\d+):(\d+)\s+(\w+)'),
      // RFC 850
      RegExp(r'(\w+),\s+(\d+)-(\w+)-(\d+)\s+(\d+):(\d+):(\d+)\s+(\w+)'),
    ];

    for (final format in formats) {
      final match = format.firstMatch(dateStr);
      if (match != null) {
        try {
          return DateTime.tryParse(dateStr);
        } catch (_) {}
      }
    }

    return DateTime.tryParse(dateStr);
  }
}

/// Represents an HTTP cookie.
class Cookie {
  final String name;
  final String value;
  final String domain;
  final String path;
  final bool secure;
  final bool httpOnly;
  final DateTime? expires;

  const Cookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
    this.secure = false,
    this.httpOnly = false,
    this.expires,
  });

  /// Returns true if this cookie has expired.
  bool get isExpired {
    if (expires == null) return false;
    return DateTime.now().isAfter(expires!);
  }

  /// Returns true if this cookie matches the given URL.
  bool matchesUrl(Uri url) {
    // Check domain
    if (!url.host.endsWith(domain.startsWith('.') ? domain : '.$domain') &&
        url.host != domain &&
        url.host != domain.replaceFirst('.', '')) {
      return false;
    }

    // Check path
    if (!url.path.startsWith(path)) {
      return false;
    }

    // Check secure
    if (secure && url.scheme != 'https') {
      return false;
    }

    return true;
  }

  /// Converts to a cookie string for the Cookie header.
  String toCookieString() => '$name=$value';

  /// Converts to a Set-Cookie header value.
  String toSetCookieString() {
    final buffer = StringBuffer('$name=$value');

    buffer.write('; Domain=$domain');
    buffer.write('; Path=$path');

    if (secure) {
      buffer.write('; Secure');
    }

    if (httpOnly) {
      buffer.write('; HttpOnly');
    }

    if (expires != null) {
      buffer.write('; Expires=${expires!.toUtc().toIso8601String()}');
    }

    return buffer.toString();
  }

  @override
  String toString() => 'Cookie($name=$value, domain=$domain, path=$path)';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Cookie &&
        other.name == name &&
        other.domain == domain &&
        other.path == path;
  }

  @override
  int get hashCode => Object.hash(name, domain, path);

  Cookie copyWith({
    String? name,
    String? value,
    String? domain,
    String? path,
    bool? secure,
    bool? httpOnly,
    DateTime? expires,
  }) {
    return Cookie(
      name: name ?? this.name,
      value: value ?? this.value,
      domain: domain ?? this.domain,
      path: path ?? this.path,
      secure: secure ?? this.secure,
      httpOnly: httpOnly ?? this.httpOnly,
      expires: expires ?? this.expires,
    );
  }
}
