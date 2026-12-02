import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_html_page.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';

const _path = '/example.html';
const _session = '<REDACTED>';
const _page = '<html><title>示例页面</title></html>';

class _PageAdapter implements HttpClientAdapter {
  _PageAdapter(this.status, this.body);

  final int status;
  final String body;
  late RequestOptions request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      body,
      status,
      headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_PageAdapter adapter) {
  final dio = createAppDio(baseUrl: 'https://example.invalid')
    ..httpClientAdapter = adapter;
  addTearDown(dio.close);
  return dio;
}

void main() {
  test('HTML GET carries the session and keeps redirects visible', () async {
    final adapter = _PageAdapter(200, _page);
    final body = await fetchSspHtmlPage(
      _dio(adapter),
      _path,
      sessionId: _session,
      queryParameters: {'pageNumber': '1'},
    );

    expect(body, _page);
    final request = adapter.request;
    expect(request.method, 'GET');
    expect(request.uri.path, _path);
    expect(request.uri.queryParameters, {'pageNumber': '1'});
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cookie'], 'JSESSIONID=$_session');
    expect(
      request.headers['Referer'],
      'http://ssp.jxufe.edu.cn/admin/common/main.html',
    );
  });

  test('detail pages retain an explicit referer and plain response type', () async {
    final adapter = _PageAdapter(200, _page);
    const referer = 'https://example.invalid/list.html';
    await fetchSspHtmlPage(
      _dio(adapter),
      _path,
      sessionId: _session,
      referer: referer,
      responseType: ResponseType.plain,
    );

    expect(adapter.request.headers['Referer'], referer);
    expect(adapter.request.responseType, ResponseType.plain);
  });

  test('both a redirect and a 200 login page mean the session expired', () async {
    for (final adapter in [
      _PageAdapter(302, ''),
      _PageAdapter(200, '<html><title>登录</title></html>'),
    ]) {
      await expectLater(
        fetchSspHtmlPage(_dio(adapter), _path, sessionId: _session),
        throwsA(isA<SspSessionExpiredException>()),
      );
    }
  });

  test('a non-200 response remains a request failure', () async {
    final adapter = _PageAdapter(503, 'Unavailable');
    await expectLater(
      fetchSspHtmlPage(_dio(adapter), _path, sessionId: _session),
      throwsA(isA<SspApiException>().having((e) => e.message, 'message', '请求失败: 503')),
    );
  });
}
