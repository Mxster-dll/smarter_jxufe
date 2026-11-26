/// Authenticated, read-only HTTP access to the ehall web application.
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/cas_walk.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_endpoints.dart';

final _portalHost = Uri.parse(ehallPortalUrl).host;
final _casHost = Uri.parse(ehallCasLoginUrl).host;
const _maxRedirects = 12;
const _loginPath = '/amp-auth-adapter/login';
const _callbackPath = '/amp-auth-adapter/loginsuccess';
const _authQueryKeys = {'ticket', 'sessiontoken', 'execution', 'tgc', 'castgc'};
const _resultHeaders = {
  'content-type', 'content-length', 'content-encoding',
  'cache-control', 'etag', 'last-modified', 'date',
};

class EhallAuthException extends SessionExpiredException {
  EhallAuthException() : super('智慧江财未能建立或保持登录态。');
}

class EhallRedirectException extends AppException {
  EhallRedirectException(super.message);
}

class EhallHttpResponse {
  const EhallHttpResponse({
    required this.url,
    required this.statusCode,
    required this.contentType,
    required this.headers,
    required this.body,
    required this.bodyTruncated,
  });

  final String url;
  final int statusCode;
  final String? contentType;
  final Map<String, String> headers;
  final String body;
  final bool bodyTruncated;

  Map<String, Object?> toJson() => {
    'url': url,
    'statusCode': statusCode,
    'contentType': contentType,
    'headers': headers,
    'body': body,
    'bodyTruncated': bodyTruncated,
  };
}

/// Performs the browser-equivalent CAS bootstrap, then a read-only GET.
/// The session is request-local; no WebView storage or cookie export is needed.
class EhallHttpClient {
  EhallHttpClient(this._dio);

  final Dio _dio;

  static const defaultMaxBodyBytes = 256 * 1024;

  /// Public targets cannot address CAS or the portal's credential exchange.
  static Uri? parseTarget(String value) {
    final uri = _httpUri(value);
    if (uri == null || uri.host != _portalHost || _isAuthPath(uri)) return null;
    return uri.removeFragment();
  }

  Future<EhallHttpResponse> request(
    String url, {
    required String tgc,
    int maxBodyBytes = defaultMaxBodyBytes,
  }) async {
    final target = parseTarget(url);
    if (target == null) throw const FormatException('不是智慧江财业务 URL。');
    if (maxBodyBytes < 0) throw const FormatException('正文上限不能为负数。');

    final jar = _EhallCookieJar()..set(_casHost, 'TGC', tgc);

    // Mirror the embedded browser's ehall -> CAS -> ehall flow and capture
    // ehall's own CASTGC before requesting the selected page.
    final bootstrap = await walkCasRedirects<bool>(
      startUrl: ehallLoginEntryUrl,
      jar: jar,
      spec: const CasWalkSpec(maxHops: _maxRedirects),
      beforeRequest: (step) {
        final uri = _httpUri(step.url);
        if (uri == null ||
            (uri.host != _portalHost &&
                !(uri.host == _casHost && uri.scheme == 'https'))) {
          throw EhallRedirectException('智慧江财登录跳转超出允许范围。');
        }
        return null;
      },
      afterResponse: _stopUnlessRedirect,
      send: _send,
    );
    _checkOutcome(bootstrap);
    final landing = parseTarget(bootstrap.finalUrl);
    if (landing == null ||
        !jar.has(_portalHost, 'CASTGC') ||
        bootstrap.lastStatusCode < 200 || bootstrap.lastStatusCode >= 300 ||
        _looksLikeLogin(bootstrap.last)) {
      throw EhallAuthException();
    }

    final outcome = await walkCasRedirects<bool>(
      startUrl: target.toString(),
      jar: jar,
      spec: const CasWalkSpec(maxHops: _maxRedirects),
      beforeRequest: (step) {
        final uri = _httpUri(step.url);
        if (uri != null && (uri.host == _casHost ||
            (uri.host == _portalHost && _isAuthPath(uri)))) {
          throw EhallAuthException();
        }
        if (parseTarget(step.url) == null) {
          throw EhallRedirectException('智慧江财业务跳转超出允许范围。');
        }
        return null;
      },
      afterResponse: _stopUnlessRedirect,
      send: _send,
    );
    _checkOutcome(outcome);
    final last = outcome.last!;
    if (_looksLikeLogin(last)) throw EhallAuthException();
    final bytes = _bodyBytes(last);
    final truncated = bytes.length > maxBodyBytes;
    final limited = truncated ? bytes.sublist(0, maxBodyBytes) : bytes;
    final contentType = last.response!.headers.value('content-type');
    final body = utf8.decode(limited, allowMalformed: true);

    final safeHeaders = {
      for (final entry in last.response!.headers.map.entries)
        if (_resultHeaders.contains(entry.key.toLowerCase()))
          entry.key.toLowerCase(): entry.value.join(', '),
    };
    return EhallHttpResponse(
      url: _resultUrl(Uri.parse(outcome.finalUrl)),
      statusCode: last.statusCode,
      contentType: contentType,
      headers: safeHeaders,
      body: body,
      bodyTruncated: truncated,
    );
  }

