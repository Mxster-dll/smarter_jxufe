import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

String _standaloneDart() {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages =
      (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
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

Future<Map<String, dynamic>> _settings(
  Directory dataDir,
  List<String> args,
) async {
  // Always execute this checkout, not an externally supplied older binary.
  final result = await Process.run(
    _standaloneDart(),
    [
      'bin/sjxufe.dart',
      'settings',
      ...args,
      '--data-dir',
      dataDir.path,
      '--json',
    ],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  expect(result.stderr, isEmpty);
  final envelope = jsonDecode(result.stdout as String) as Map;
  expect(envelope['ok'], isTrue);
  return envelope['data'] as Map<String, dynamic>;
}

Future<void> _withGuiStores(
  Directory dataDir,
  Future<void> Function(
    HomeworkDeadlinePrefsStore homework,
    ChaoxingNoticePushPrefsStore push,
  )
  action,
) async {
  final kernel = await AppKernel.open(dataDir: dataDir.path);
  // These are the persistent stores used by the settings/homework providers.
  // No preview values, persistence overrides, runtime providers or accounts.
  final homework = HomeworkDeadlinePrefsStore();
  final push = ChaoxingNoticePushPrefsStore();
  try {
    await homework.ensureLoaded();
    await push.ensureLoaded();
    await action(homework, push);
  } finally {
    homework.dispose();
    push.dispose();
    await kernel.close();
  }
}

void main() {
  test(
    'homework and push preferences survive GUI to CLI and CLI to GUI handoff',
    () async {
      final dataDir = await Directory(
        '.dart_tool',
      ).createTemp('homework-push-gui-bridge-');
      addTearDown(() => dataDir.delete(recursive: true));

      await _withGuiStores(dataDir, (homework, push) async {
        await homework.save(
          const HomeworkDeadlinePrefs(
            thresholdDays: 2,
            beforeThreshold: HomeworkDeadlineFormat.hours,
            afterThreshold: HomeworkDeadlineFormat.daysAndHours,
          ),
        );
        await push.save(
          const ChaoxingNoticePushConfig(enabled: true, intervalMinutes: 30),
        );
      });

      // The GUI kernel and all its boxes are closed before a child opens Hive.
      final saved = await _settings(dataDir, ['show', '--cached']);
      expect(saved['homeworkDeadline'], {
        'thresholdDays': 2,
        'beforeThreshold': 'hours',
        'afterThreshold': 'daysAndHours',
      });
      expect(saved['chaoxingNoticePush'], {
        'enabled': true,
        'intervalMinutes': 30,
      });

      // Change only one field per store: sibling fields must survive read/modify/write.
      await _settings(dataDir, [
        'set',
        'homework_deadline_threshold_days',
        '7',
      ]);
      await _settings(dataDir, [
        'set',
        'chaoxing_notice_push_enabled',
        'false',
      ]);

      // Recreate the real GUI stores, rather than reading their old memory cache.
      await _withGuiStores(dataDir, (homework, push) async {
        expect(homework.value.thresholdDays, 7);
        expect(homework.value.beforeThreshold, HomeworkDeadlineFormat.hours);
        expect(
          homework.value.afterThreshold,
          HomeworkDeadlineFormat.daysAndHours,
        );
        expect(push.config.enabled, isFalse);
        expect(push.config.safeIntervalMinutes, 30);
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
