import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

String _standaloneDart() {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages = (jsonDecode(config.readAsStringSync()) as Map)['packages']
      as List;
  final flutterTest = packages.cast<Map>().singleWhere(
    (package) => package['name'] == 'flutter_test',
  );
  final flutterRoot = Directory.fromUri(
    config.uri.resolve(flutterTest['rootUri'] as String),
  ).parent.parent.path;
  return p.join(
    flutterRoot,
    'bin',
    'cache',
    'dart-sdk',
    'bin',
    Platform.isWindows ? 'dart.exe' : 'dart',
  );
}

Future<ProcessResult> _runCli(Directory dataDir, List<String> args) {
  final executable = Platform.environment['SJXUFE_TEST_EXE']?.trim();
  final fullArgs = [
    ...args,
    '--data-dir',
    dataDir.path,
    '--json',
  ];
  if (executable != null && executable.isNotEmpty) {
    return Process.run(
      executable,
      fullArgs,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }
  return Process.run(
    _standaloneDart(),
    ['bin/sjxufe.dart', ...fullArgs],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
}

Future<Map<String, dynamic>> _runJson(
  Directory dataDir,
  List<String> args,
) async {
  final result = await _runCli(dataDir, args);
  expect(
    result.exitCode,
    0,
    reason: [result.stdout, result.stderr].join('\n'),
  );
  expect(result.stderr, isEmpty);
  final envelope = jsonDecode(result.stdout as String) as Map;
  expect(envelope['ok'], isTrue);
  return envelope['data'] as Map<String, dynamic>;
}

Future<void> _setPreference(
  Directory dataDir,
  String key,
  String value,
) async {
  await _runJson(dataDir, ['settings', 'set', key, value]);
}

Future<void> _seedSyntheticCache(Directory dataDir) async {
  final account = const Account(
    cardNumber: '2202500001',
    password: 'Test123456',
  );
  final kernel = await AppKernel.open(dataDir: dataDir.path);
  try {
    await (await kernel.accountRepository()).saveAccount(account);
    await kernel.setCurrentAccount(account.cardNumber);

    final now = DateTime.now();
    await (await kernel.chaoxingStore(account.cardNumber)).save(
      ChaoxingSnapshot(
        fetchedAt: now,
        works: [
          ChaoxingWork(
            workId: 'near-deadline',
            title: '合成近期限作业',
            courseId: 'synthetic-course',
            courseName: '合成课程',
            status: ChaoxingWorkStatus.todo,
            dueAt: now.add(const Duration(hours: 12)),
          ),
          ChaoxingWork(
            workId: 'two-and-half-days',
            title: '合成两天半作业',
            courseId: 'synthetic-course',
            courseName: '合成课程',
            status: ChaoxingWorkStatus.todo,
            dueAt: now.add(const Duration(days: 2, hours: 12)),
          ),
          ChaoxingWork(
            workId: 'three-and-half-days',
            title: '合成三天半作业',
            courseId: 'synthetic-course',
            courseName: '合成课程',
            status: ChaoxingWorkStatus.todo,
            dueAt: now.add(const Duration(days: 3, hours: 12)),
          ),
          ChaoxingWork(
            workId: 'far-deadline',
            title: '合成远期限作业',
            courseId: 'synthetic-course',
            courseName: '合成课程',
            status: ChaoxingWorkStatus.todo,
            dueAt: now.add(const Duration(days: 6, hours: 12)),
          ),
        ],
      ),
    );
  } finally {
    await kernel.close();
  }
}

void main() {
  test(
    'independent CLI processes separate alert switches from account history',
    () async {
      final dir = await Directory('.dart_tool').createTemp('sjxufe-alerts-');
      addTearDown(() => dir.delete(recursive: true));
      const args = ['settings', 'alerts-status', '--cached'];
      final initial = await _runCli(dir, args);
      expect(initial.exitCode, isNot(0));
      expect(jsonDecode(initial.stdout as String)['error']['code'], 'not_logged_in');

      const owner = '2202500001';
      const other = '2202500002';
      final ledger = AlertState(
        account: owner,
        lastCheckAt: DateTime.utc(2026, 9, 22, 8),
        lastResult: '合成检查结果',
        gradeStatus: '合成成绩状态',
        gradeNames: const ['内部样本'],
      );
      final kernel = await AppKernel.open(dataDir: dir.path);
      try {
        final accounts = await kernel.accountRepository();
        for (final id in [owner, other]) {
          await accounts.saveAccount(Account(cardNumber: id, password: 'synthetic'));
        }
        await kernel.setCurrentAccount(other);
        await kernel.desktopAlertStateStore().write(ledger);
      } finally {
        await kernel.close();
      }

      const ownerArgs = [...args, '--account', owner];
      final disabled = await _runJson(dir, ownerArgs);
      expect(disabled['enabled'], isFalse);
      expect(disabled['status'], 'disabled');
      expect(disabled['lastResult'], ledger.lastResult);
      await _setPreference(dir, 'alerts_grade_enabled', 'true');
      final checked = await _runJson(dir, ownerArgs);
      expect(checked['status'], 'checked');
      expect(checked['statuses']['grade'], ledger.gradeStatus);
      expect(jsonEncode(checked), isNot(contains('内部样本')));
      final unseen = await _runJson(dir, args);
      expect(unseen['account'], other);
      expect(unseen['enabled'], isTrue);
      expect(unseen['status'], 'not_checked');
      expect(unseen['lastCheckAt'], isNull);
      expect(unseen['lastResult'], isNull);
      expect((unseen['statuses'] as Map).values, everyElement(isNull));
      await _setPreference(dir, 'alerts_grade_enabled', 'false');
      expect(await _runJson(dir, ownerArgs), disabled);

      final reopened = await AppKernel.open(dataDir: dir.path);
      try {
        final stored = await reopened.desktopAlertStateStore().read();
        expect(stored.toJson(), ledger.toJson());
      } finally {
        await reopened.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'independent CLI processes apply homework display and notice push prefs',
    () async {
      // Keep the fixture writable by both Flutter and the standalone CLI.
      final dataDir = await Directory('.dart_tool').createTemp(
        'sjxufe-cli-homework-prefs-process-',
      );
      addTearDown(() => dataDir.delete(recursive: true));

      await _seedSyntheticCache(dataDir);
      await _setPreference(dataDir, 'homework_deadline_threshold_days', '2');
      await _setPreference(dataDir, 'homework_deadline_before_threshold', 'hours');
      await _setPreference(
        dataDir,
        'homework_deadline_after_threshold',
        'daysAndHours',
      );
      await _setPreference(dataDir, 'chaoxing_notice_push_enabled', 'false');
      await _setPreference(dataDir, 'chaoxing_notice_push_interval_minutes', '30');

      final disabled = await _runJson(
        dataDir,
        ['settings', 'notice-push-status', '--cached'],
      );
      expect(disabled['enabled'], isFalse);
      expect(disabled['intervalMinutes'], 30);
      expect(disabled['status'], 'disabled');
      expect(disabled['lastCheckAt'], isNull);
      expect(disabled['lastNewCount'], isNull);

      await _setPreference(dataDir, 'chaoxing_notice_push_enabled', 'true');
      final enabled = await _runJson(
        dataDir,
        ['settings', 'notice-push-status', '--cached'],
      );
      expect(enabled['enabled'], isTrue);
      expect(enabled['intervalMinutes'], 30);
      expect(enabled['status'], 'not_checked');
      expect(enabled['lastCheckAt'], isNull);
      expect(enabled['lastNewCount'], isNull);

      final overview = await _runJson(dataDir, ['overview', '--cached']);
      final homework = (overview['cards'] as Map)['homework'] as Map;
      final works = {
        for (final work in (homework['data'] as Map)['works'] as List)
          work['key'] as String: work as Map,
      };
      final near = works['synthetic-course/near-deadline']!;
      final twoAndHalf = works['synthetic-course/two-and-half-days']!;
      final threeAndHalf = works['synthetic-course/three-and-half-days']!;
      final far = works['synthetic-course/far-deadline']!;

      expect(near['remainingText'], allOf(contains('小时'), isNot(contains('天'))));
      // The shared display rule compares complete days, not fractional days.
      expect(twoAndHalf['remainingText'],
          allOf(contains('小时'), isNot(contains('天'))));
      expect(threeAndHalf['remainingText'],
          allOf(contains('天'), contains('小时')));
      expect(far['remainingText'], allOf(contains('天'), contains('小时')));

      await _setPreference(dataDir, 'homework_deadline_threshold_days', '3');
      final updatedOverview = await _runJson(dataDir, ['overview', '--cached']);
      final updatedHomework = (updatedOverview['cards'] as Map)['homework'] as Map;
      final updatedWorks = {
        for (final work in (updatedHomework['data'] as Map)['works'] as List)
          work['key'] as String: work as Map,
      };
      expect(updatedWorks.keys, unorderedEquals(works.keys));
      for (final key in works.keys) {
        expect(updatedWorks[key]!['dueAt'], works[key]!['dueAt']);
      }
      expect(updatedWorks['synthetic-course/two-and-half-days']!['remainingText'],
          allOf(contains('小时'), isNot(contains('天'))));
      expect(updatedWorks['synthetic-course/three-and-half-days']!['remainingText'],
          allOf(contains('小时'), isNot(contains('天'))));
      expect(updatedWorks['synthetic-course/far-deadline']!['remainingText'],
          allOf(contains('天'), contains('小时')));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
