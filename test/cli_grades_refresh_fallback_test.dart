import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/anti_corruption/student_info_xml_parser.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/datasources/student_info_local_datasource.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test(
    'grades only falls back to a readable exact account and query cache',
    () async {
      const first = '2202500001';
      const second = '2202500002';
      const query = [
        'grades',
        '--term',
        'semester',
        '--academic-year',
        '2025',
        '--semester',
        '1',
      ];
      final directory = await Directory.systemTemp.createTemp('sjxufe-grades-');
      addTearDown(() => directory.delete(recursive: true));
      final adapter = _GradesAdapter();
      final kernel = await AppKernel.open(dataDir: directory.path);
      for (final account in [first, second]) {
        await (await kernel.accountRepository()).saveAccount(
          Account(cardNumber: account, password: 'Test123456', displayName: ''),
        );
        await StudentInfoLocalDataSource(
          await kernel.accountBox('studentInfo', account: account),
        ).saveStudentInfo(
          const StudentInfoXmlParser().parse('<data><rxnj>2025</rxnj></data>'),
        );
      }

      await kernel.close();

      Future<({int code, String output})> run(
        List<String> args, {
        String account = first,
      }) async {
        final out = StringBuffer();
        final code = await runCli(
          [...args, '--account', account],
          out: out,
          err: StringBuffer(),
          openKernel: ({dataDir, account}) async {
            final opened = await AppKernel.open(dataDir: directory.path);
            final session = await opened.imsSession(account: account ?? first);
            await session.adopt('synthetic-grades-session');
            session.dio.httpClientAdapter = adapter;
            return opened;
          },
        );
        return (code: code, output: out.toString());
      }

      final live = await run(query);
      expect(live.code, 0, reason: live.output);
      final liveJson = jsonDecode(live.output);
      expect(liveJson['meta']['source'], 'network');
      expect(liveJson['data']['count'], 1);
      adapter.fail = true;

      final liveRequests = adapter.requests;
      final fallback = await run(query);
      expect(fallback.code, 0, reason: fallback.output);
      expect(adapter.requests, greaterThan(liveRequests));
      final cachedJson = jsonDecode(fallback.output);
      expect(cachedJson['data'], liveJson['data']);
      expect(cachedJson['meta']['source'], 'cache');
      expect(cachedJson['meta']['cacheExactMatch'], true);
      expect(cachedJson['meta']['refreshError'], CliErrorCode.network.wire);
      expect(fallback.output, isNot(contains(_GradesAdapter.rawError)));

      final human = await run([...query, '--human']);
      expect(human.code, 0, reason: human.output);
      expect(human.output, contains('成绩刷新失败，仍显示本地缓存。'));
      expect(human.output, contains('示例课程'));
      expect(human.output, isNot(contains(_GradesAdapter.rawError)));

      final requests = adapter.requests;
      final offline = await run([...query, '--cached']);
      expect(offline.code, 0, reason: offline.output);
      expect(jsonDecode(offline.output)['meta']['refreshError'], isNull);
      expect(adapter.requests, requests);

      void expectNetworkFailure(({int code, String output}) result) {
        expect(
          result.code,
          CliErrorCode.network.exitCode,
          reason: result.output,
        );
        expect(
          jsonDecode(result.output)['error']['code'],
          CliErrorCode.network.wire,
        );
        expect(result.output, isNot(contains('示例课程')));
      }

      expectNetworkFailure(await run(['grades', '--term', 'year']));
      expectNetworkFailure(await run(query, account: second));
      final reopened = await AppKernel.open(dataDir: directory.path);
      final box = await reopened.accountBox(
        gradesCacheBoxName,
        account: first,
      );
      await box.put(
        cachedJson['meta']['cacheKey'] as String,
        '{"grades":"broken"}',
      );
      await reopened.close();
      expectNetworkFailure(await run(query));
    },
  );
}

class _GradesAdapter implements HttpClientAdapter {
  static const rawError = 'synthetic private request details';
  bool fail = false;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    expect(options.uri.path, '/student/xscj.stuckcj_data10421.jsp');
    if (fail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: rawError,
      );
    }
    return ResponseBody.fromString(
      '<table style="border:none"><tr><td>学年学期：2025-2026学年第一学期</td></tr></table>'
      '<table><tbody><tr><td>1</td><td>[DEMO1] 示例课程</td><td>2</td>'
      '<td>选修课</td><td>初修</td><td>考试</td><td>51</td>'
      '<td>0</td><td>0</td><td>0</td><td>示例备注</td></tr></tbody></table>',
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}
