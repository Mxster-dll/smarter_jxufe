import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/core/storage/open_hive_box.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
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
  return p.join(flutterRoot, 'bin', 'cache', 'dart-sdk', 'bin',
      Platform.isWindows ? 'dart.exe' : 'dart');
}

Future<Map<String, dynamic>> _settings(
  String dart, Directory dir, List<String> args,
) => _cliData(dart, dir, ['settings', ...args]);

Future<Map<String, dynamic>> _cliData(
  String dart, Directory dir, List<String> args,
) async {
  final result = await Process.run(dart, [
    'bin/sjxufe.dart', ...args, '--data-dir', dir.path, '--json',
  ], stdoutEncoding: utf8, stderrEncoding: utf8);
  expect(result.exitCode, 0, reason: [result.stdout, result.stderr].join('\n'));
  expect(result.stderr, isEmpty);
  final envelope = jsonDecode(result.stdout as String) as Map;
  expect(envelope['ok'], isTrue);
  return envelope['data'] as Map<String, dynamic>;
}

void main() {
  test('access denied returns unavailable without disclosing local paths', () async {
    for (final format in ['--json', '--human']) {
      for (final verbose in [false, true]) {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runCli(
          ['status', format, if (verbose) '--verbose'],
          out: out,
          err: err,
          openKernel: ({dataDir, account}) async => throw const PathAccessException(
            'synthetic-private/MFA/account.hive',
            OSError('synthetic-os-error', 5),
          ),
        );
        expect(code, 6);
        expect('$out$err', isNot(contains('synthetic')));
        expect('$out$err', isNot(contains('account.hive')));
        if (format == '--json') {
          expect(jsonDecode(out.toString())['error']['code'], 'unavailable');
          expect(err.isEmpty, isTrue);
        } else {
          expect(err.toString(), contains('权限'));
        }
      }
    }
  });

  test('a failed Hive open has no second unhandled error', () async {
    Hive.init(null);
    await expectLater(
      openHiveBox<String>('not_initialized'),
      throwsA(isA<HiveError>()),
    );
  });

  test('a busy account box returns one sanitized CLI error and exit code 6',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-process-test-');
    final lockFile = File(p.join(dir.path, 'account.lock'));
    final hiveFile = File(p.join(dir.path, 'account.hive'));
    final lock = await lockFile.open(mode: FileMode.write);
    try {
      await lock.lock();
      final result = await Process.run(dart, [
        'bin/sjxufe.dart', 'status', '--data-dir', dir.path, '--json',
      ], stdoutEncoding: utf8, stderrEncoding: utf8);
      expect(result.exitCode, 6, reason: [result.stdout, result.stderr].join('\n'));
      expect(result.stderr, isEmpty);
      expect(result.stdout, isNot(contains('account.lock')));
      expect(result.stdout, isNot(contains(jsonEncode(dir.path).replaceAll('"', ''))));
      final envelope = jsonDecode(result.stdout as String) as Map;
      expect(envelope['ok'], isFalse);
      expect(envelope['command'], 'status');
      final error = envelope['error'] as Map;
      expect(error['code'], 'unavailable');
      expect(error['hint'], contains('--data-dir'));
      expect(await lockFile.exists(), isTrue);
      expect(await hiveFile.exists(), isFalse);
    } finally {
      await lock.close();
      // Only these two files can be created by the locked status invocation.
      for (final file in [hiveFile, lockFile]) {
        if (await file.exists()) await file.delete();
      }
      await dir.delete();
    }
  }, skip: !Platform.isWindows, timeout: const Timeout(Duration(minutes: 2)));

  test('new CLI processes use persisted preferences in the reminder plan',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-reminder-test-');
    addTearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    const plan = ['class-reminder-plan', '--cached'];
    final initial = await settings(plan);
    expect(initial['status'], 'no_account');
    expect(initial['leadMinutes'], 30);
    expect(initial['reminders'], isNull);

    await settings(['set', 'class_reminder_lead_minutes', '45']);
    await settings(['set', 'class_reminder_enabled', 'false']);

    final disabled = await settings(plan);
    expect(disabled['status'], 'disabled');
    expect(disabled['leadMinutes'], 45);
    expect(disabled['reminders'], isEmpty);
    expect(disabled['previewOnly'], isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes expose appearance choices and persisted theme prefs',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-theme-test-');
    addTearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    final initial = await settings(['show', '--cached']);
    expect(initial['themeMode'], 'system');
    expect(initial['themeAccent'], 'campusRed');
    expect(initial['themeModeOptions'], ['system', 'light', 'dark']);
    expect(initial['themeAccentOptions'], [
      'campusRed', 'blue', 'purple', 'stoneBlue', 'graphite',
    ]);
    expect(initial['themeModeOptionDetails'], [
      {'id': 'system', 'label': '跟随系统', 'description': '随系统的深色 / 浅色设置自动切换'},
      {'id': 'light', 'label': '浅色', 'description': '始终使用浅色外观'},
      {'id': 'dark', 'label': '深色', 'description': '始终使用深色外观'},
    ]);
    expect(initial['themeAccentOptionDetails'], [
      {'id': 'campusRed', 'label': '校红'},
      {'id': 'blue', 'label': '蓝'},
      {'id': 'purple', 'label': '紫'},
      {'id': 'stoneBlue', 'label': '石青'},
      {'id': 'graphite', 'label': '深灰'},
    ]);

    await settings(['set', 'theme_accent', 'stoneBlue']);
    await settings(['set', 'theme_mode', 'dark']);
    final changed = await settings(['show', '--cached']);
    expect(changed['themeMode'], 'dark');
    expect(changed['themeAccent'], 'stoneBlue');
    expect(changed['themeModeOptionDetails'], initial['themeModeOptionDetails']);
    expect(changed['themeAccentOptionDetails'], initial['themeAccentOptionDetails']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes preserve background settings and report a missing file',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-background-process-test-');
    addTearDown(() => dir.delete(recursive: true));
    final image = File(p.join(dir.path, 'background-synthetic.png'));
    // The preference contract checks existence, not image decoding.
    await image.writeAsBytes([0, 1, 2, 3]);

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    await settings(['set', 'background_app_image', image.path]);
    await settings(['set', 'background_overlay_alpha', '0.72']);
    await settings(['set', 'background_blur', '12']);

    final summary = await settings(['show', '--cached']);
    expect(summary['background'], {
      'hasAppImage': true,
      'hasSplashImage': false,
      'overlayAlpha': 0.72,
      'lightOverlayAlpha': 0.72,
      'darkOverlayAlpha': 0.72,
      'blur': 12,
    });
    expect(jsonEncode(summary), isNot(contains(p.basename(image.path))));

    final before = await settings(['background', '--cached']);
    expect(before['appImagePath'], image.path);
    expect(before['appImageStatus'], 'present');
    expect(before['splashImageStatus'], 'not_set');

    final moved = await image.rename('${image.path}.moved');
    final after = await settings(['background', '--cached']);
    expect(after['appImagePath'], image.path);
    expect(after['appImageStatus'], 'unavailable');

    await settings(['set', 'background_app_image', 'none']);
    final cleared = await settings(['background', '--cached']);
    expect(cleared['appImagePath'], isNull);
    expect(cleared['appImageStatus'], 'not_set');
    expect(await moved.exists(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes distinguish saved bottom navigation from runtime availability',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-bottom-nav-test-');
    addTearDown(() => dir.delete(recursive: true));

    await _settings(dart, dir, ['set', 'bottom_nav_items', 'schedule,home']);
    await _settings(dart, dir, ['set', 'bottom_nav_left', 'none']);

    final shown = await _settings(dart, dir, ['show', '--cached']);
    expect(shown['bottomNav'], {
      'items': ['schedule', 'home'],
      'sides': {'left': null, 'right': 'settings'},
    });
    expect(shown['bottomNavAvailability'], {
      'status': 'disabled',
      'description': '底部导航栏目前停用，已保存的配置暂不生效。',
    });

    final human = await Process.run(dart, [
      'bin/sjxufe.dart', 'settings', 'show', '--cached',
      '--data-dir', dir.path, '--human',
    ], stdoutEncoding: utf8, stderrEncoding: utf8);
    expect(human.exitCode, 0, reason: [human.stdout, human.stderr].join('\n'));
    expect(human.stderr, isEmpty);
    expect(human.stdout, contains('底部导航栏目前停用，已保存的配置暂不生效。'));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes apply persisted calendar and schedule display preferences',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-display-test-');
    addTearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    await settings(['set', 'calendar_badge_style', 'cornerTag']);
    await settings(['set', 'calendar_always_show_military', 'true']);
    await settings(['set', 'calendar_filter_by_category', 'false']);
    await settings(['set', 'schedule_show_saturday', 'false']);
    await settings(['set', 'schedule_show_sunday', 'false']);
    await settings(['set', 'schedule_show_grid_lines', 'false']);

    final calendar = await settings(['calendar-display', '--cached']);
    expect(calendar['preferences'], {
      'badgeStyle': 'cornerTag',
      'alwaysShowMilitary': true,
      'filterByCategory': false,
    });
    expect(calendar['categoryFilter'], {
      'studentGroup': null,
      'excludesStaffEvents': false,
      'label': '未按人群过滤官方事件',
    });

    final schedule = await settings(['schedule-display', '--cached']);
    expect(schedule['preferences'], {
      'showSaturday': false,
      'showSunday': false,
      'showGridLines': false,
    });
    expect(schedule['status'], 'no_account');
    expect(schedule['weekendVisibility'], contains('有课的周仍照常显示'));
    expect(schedule['weekendCourseCounts'], isNull);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('new CLI processes expose window style choices and persisted tray prefs',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-window-test-');
    addTearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    final initial = await settings(['show', '--cached']);
    expect(initial['windowBar'], {
      'buttonsStyle': 'windows', 'swapSides': false,
      'buttonsOnLeft': false, 'closeToTray': true,
    });
    expect(initial['windowBarOptions'], [
      {
        'id': 'windows',
        'label': 'Windows 风格',
        'description': '右上角三个矩形按钮，悬停高亮、关闭键变红',
        'defaultButtonsOnLeft': false,
      },
      {
        'id': 'mac',
        'label': 'macOS 风格',
        'description': '三个圆形指示灯（红 / 黄 / 绿），默认排在左边',
        'defaultButtonsOnLeft': true,
      },
    ]);

    await settings(['set', 'window_buttons_style', 'mac']);
    final mac = await settings(['show', '--cached']);
    expect(mac['windowBar'], {
      'buttonsStyle': 'mac', 'swapSides': false,
      'buttonsOnLeft': true, 'closeToTray': true,
    });

    await settings(['set', 'window_swap_sides', 'true']);
    await settings(['set', 'window_close_to_tray', 'false']);
    final changed = await settings(['show', '--cached']);
    expect(changed['windowBar'], {
      'buttonsStyle': 'mac', 'swapSides': true,
      'buttonsOnLeft': false, 'closeToTray': false,
    });
    expect(changed['windowBarOptions'], initial['windowBarOptions']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes preserve home layout and appearance preferences',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-home-appearance-test-');
    addTearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> settings(List<String> args) =>
        _settings(dart, dir, args);

    await settings(['set', 'home_layout', 'sidebar']);
    await settings(['set', 'home_sidebar_side', 'right']);
    await settings(['set', 'home_auto_collapse_sidebar', 'true']);
    await settings(['set', 'home_card_style', 'both']);
    await settings(['set', 'home_card_gap', '16']);
    await settings(['set', 'home_card_radius', '24']);
    await settings(['set', 'home_sidebar_card_shadow', 'false']);
    await settings(['set', 'home_content_card_shadow', 'true']);
    await settings(['set', 'home_content_card_glass', 'true']);
    await settings(['set', 'home_card_glass_blur', '12']);

    final shown = await settings(['show', '--cached']);
    expect(shown['homeLayout'], 'sidebar');
    expect(shown['homeAppearance'], {
      'sidebarSide': 'right',
      'autoCollapseSidebar': true,
      'cardStyle': 'both',
      'cardGap': 16,
      'cardRadius': 24,
      'sidebarCardShadow': false,
      'contentCardShadow': true,
      'sidebarCardGlass': false,
      'contentCardGlass': true,
      'cardGlassBlur': 12,
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('new CLI processes preserve homework countdown and notice push prefs',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-homework-prefs-test-');
    addTearDown(() => dir.delete(recursive: true));

    for (final (key, value) in const [
      ('homework_deadline_threshold_days', '5'),
      ('homework_deadline_before_threshold', 'hours'),
      ('homework_deadline_after_threshold', 'daysAndHours'),
      ('chaoxing_notice_push_enabled', 'true'),
      ('chaoxing_notice_push_interval_minutes', '60'),
    ]) {
      await _settings(dart, dir, ['set', key, value]);
    }

    final shown = await _settings(dart, dir, ['show', '--cached']);
    expect(shown['homeworkDeadline'], {
      'thresholdDays': 5,
      'beforeThreshold': 'hours',
      'afterThreshold': 'daysAndHours',
    });
    expect(shown['chaoxingNoticePush'], {'enabled': true, 'intervalMinutes': 60});
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new CLI processes preserve the library education answer mode',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-library-mode-test-');
    addTearDown(() => dir.delete(recursive: true));

    await _settings(dart, dir, ['set', 'library_edu_answer_mode', 'backdoor']);
    final shown = await _settings(dart, dir, ['show', '--cached']);
    expect(shown['libraryEducationAnswerMode'], 'backdoor');
    expect(shown['libraryEducationAnswerModeOptions'], [
      {
        'id': 'normal',
        'label': '公共模式',
        'description': '与网页一致:自己作答,提交后看对错与解析',
      },
      {
        'id': 'backdoor',
        'label': '后门模式',
        'description': '题库优先;可一键探底,逐题收集正确答案',
      },
    ]);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('new CLI processes preserve library sync opt-in without uploading',
      () async {
    final dart = _standaloneDart();
    final dir = await Directory.systemTemp.createTemp('sjxufe-library-sync-test-');
    addTearDown(() => dir.delete(recursive: true));
    Future<Map<String, dynamic>> sync(List<String> args) =>
        _cliData(dart, dir, ['library-sync', ...args]);
    const status = ['local-status', '--cached'];
    const unknownGuiActions = {
      'toggleAutomaticSync': null,
      'upload': null,
      'restore': null,
      'clear': null,
    };

    final guest = await sync(status);
    expect(guest['enabled'], isFalse);
    expect(guest['comparisonAccountScope'], 'no_account');
    expect(guest['guiCurrentAccount'], containsPair('sessionUnavailable', true));
    expect(guest['guiActions'], unknownGuiActions);
    expect(guest['actionCommands'], isEmpty);

    const account = Account(cardNumber: '2202500001', password: 'Test123456');
    final kernel = await AppKernel.open(dataDir: dir.path);
    try {
      await (await kernel.accountRepository()).saveAccount(account);
      await kernel.setCurrentAccount(account.cardNumber);
    } finally {
      await kernel.close();
    }

    final preview = await sync(['enable', '--cached']);
    expect(preview['confirmation'], '--confirm-disclosure');
    expect((await sync(status))['enabled'], isFalse);

    await sync(['enable', '--confirm-disclosure']);
    final enabled = await sync(status);
    expect(enabled['enabled'], isTrue);
    expect(enabled['comparisonAccountScope'], 'current_account');
    expect(enabled['guiActions'], unknownGuiActions);
    expect(
      enabled['actionCommands'],
      containsPair('toggleAutomaticSync', 'sjxufe library-sync disable'),
    );
    expect(enabled['lastUploadedAt'], isNull);
    expect(enabled['lastUploadResult'], isNull);
    expect(enabled['dailyAutomaticUploads'], 0);

    await sync(['disable']);
    final disabled = await sync(status);
    expect(disabled['enabled'], isFalse);
    expect(disabled['lastUploadResult'], isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
