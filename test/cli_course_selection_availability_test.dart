import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';

void main() {
  for (final (message, reason, notice) in [
    ('不在选课时间内。', 'outside_selection_time', '不在选课时间内'),
    ('不在选课时间内：synthetic diagnostic', 'session_not_available', '未取得有效的选课轮次信息。'),
  ]) {
    test(
      'optional and sections preserve sanitized round reason $reason',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'sjxufe-round-',
        );
        addTearDown(() => directory.delete(recursive: true));

        for (final subcommand in [
          ['optional'],
          ['sections', '--internal-code', 'DEMO'],
        ]) {
          final output = StringBuffer();
          final code = await HttpOverrides.runZoned(
            () => runCli(
              ['course-selection', ...subcommand, '--json'],
              out: output,
              err: StringBuffer(),
              openKernel: ({dataDir, account}) async {
                final kernel = await AppKernel.open(dataDir: directory.path);
                await (await kernel.accountRepository()).saveAccount(
                  const Account(
                    cardNumber: _account,
                    password: '',
                    displayName: '',
                  ),
                );
                await kernel.setCurrentAccount(_account);
                final session = await kernel.imsSession(account: _account);
                await session.adopt('synthetic-enrollment-session');
                session.dio.httpClientAdapter = _RoundAdapter(message);
                return kernel;
              },
            ),
            createHttpClient: (_) => fail('Unexpected live HTTP client'),
          );

          expect(code, 6, reason: output.toString());
          final error = jsonDecode(output.toString())['error'];
          expect(error['code'], 'unavailable');
          expect(error['message'], notice);
          expect(error['details'], {
            'availabilityNotice': {'code': reason, 'message': notice},
          });
          expect(output.toString(), isNot(contains('synthetic diagnostic')));
        }
      },
    );
  }
}

class _RoundAdapter implements HttpClientAdapter {
  _RoundAdapter(this.message);

  final String message;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.uri.path, '/jw/common/getWsxkTimeRange.action');
    return ResponseBody.fromString(
      jsonEncode({'status': '400', 'message': message}),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}
