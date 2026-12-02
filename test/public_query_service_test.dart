import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/datasources/public_query_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_service.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';

void main() {
  for (final preset in ['', '9']) {
    test('报告统一补 pkts、解码、识别空结果（预填："$preset"）', () async {
      const html = '<html>没有检索到记录！</html>';
      final requests = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        requests.add(options);
        handler.resolve(Response<List<int>>(
          requestOptions: options,
          data: options.uri.path.endsWith('.do')
              ? utf8.encode('3')
              : gbk.encode(html),
        ));
      }));
      final service = PublicQueryService(PublicQueryRemoteDataSource(dio));
      final result = await service.report(
        jsessionId: 'synthetic',
        request: PublicQueryRequest(
          kind: PublicQueryKind.classroom,
          term: const PublicQueryTerm(xn: 2026, xqM: 0, name: '示例学期'),
          campusCode: '1',
          pkts: preset,
        ),
      );

      expect(requests.map((r) => r.uri.path), [
        if (preset.isEmpty) '/KB_ExpTeacherSchedualAction.do',
        '/kbbp/dykb.GS1.jsp',
      ]);
      expect(Uri.splitQueryString(requests.last.data as String).values,
          contains(preset.isEmpty ? '3' : preset));
      expect(result.html, html);
      expect(result.isEmpty, isTrue);
    });
  }
}
