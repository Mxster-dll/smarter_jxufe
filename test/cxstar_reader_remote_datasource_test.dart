import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_reader_remote_datasource.dart';

class _ReaderAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.path.endsWith('/read')) {
      return ResponseBody.fromString(
        jsonEncode({'title': '示例书', 'page': 7, 'totalPage': 120, 'logId': 'test'}),
        200,
        headers: {Headers.contentTypeHeader: ['application/json']},
      );
    }
    return ResponseBody.fromBytes(
      Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2d, 0x01]),
      200,
      headers: {Headers.contentTypeHeader: ['application/pdf']},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('reading session and encrypted page share the pure-Dart data source', () async {
    final adapter = _ReaderAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://m.cxstar.com'))
      ..httpClientAdapter = adapter;
    final source = CxstarReaderRemoteDataSource(dio);

    final session = await source.fetchSession(
      token: 'synthetic-token',
      bookId: 'book_123',
      pinst: 'school_123',
      page: 7,
    );
    final bytes = await source.fetchPagePdf(
      token: 'synthetic-token',
      bookId: 'book_123',
      pinst: 'school_123',
      pageNo: 7,
    );

    expect(session.title, '示例书');
    expect(session.totalPage, 120);
    expect(adapter.requests.map((request) => request.uri.path), [
      '/api/books/book_123/read',
      '/api/books/book_123/pdfContent',
    ]);
    expect(adapter.requests.last.queryParameters['pageno'], 7);
    expect(adapter.requests.last.headers['Authorization'], 'Bearer synthetic-token');
    expect(bytes, [0x25, 0x50, 0x44, 0x46, 0x2d, 0x01]);
  });
}