  Future<Response<dynamic>> _send(String url, String cookie) =>
      _dio.get<dynamic>(
        Uri.parse(url).removeFragment().toString(),
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {if (cookie.isNotEmpty) 'Cookie': cookie},
        ),
      );

  static Uri? _httpUri(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.port != (uri.scheme == 'https' ? 443 : 80) ||
        uri.authority.contains('@')) {
      return null;
    }
    return uri;
  }

  static bool _isAuthPath(Uri uri) {
    var path = '/${uri.pathSegments.map((s) => s.split(';').first).join('/')}';
    path = path.toLowerCase();
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path == _loginPath || path == _callbackPath ||
        path == '/amp-auth-adapter/logout';
  }

  static CasHopAction<bool>? _stopUnlessRedirect(CasWalkStep step) =>
      const {301, 302, 303, 307, 308}.contains(step.statusCode) && step.hasLocation
      ? null : const CasHopFinish(true);

  static void _checkOutcome(CasWalkOutcome<bool> outcome) {
    if (outcome.exhausted || outcome.last == null) {
      throw EhallRedirectException('智慧江财重定向未能结束。');
    }
  }

  static List<int> _bodyBytes(CasWalkStep? step) {
    final raw = step?.response?.data;
    return raw is List<int> ? raw : const [];
  }

  static bool _looksLikeLogin(CasWalkStep? step) {
    final bytes = _bodyBytes(step);
    final head = utf8.decode(bytes.take(8192).toList(), allowMalformed: true);
    return RegExp(r'<title[^>]*>\s*登录\s*[-－]\s*江西财经大学统一身份认证')
        .hasMatch(head);
  }

  static String _resultUrl(Uri uri) {
    final clean = uri.removeFragment();
    final query = clean.queryParametersAll;
    if (!query.keys.any((key) => _authQueryKeys.contains(key.toLowerCase()))) {
      return clean.toString();
    }
    return clean.replace(queryParameters: {
      for (final entry in query.entries)
        if (!_authQueryKeys.contains(entry.key.toLowerCase()))
          entry.key: entry.value,
    }).toString();
  }
}

/// Host isolation is intentional, even for Domain=.jxufe.edu.cn cookies.
/// The legacy portal session must also work over HTTP, so only retain non-Secure
/// portal cookies. CAS cookies can only be used on HTTPS by the walk above.
class _EhallCookieJar extends HostCookieJar {
  @override
  void absorbUrl(Uri url, List<String>? setCookie) {
    if (setCookie == null) return;
    for (final raw in setCookie) {
      final Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(raw);
      } on FormatException {
        continue;
      }
      if (url.host == _portalHost && cookie.secure) continue;
      final maxAge = cookie.maxAge;
      final expired = maxAge != null
          ? maxAge <= 0
          : (cookie.expires?.isBefore(DateTime.now()) ?? false);
      set(url.host, cookie.name, expired ? '' : cookie.value);
    }
  }
}
