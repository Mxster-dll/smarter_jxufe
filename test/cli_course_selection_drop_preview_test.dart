import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _term = '2026-2027学年第一学期';
const _windowPath = '/jw/common/getWsxkTimeRange.action';
const _resultPath = '/student/wsxk.zxjg.jsp';

void main() {
  for (final state in ['closed', 'unknown', 'open']) {
    test(
      'drop preview agrees with command discovery when window is $state',
      () async {
        const accountId = '2202500001';
        final directory = await Directory.systemTemp.createTemp(
          'sjxufe-drop-preview-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final adapter = _SelectionAdapter(state);

        Future<({int code, Map<String, dynamic> envelope})> run(
          List<String> args,
        ) async {
          final out = StringBuffer();
          final code = await runCli(
            ['course-selection', ...args, '--json'],
            out: out,
            err: StringBuffer(),
            openKernel: ({dataDir, account}) async {
              final kernel = await AppKernel.open(dataDir: directory.path);
              final accounts = await kernel.accountRepository();
              await accounts.saveAccount(
                const Account(
                  cardNumber: accountId,
                  password: 'Test123456',
                  displayName: '',
                ),
              );
              await kernel.setCurrentAccount(accountId);
              final session = await kernel.imsSession(account: accountId);
              await session.adopt('synthetic-course-selection-session');
              session.dio.httpClientAdapter = adapter;
              return kernel;
            },
          );
          return (
            code: code,
            envelope: jsonDecode(out.toString()) as Map<String, dynamic>,
          );
        }

        final discovery = await run(['result', '--with-drop-status']);
        expect(discovery.code, 0, reason: '${discovery.envelope}');
        final report = discovery.envelope['data'];
        final open = state == 'open';
        expect(report['dropWindow']['state'], state);
        expect(report['courses'].single['showsDropMenu'], open);
        adapter.paths.clear();

        final preview = await run([
          'drop-preview',
          '--item-code',
          'DEMO101-001',
          '--course-name',
          '示例课程',
        ]);
        if (open) {
          expect(preview.code, 0, reason: '${preview.envelope}');
          final data = preview.envelope['data'];
          expect(data['dropWindow'], report['dropWindow']);
          expect(data['course']['itemCode'], 'DEMO101-001');
          expect(data['confirmation'], isNotNull);
          expect(data['writeAttempted'], isFalse);
          expect(adapter.paths, [_windowPath, _resultPath]);
        } else {
          expect(preview.code, 6, reason: '${preview.envelope}');
          expect(preview.envelope['data'], isNull);
          final error = preview.envelope['error'];
          expect(error['code'], 'unavailable');
          expect(error['message'], report['dropWindow']['notice']);
          expect(error['details']['dropWindow'], report['dropWindow']);
          expect(error['details']['writeAttempted'], isFalse);
          expect(adapter.paths, [_windowPath]);
        }
      },
    );
  }
}

class _SelectionAdapter implements HttpClientAdapter {
  _SelectionAdapter(this.state);

  final String state;
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    switch (options.uri.path) {
      case _windowPath:
        if (state == 'unknown')
          throw const SocketException('synthetic failure');
        return ResponseBody.fromString(
          jsonEncode({
            'status': '200',
            'result': {
              'xh': 'synthetic-student',
              'xn': '2026',
              'xqM': '0',
              'xnxqDesc': _term,
              'isValidTimerange': state == 'open' ? '1' : '0',
            },
          }),
          200,
        );
      case _resultPath:
        return ResponseBody.fromString('''
<meta charset="utf-8">
<p>学年学期：$_term 选课总门数：1</p>
<table id="reportArea">
<tr><td>[DEMO101]示例课程</td><td>教师甲</td><td>2.5</td>
<td>周一第1节 示例教室</td><td>DEMO101-001</td></tr>
</table>''', 200);
      default:
        fail('Unexpected request: ${options.uri.path}');
    }
  }

  @override
  void close({bool force = false}) {}
}
