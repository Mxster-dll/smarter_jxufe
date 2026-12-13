import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/zongce_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('zongce exposes the GUI volunteer tiers for known and missing hours', () async {
    final dir = await Directory.systemTemp.createTemp('cli-zongce-volunteer-');
    addTearDown(() => dir.delete(recursive: true));
    const account = '2202500001';
    final kernel = await AppKernel.open(dataDir: dir.path);
    try {
      final repo = await kernel.accountRepository();
      await repo.saveAccount(const Account(cardNumber: account, password: 'Test123456'));
      final store = await kernel.zcStore(account);
      await store.saveManual(2024, const ZcManual(volunteerHours: 24));
      await store.saveManual(2025, const ZcManual(volunteerHours: 0));
      await store.saveManual(2026, const ZcManual(volunteerHours: 29.9995));
    } finally {
      await kernel.close();
    }

    Future<Map<String, dynamic>> report(String year) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final exit = await runCli([
        'zongce', '--year-end', year, '--account', account,
        '--data-dir', dir.path, '--cached', '--json',
      ], commands: [ZongceCommand()], out: out, err: err);
      expect(exit, 0, reason: '$out\n$err');
      return jsonDecode(out.toString())['data'] as Map<String, dynamic>;
    }

    final partial = await report('2024');
    expect(partial['volunteer'], containsPair('source', 'manual'));
    expect(partial['volunteerTiers'], [
      {'hours': 10, 'points': 1, 'reached': true},
      {'hours': 15, 'points': 2, 'reached': true},
      {'hours': 20, 'points': 4, 'reached': true},
      {'hours': 30, 'points': 6, 'reached': false},
      {'hours': 50, 'points': 8, 'reached': false},
      {'hours': 100, 'points': 10, 'reached': false},
    ]);
    final zero = await report('2025');
    expect(zero['volunteer'], containsPair('value', 0));
    expect(zero['volunteerTiers'][0], containsPair('reached', false));
    final boundary = await report('2026');
    expect(boundary['volunteerTiers'][3], containsPair('reached', true));
    final unknown = await report('2027');
    expect(unknown['volunteer'], {'value': null, 'source': 'unavailable'});
    expect(unknown['volunteerTiers'][0], {
      'hours': 10, 'points': 1, 'reached': null,
    });
  });
}
