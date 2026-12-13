import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test(
    'leave draft save preserves the stored draft on reversed dates',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'sjx_leave_draft_order_',
      );
      addTearDown(() async {
        await AppKernel.current?.close();
        await dir.delete(recursive: true);
      });

      const account = '2202500001';
      final kernel = await AppKernel.open(dataDir: dir.path);
      final accounts = await kernel.accountRepository();
      await accounts.saveAccount(
        const Account(cardNumber: account, password: 'Test123456'),
      );
      await kernel.setCurrentAccount(account);
      await kernel.close();

      Future<({int code, Map<String, dynamic> json, String stderr})> cli(
        List<String> args,
      ) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runCli(
          ['leave', 'draft', ...args, '--data-dir', dir.path, '--json'],
          out: out,
          err: err,
        );
        return (
          code: code,
          json: jsonDecode(out.toString()) as Map<String, dynamic>,
          stderr: err.toString(),
        );
      }

      final file = File.fromUri(dir.uri.resolve('leave.json'));
      Future<({int code, Map<String, dynamic> json, String stderr})> save(
        Map<String, Object?> values,
      ) async {
        await file.writeAsString(jsonEncode(values));
        return cli(['save', '--values', file.path]);
      }

      Future<void> expectStored(Map<String, Object?> values) async {
        final show = await cli(['show', '--cached']);
        expect(show.code, 0, reason: show.stderr);
        expect(show.json['data']['values'], values);
      }

      const sameDay = {
        'type': 'personal',
        'leavesNanchang': false,
        'start': '2026-11-04',
        'end': '2026-11-04',
        'reason': '',
        'promised': false,
        'classHours': '',
      };
      final sameDaySave = await save(sameDay);
      expect(sameDaySave.code, 0, reason: sameDaySave.stderr);
      await expectStored(sameDay);

      final reversed = await save({
        ...sameDay,
        'end': '2026-11-03',
        'reason': '示例替换内容',
      });
      expect(
        reversed.code,
        CliErrorCode.usage.exitCode,
        reason: reversed.stderr,
      );
      expect(reversed.json['error']['code'], CliErrorCode.usage.wire);
      await expectStored(sameDay);

      final ordered = {...sameDay, 'end': '2026-11-05'};
      final orderedSave = await save(ordered);
      expect(orderedSave.code, 0, reason: orderedSave.stderr);
      await expectStored(ordered);
    },
  );
}
