import 'package:cloudflare_bypass/cloudflare_bypass.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CloudFlareHelper', () {
    test('detects CloudFlare captcha protection', () {
      final response = Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 403,
        data: '''
          <!DOCTYPE html>
          <html>
          <head><title>Just a moment...</title></head>
          <body>
            <div id="challenge-error-title">Challenge required</div>
          </body>
          </html>
        ''',
      );

      final result = CloudFlareHelper.checkResponseForProtection(response);
      expect(result, CloudFlareHelper.protectionCaptcha);
    });

    test('detects CloudFlare blocked protection', () {
      final response = Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 403,
        data: '''
          <!DOCTYPE html>
          <html>
          <body>
            <h2 data-translate="blocked_why_headline">Blocked</h2>
          </body>
          </html>
        ''',
      );

      final result = CloudFlareHelper.checkResponseForProtection(response);
      expect(result, CloudFlareHelper.protectionBlocked);
    });

    test('returns not detected for normal response', () {
      final response = Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: '<html><body>Hello World</body></html>',
      );

      final result = CloudFlareHelper.checkResponseForProtection(response);
      expect(result, CloudFlareHelper.protectionNotDetected);
    });

    test('returns not detected for 403 without CF markers', () {
      final response = Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 403,
        data: '<html><body>Forbidden</body></html>',
      );

      final result = CloudFlareHelper.checkResponseForProtection(response);
      expect(result, CloudFlareHelper.protectionNotDetected);
    });

    test('detects CloudFlare cookies correctly', () {
      expect(CloudFlareHelper.isCloudFlareCookie('cf_clearance'), isTrue);
      expect(CloudFlareHelper.isCloudFlareCookie('cf_chl_2'), isTrue);
      expect(CloudFlareHelper.isCloudFlareCookie('_cf_bm'), isTrue);
      expect(CloudFlareHelper.isCloudFlareCookie('__cf_bm'), isTrue);
      expect(CloudFlareHelper.isCloudFlareCookie('csrftoken'), isTrue);
      expect(CloudFlareHelper.isCloudFlareCookie('session_id'), isFalse);
      expect(CloudFlareHelper.isCloudFlareCookie('PHPSESSID'), isFalse);
    });

    test('extracts clearance from cookie string', () {
      const cookieString =
          'session=abc123; cf_clearance=abcdef12345; other=value';
      final clearance =
          CloudFlareHelper.getClearanceFromCookieString(cookieString);
      expect(clearance, 'abcdef12345');
    });

    test('returns null when no clearance cookie', () {
      const cookieString = 'session=abc123; other=value';
      final clearance =
          CloudFlareHelper.getClearanceFromCookieString(cookieString);
      expect(clearance, isNull);
    });
  });

  group('Cookie', () {
    test('creates cookie correctly', () {
      const cookie = Cookie(
        name: 'test',
        value: 'value',
        domain: 'example.com',
        path: '/',
        secure: true,
        httpOnly: true,
      );

      expect(cookie.name, 'test');
      expect(cookie.value, 'value');
      expect(cookie.domain, 'example.com');
      expect(cookie.path, '/');
      expect(cookie.secure, isTrue);
      expect(cookie.httpOnly, isTrue);
    });

    test('detects expired cookies', () {
      final expiredCookie = Cookie(
        name: 'test',
        value: 'value',
        domain: 'example.com',
        expires: DateTime.now().subtract(const Duration(days: 1)),
      );

      final validCookie = Cookie(
        name: 'test',
        value: 'value',
        domain: 'example.com',
        expires: DateTime.now().add(const Duration(days: 1)),
      );

      expect(expiredCookie.isExpired, isTrue);
      expect(validCookie.isExpired, isFalse);
    });

    test('generates cookie string correctly', () {
      const cookie = Cookie(
        name: 'test',
        value: 'value',
        domain: 'example.com',
      );

      expect(cookie.toCookieString(), 'test=value');
    });
  });

  group('CloudFlareException', () {
    test('CloudFlareProtectedException has correct properties', () {
      const exception = CloudFlareProtectedException(
        url: 'https://example.com',
        source: 'test',
      );

      expect(exception.url, 'https://example.com');
      expect(exception.source, 'test');
      expect(exception.state, 1);
      expect(exception.message, contains('captcha'));
    });

    test('CloudFlareBlockedException has correct properties', () {
      const exception = CloudFlareBlockedException(
        url: 'https://example.com',
        source: 'test',
      );

      expect(exception.url, 'https://example.com');
      expect(exception.source, 'test');
      expect(exception.state, 2);
      expect(exception.message, contains('Blocked'));
    });
  });

  group('ClientConfig', () {
    test('creates with defaults', () {
      const config = ClientConfig();

      expect(config.connectTimeout, const Duration(seconds: 20));
      expect(config.receiveTimeout, const Duration(seconds: 60));
      expect(config.sendTimeout, const Duration(seconds: 20));
      expect(config.followRedirects, isTrue);
      expect(config.maxRedirects, 5);
      expect(config.enableLogging, isFalse);
      expect(config.enableRateLimiting, isTrue);
      expect(config.addCommonHeaders, isTrue);
    });

    test('copyWith creates modified copy', () {
      const original = ClientConfig(
        baseUrl: 'https://example.com',
        enableLogging: false,
      );

      final modified = original.copyWith(
        baseUrl: 'https://other.com',
        enableLogging: true,
      );

      expect(modified.baseUrl, 'https://other.com');
      expect(modified.enableLogging, isTrue);
      expect(modified.connectTimeout, original.connectTimeout);
    });

    test('builder creates config correctly', () {
      final config = ClientConfigBuilder()
          .baseUrl('https://example.com')
          .userAgent('TestAgent/1.0')
          .enableLogging(true)
          .build();

      expect(config.baseUrl, 'https://example.com');
      expect(config.userAgent, 'TestAgent/1.0');
      expect(config.enableLogging, isTrue);
    });
  });

  group('InterceptedRequest', () {
    test('creates correctly', () {
      final request = InterceptedRequest(
        url: 'https://example.com/api/data',
        method: 'GET',
        headers: {'Accept': 'application/json'},
        timestamp: DateTime(2024, 1, 1),
      );

      expect(request.url, 'https://example.com/api/data');
      expect(request.method, 'GET');
      expect(request.host, 'example.com');
      expect(request.path, '/api/data');
    });

    test('matchesPattern works correctly', () {
      final request = InterceptedRequest(
        url: 'https://example.com/api/v1/users',
        method: 'GET',
        headers: {},
        timestamp: DateTime.now(),
      );

      expect(request.matchesPattern(RegExp(r'/api/v\d+/')), isTrue);
      expect(request.matchesPattern(RegExp(r'/other/')), isFalse);
    });

    test('serializes to JSON', () {
      final request = InterceptedRequest(
        url: 'https://example.com',
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        timestamp: DateTime(2024, 1, 1),
        body: '{"test": true}',
      );

      final json = request.toJson();
      expect(json['url'], 'https://example.com');
      expect(json['method'], 'POST');
      expect(json['body'], '{"test": true}');
    });

    test('deserializes from JSON', () {
      final json = {
        'url': 'https://example.com',
        'method': 'GET',
        'headers': {'Accept': '*/*'},
        'timestamp': 1704067200000,
      };

      final request = InterceptedRequest.fromJson(json);
      expect(request.url, 'https://example.com');
      expect(request.method, 'GET');
    });
  });

  group('BypassResult', () {
    test('creates success result', () {
      final result = BypassResult.success(
        url: 'https://example.com',
        clearanceCookie: 'abc123',
      );

      expect(result.success, isTrue);
      expect(result.url, 'https://example.com');
      expect(result.clearanceCookie, 'abc123');
      expect(result.error, isNull);
    });

    test('creates failure result', () {
      final result = BypassResult.failure(
        url: 'https://example.com',
        error: 'Timeout',
      );

      expect(result.success, isFalse);
      expect(result.error, 'Timeout');
    });

    test('creates cancelled result', () {
      final result = BypassResult.cancelled(url: 'https://example.com');

      expect(result.success, isFalse);
      expect(result.isCancelled, isTrue);
    });

    test('creates timeout result', () {
      final result = BypassResult.timeout(
        url: 'https://example.com',
        timeout: const Duration(seconds: 30),
      );

      expect(result.success, isFalse);
      expect(result.isTimeout, isTrue);
    });
  });

  group('BlockedHeaders', () {
    test('contains expected headers', () {
      expect(BlockedHeaders.clientHints.contains('sec-ch-ua'), isTrue);
      expect(BlockedHeaders.clientHints.contains('sec-ch-ua-mobile'), isTrue);
      expect(BlockedHeaders.xmlHttpRequest.contains('x-requested-with'), isTrue);
      expect(BlockedHeaders.forCloudFlareBypass.isNotEmpty, isTrue);
    });
  });
}
