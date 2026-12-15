import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  const notice = '按推免工作办法，有课程考核不及格记录的一般不具备推免资格。';
  const account = '2202500001';
  const passingRetake = {
    'courseCode': 'demo',
    'courseName': '示例课程',
    'credit': '2',
    'earnedCredit': '2',
    'score': '80',
    'semester': '252',
  };
  const failedAttempt = {
    'courseCode': 'demo',
    'courseName': '示例课程',
    'credit': '2',
    'earnedCredit': '0',
    'score': '55',
    'semester': '251',
  };

  for (final (label, rows, status, hasFailure) in [
    ('missing grade cache', null, 'unavailable', false),
    ('passing grade only', [passingRetake], 'available', false),
    ('failed attempt followed by passing retake', [
      failedAttempt,
      passingRetake,
    ], 'available', true),
  ]) {
    test('recommendation notice with $label', () async {
      final dir = await Directory.systemTemp.createTemp('sjxufe-recommendation-');
      addTearDown(() => dir.delete(recursive: true));
      final seed = await AppKernel.open(dataDir: dir.path);
      try {
        await (await seed.accountRepository()).saveAccount(
          Account(cardNumber: account, password: 'Test123456', displayName: ''),
        );
        if (rows != null) {
          final box = await seed.accountBox(gradesCacheBoxName, account: account);
          await box.put('grades|2025|sinceEnrollment', jsonEncode({'grades': rows}));
        }
      } finally {
        await seed.close();
      }

      Future<String> run(String format) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runCli(
          ['recommendation', '--account', account, '--cached', format],
          out: out,
          err: err,
          openKernel: ({dataDir, account}) => AppKernel.open(dataDir: dir.path),
        );
        expect(code, 0, reason: '$out\n$err');
        return out.toString();
      }

      final report = jsonDecode(await run('--json'))['data'] as Map;
      final evidence = report['failedGrades'] as Map;
      expect(evidence['status'], status);
      expect(evidence['records'], switch ((rows, hasFailure)) {
        (null, _) => isNull,
        (_, true) => hasLength(1),
        _ => isEmpty,
      });
      final warning = contains(notice);
      expect(report['warnings'], hasFailure ? warning : isNot(warning));
      expect(await run('--human'), hasFailure ? warning : isNot(warning));
    });
  }
}
