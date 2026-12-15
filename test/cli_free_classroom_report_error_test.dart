import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/core/network/jw_page_decoding.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final building in ['', 'DEMO']) {
    test('credential report error with building="$building"', () async {
      const cardNumber = '2202500001';
      final directory = await Directory.systemTemp.createTemp('sjxufe-report-');
      addTearDown(() => directory.delete(recursive: true));
      final out = StringBuffer();
      final adapter = _CredentialReportAdapter();
      final exitCode = await runCli(
        [
          'free-classroom',
          '--campus=1',
          '--term=2026,0',
          if (building.isNotEmpty) '--building=$building',
          '--json',
        ],
        out: out,
        err: StringBuffer(),
        openKernel: ({dataDir, account}) async {
          final kernel = await AppKernel.open(dataDir: directory.path);
          final accounts = await kernel.accountRepository();
          await accounts.saveAccount(
            const Account(
              cardNumber: cardNumber,
              password: 'Test123456',
              displayName: '',
            ),
          );
          await kernel.setCurrentAccount(cardNumber);
          final session = await kernel.imsSession(account: cardNumber);
          await session.adopt('synthetic-report-session');
          session.dio.httpClientAdapter = adapter;
          return kernel;
        },
      );

      final envelope = jsonDecode(out.toString()) as Map<String, dynamic>;
      expect(adapter.buildings, [building]);
      expect(exitCode, 4);
      expect(envelope['ok'], isFalse);
      expect(envelope['data'], isNull);
      final error = envelope['error'] as Map<String, dynamic>;
      expect(error['code'], 'auth_failed');
      expect(error['message'], '凭证已失效，请重新登录！');
      expect(
        error['hint'],
        building.isEmpty
            ? contains('--building <楼房码>')
            : contains('sjxufe login'),
      );
      if (building.isNotEmpty) {
        expect(error['hint'], isNot(contains('--building')));
      }
    });
  }
}

class _CredentialReportAdapter implements HttpClientAdapter {
  final buildings = <String?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    switch (options.uri.path) {
      case '/KB_ExpTeacherSchedualAction.do':
        return ResponseBody.fromString('3', 200);
      case '/kbbp/dykb.GS1.jsp':
        final form = Uri.splitQueryString(options.data as String);
        buildings.add(form['selLF']);
        return ResponseBody.fromString('$jwSessionExpiredPrefix</script>', 200);
    }
    throw StateError('Unexpected IMS request: ${options.uri.path}');
  }

  @override
  void close({bool force = false}) {}
}
