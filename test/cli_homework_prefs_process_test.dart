import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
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
  test('independent CLI processes keep campus, map and default building separate', () async {
    final dir = await Directory('.dart_tool').createTemp('sjxufe-campus-prefs-');
    addTearDown(() => dir.delete(recursive: true));
    const building = {
      'campusCode': '3', 'campusName': '示例校区',
      'buildingCode': '35', 'buildingName': '示例教学楼',
    };
    const show = ['settings', 'show', '--cached'];
    await _setPreference(dir, 'my_campus', 'mailu');
    await _setPreference(dir, 'campus_map_style', 'dark');
    await _setPreference(dir, 'public_query_default_building', jsonEncode(building));
    final saved = await _runJson(dir, show);
    expect(saved['myCampus'], 'mailu');
    expect(saved['myCampusSource'], 'manual');
    expect(saved['campusMapStyle'], 'dark');
    expect(saved['publicQueryDefaultBuilding'], building);

    await _setPreference(dir, 'my_campus', 'none');
    final cleared = await _runJson(dir, show);
    expect(cleared, containsPair('myCampus', null));
    expect(cleared, containsPair('myCampusSource', null));
    expect(cleared['campusMapStyle'], 'dark');
    expect(cleared['publicQueryDefaultBuilding'], building);
    await _setPreference(dir, 'campus_map_style', 'follow-theme');
    await _setPreference(dir, 'public_query_default_building', 'none');
    final restored = await _runJson(dir, show);
    expect(restored, containsPair('campusMapStyle', null));
    expect(restored, containsPair('publicQueryDefaultBuilding', null));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('independent CLI processes preserve alert thresholds and manual expiry', () async {
    final dir = await Directory('.dart_tool').createTemp('sjxufe-alert-prefs-');
    addTearDown(() => dir.delete(recursive: true));
    const show = ['settings', 'show', '--cached'];
    for (final key in ['electricity', 'net_fee', 'grade_score', 'rank', 'tice', 'volunteer']) {
      await _setPreference(dir, 'alerts_${key}_enabled', 'true');
    }
    await _setPreference(dir, 'alerts_electricity_mode', 'd');
    await _setPreference(dir, 'alerts_electricity_threshold', '13.5');
    await _setPreference(dir, 'alerts_electricity_days_threshold', '1.5');
    await _setPreference(dir, 'alerts_net_fee_days', '7');
    const expiry = 'alerts_net_fee_manual_expire_on';
    await _setPreference(dir, expiry, '2028-02-29');
    final invalid = await _runCli(dir, ['settings', 'set', expiry, '2027-02-29']);
    expect(invalid.exitCode, 2);
    final data = await _runJson(dir, show);
    expect(data['alertsAnyEnabled'], isTrue);
    final saved = data['alerts'] as Map;
    expect(saved, {
      'electricityEnabled': true, 'electricityMode': 'd', 'electricityThreshold': 13.5,
      'electricityDaysThreshold': 1.5, 'netFeeEnabled': true, 'netFeeDays': 7,
      'netFeeManualExpireOn': '2028-02-29', 'gradeEnabled': false,
      'gradeScoreEnabled': true, 'rankEnabled': true, 'ticeEnabled': true,
      'volunteerEnabled': true,
    });
    await _setPreference(dir, expiry, 'none');
    expect((await _runJson(dir, show))['alerts'], {...saved, 'netFeeManualExpireOn': ''});
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('independent CLI processes share AI limits and reject out-of-range writes', () async {
    final dir = await Directory('.dart_tool').createTemp('sjxufe-ai-prefs-');
    addTearDown(() => dir.delete(recursive: true));
    const key = 'ai_max_tool_rounds';
    const show = ['settings', 'show', '--cached'];
    expect((await _runJson(dir, show))['ai']['maxToolRounds'], kAiDefaultMaxToolRounds);
    await _setPreference(dir, 'ai_floating_ball', 'false');
    for (final (limit, invalid) in [
      (kAiMinToolRounds, kAiMinToolRounds - 1),
      (kAiMaxToolRoundsLimit, kAiMaxToolRoundsLimit + 1),
    ]) {
      await _setPreference(dir, key, '$limit');
      final rejected = await _runCli(dir, ['settings', 'set', key, '$invalid']);
      expect(rejected.exitCode, 2);
      expect(jsonDecode(rejected.stdout as String)['error']['code'], 'usage');
      final ai = (await _runJson(dir, show))['ai'];
      final profiles = await _runJson(dir, ['ai', 'profiles', '--cached']);
      for (final prefs in [ai, profiles]) {
        expect(prefs['maxToolRounds'], limit);
        expect(prefs['floatingBall'], isFalse);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test(
    'independent CLI processes separate alert switches from account history',
    () async {
      final dir = await Directory('.dart_tool').createTemp('sjxufe-alerts-');
      addTearDown(() => dir.delete(recursive: true));
      const args = ['settings', 'alerts-status', '--cached'];
      final initial = await _runJson(dir, args);
      expect(initial['account'], isNull);
      expect(initial['enabled'], isFalse);
      expect((initial['enabledByType'] as Map).values, everyElement(isFalse));
      expect(initial['status'], 'disabled');
      expect(initial['lastCheckAt'], isNull);
      expect(initial['lastResult'], isNull);
      expect((initial['statuses'] as Map).values, everyElement(isNull));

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
      expect((disabled['enabledByType'] as Map).values, everyElement(isFalse));
      expect(disabled['status'], 'disabled');
      expect(disabled['lastResult'], ledger.lastResult);
      await _setPreference(dir, 'alerts_grade_enabled', 'true');
      final checked = await _runJson(dir, ownerArgs);
      expect(checked['enabledByType'], {
        'electricity': false, 'netFee': false, 'grade': true, 'gradeScore': false,
        'rank': false, 'tice': false, 'volunteer': false,
      });
      expect(checked['status'], 'checked');
      expect(checked['statuses']['grade'], ledger.gradeStatus);
      expect(jsonEncode(checked), isNot(contains('内部样本')));
      final unseen = await _runJson(dir, args);
      expect(unseen['account'], other);
      expect(unseen['enabledByType'], checked['enabledByType']);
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
