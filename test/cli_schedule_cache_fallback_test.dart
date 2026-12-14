import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final cachedOnly in [false, true]) {
    test('schedule human output reports cache source (cached: $cachedOnly)', () async {
      const cardNumber = '2202500001';
      const courseName = '示例缓存课程';
      final directory = await Directory.systemTemp.createTemp('sjxufe-schedule-');
      addTearDown(() => directory.delete(recursive: true));
      final adapter = _FailingImsAdapter();
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli(
        [
          'schedule', '--year', '2026', '--term', '0', '--template', '--human',
          if (cachedOnly) '--cached',
        ],
        out: out,
        err: err,
        openKernel: ({dataDir, account}) async {
          final kernel = await AppKernel.open(dataDir: directory.path);
          final accounts = await kernel.accountRepository();
          await accounts.saveAccount(const Account(
            cardNumber: cardNumber,
            password: 'Test123456',
            displayName: '',
          ));
          await kernel.setCurrentAccount(cardNumber);
          final session = await kernel.imsSession(account: cardNumber);
          await session.adopt('synthetic-schedule-session');
          session.dio.httpClientAdapter = adapter;
          final cache = await kernel.box(scheduleCacheBoxName);
          await cache.put('schedule|2026|0|$cardNumber', jsonEncode({
            'entries': [
              {
                'courseName': courseName,
                'courseCode': 'DEMO-SCHEDULE',
                'classTimes': [
                  {
                    'startWeek': 1,
                    'endWeek': 16,
                    'startPeriod': 1,
                    'endPeriod': 2,
                    'dayOfWeek': 'monday',
                    'classroom': '示例教室',
                  },
                ],
              },
            ],
          }));
          return kernel;
        },
      );

      final output = out.toString();
      expect(code, 0, reason: err.toString());
      expect(output, contains(courseName));
      expect(output, isNot(contains(_FailingImsAdapter.rawMessage)));
      if (cachedOnly) {
        expect(adapter.requests, 0);
        expect(output, contains('课表来源：本地缓存'));
        expect(output, isNot(contains('联网失败')));
      } else {
        expect(adapter.requests, greaterThan(0));
        expect(output, contains('课表来源：本地缓存（联网失败）'));
      }
    });
  }
}

class _FailingImsAdapter implements HttpClientAdapter {
  static const rawMessage = 'synthetic internal request details';
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      message: rawMessage,
    );
  }

  @override
  void close({bool force = false}) {}
}
