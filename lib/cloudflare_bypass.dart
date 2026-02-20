/// A Flutter package for bypassing CloudFlare protection using Dio HTTP client
/// and WebView with automatic cookie management and captcha resolution.
library cloudflare_bypass;

// CloudFlare detection and exceptions
export 'src/cloudflare/cloudflare_helper.dart';
export 'src/cloudflare/cloudflare_exception.dart';
export 'src/cloudflare/cloudflare_webview.dart';
export 'src/cloudflare/cloudflare_webview_client.dart';

// Cookie management
export 'src/cookies/cookie_manager.dart';
export 'src/cookies/persistent_cookie_jar.dart';
export 'src/cookies/webview_cookie_sync.dart';

// Interceptors
export 'src/interceptors/cloudflare_interceptor.dart';
export 'src/interceptors/common_headers_interceptor.dart';
export 'src/interceptors/rate_limit_interceptor.dart';

// WebView utilities
export 'src/webview/webview_executor.dart';
export 'src/webview/request_interceptor.dart';

// Models
export 'src/models/intercepted_request.dart';
export 'src/models/bypass_result.dart';

// Proxy support
export 'src/proxy/proxy_config.dart';
export 'src/proxy/proxy_exception.dart';
export 'src/proxy/proxy_interceptor.dart';
export 'src/proxy/proxy_service.dart';

// Client
export 'src/client/client_config.dart';
export 'src/client/bypass_http_client.dart';
