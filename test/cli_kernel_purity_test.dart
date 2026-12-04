/// **纯 Dart 守卫**：`bin/` 与 `lib/kernel/` 的 import 闭包里，一个 Flutter/插件
/// 依赖都不许出现（2026-11-04 · CLI 第一批）。
///
/// 守的是什么：`dart run bin/sjxufe.dart` 跑在**纯 Dart VM** 上。只要闭包里出现
/// `package:flutter/...`（哪怕只为了 `debugPrint`）或者任何一个「靠 Flutter 插件
/// 才能跑」的包（`hive_flutter` / `path_provider` / `url_launcher` …），
/// 编译期就会以 `Dart library 'dart:ui' is not available on this platform` 失败
/// —— 而**这条失败在 GUI 侧完全看不出来**（GUI 里 flutter 永远在）。
///
/// 实测代价（2026-11-04）：CLI 第一批开工前，这个闭包里有 **26 条**耦合边
/// （`hive_flutter` 16 条 + `flutter/foundation` 的 `debugPrint` 6 条 + `BuildContext`
/// 1 条 + `Color/IconData` …）。改造后归零，本测负责让它**保持**归零：
/// 任何人以后往数据层里 `import 'package:flutter/foundation.dart'` 都会被这条测试拦下。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 这些前缀**一旦进闭包就说明 CLI 编译不过**。
const List<String> _forbiddenPrefixes = [
  'dart:ui',
  'package:flutter/',
  'package:flutter_',
  'package:hive_flutter/',
  'package:path_provider/',
  'package:url_launcher/',
  'package:file_picker/',
  'package:image_picker/',
  'package:flutter_local_notifications/',
  'package:pdfrx/',
  'package:flutter_inappwebview/',
];

/// 允许出现在闭包里的「第三方纯 Dart 包」不限（只黑名单上面那族）。

void main() {
  final root = Directory.current;

  test('course-selection CLI gets its application from the kernel', () {
    final path = root.uri.resolve('lib/cli/commands/course_selection_commands.dart').toFilePath();
    final source = File(path).readAsStringSync();
    expect(source, contains('ctx.kernel.courseSelectionApplication('));
    expect(source, isNot(contains('CourseSelectionRepository(')));
    expect(source, isNot(contains('CourseSelectionRemoteDataSource(')));
  });

  test('ehall CLI uses the kernel contract, not portal data implementations', () {
    final source = File(root.path + '/lib/cli/commands/ehall_commands.dart')
        .readAsStringSync();
    expect(source, contains('kernel.ehallRequestTarget(url)'));
    expect(source, contains('kernel.ehallDefaultMaxBodyBytes'));
    expect(source, contains('kernel.ehallPortalHomeUrl'));
    expect(source, isNot(contains('features/ehall/data/')));
    expect(source, isNot(contains('EhallHttpClient')));
  });

  test('browser CLI adapters depend on AppKernel, not feature data implementations', () {
    final files = [
      'lib/cli/ehall_browser_command.dart',
      'lib/cli/chaoxing_browser_command.dart',
    ];
    final offenders = <String>[];
    for (final path in files) {
      final source = File('${root.path}/$path').readAsStringSync();
      if (RegExp(
        r'''^\s*import\s+['"]package:smarter_jxufe/features/.*/data/''',
        multiLine: true,
      ).hasMatch(source)) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Browser session construction and lifecycle belong to AppKernel; '
          'CLI adapters should consume its interface only.\n${offenders.join('\n')}',
    );
  });

  test('leave GUI and CLI adapters obtain remote records through AppKernel', () {
    final cli = File('${root.path}/lib/cli/commands/leave_commands.dart')
        .readAsStringSync();
    final gui = File(
      '${root.path}/lib/features/leave/data/providers/leave_providers.dart',
    ).readAsStringSync();
    expect(cli, contains('ctx.kernel.leaveListPage('));
    expect(cli, contains('ctx.kernel.leaveDetail('));
    expect(cli, isNot(contains('leaveRemoteDataSource')));
    expect(cli, isNot(contains('features/leave/data/')));
    expect(gui, contains('AppKernel.instance.leaveList('));
    expect(gui, isNot(contains('ds.fetchList(')));
  });

  test('calendar CLI uses the kernel, not calendar data implementations', () {
    final source = File('${root.path}/lib/cli/commands/calendar_commands.dart')
        .readAsStringSync();
    expect(source, contains('ctx.kernel.wxcalArrangements('));
    expect(source, contains('ctx.kernel.fetchSchoolCalendar('));
    expect(source, isNot(contains('features/school_calendar/data/')));
    expect(source, isNot(contains('WxcalRepository')));
  });

  test('schedule, fitness and public-query CLI share calendar access via kernel', () {
    final paths = [
      'lib/cli/commands/schedule_commands.dart',
      'lib/cli/commands/tice_commands.dart',
      'lib/cli/commands/public_query_commands.dart',
    ];
    for (final path in paths) {
      final source = File('${root.path}/$path').readAsStringSync();
      expect(source, contains('AppKernel.offlineSemesterTerms()'), reason: path);
      expect(source, isNot(contains('features/school_calendar/data/')), reason: path);
      expect(source, isNot(contains('wxcalOfflineToDomain')), reason: path);
    }
    final schedule = File('${root.path}/lib/cli/commands/schedule_commands.dart')
        .readAsStringSync();
    expect(schedule, contains('ctx.kernel.fetchSchoolCalendar('));
    expect(schedule, isNot(contains('schoolCalendarRepository.fetchCalendar(')));
  });

  test('bin/ 与 lib/kernel/ 的 import 闭包里没有 Flutter/插件依赖', () {
    final entries = <String>[
      for (final f in Directory('${root.path}/bin').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart')) f.path,
      for (final f
          in Directory('${root.path}/lib/kernel').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart')) f.path,
    ];
    expect(entries, isNotEmpty, reason: 'bin/ 与 lib/kernel/ 都要有入口文件');

    final visited = <String>{};
    final violations = <String>[];
    final queue = <String>[...entries];

    while (queue.isNotEmpty) {
      final path = queue.removeLast();
      if (!visited.add(path)) continue;
      final file = File(path);
      if (!file.existsSync()) continue;
      final text = file.readAsStringSync();
      final imports = RegExp(
        r"""^\s*(?:import|export|part)\s+['"]([^'"]+)['"]""",
        multiLine: true,
      ).allMatches(text);
      for (final m in imports) {
        final uri = m.group(1)!;
        if (_forbiddenPrefixes.any(uri.startsWith)) {
          violations.add(
            '${path.substring(root.path.length + 1)}  →  $uri',
          );
          continue;
        }
        if (uri.startsWith('package:smarter_jxufe/')) {
          queue.add(
            '${root.path}/lib/${uri.substring('package:smarter_jxufe/'.length)}',
          );
        } else if (!uri.contains(':')) {
          queue.add('${file.parent.path}/$uri');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          '这些 import 会让 `dart run bin/sjxufe.dart` 编译失败（dart:ui 不存在）。\n'
          '改法见 docs/agents/55-CLI入口与内核.md：\n'
          '  · 诊断输出用 `core/logging/app_log.dart` 的 appLog（别用 debugPrint）\n'
          '  · Hive 用 `package:hive/hive.dart`（只有启动器才能用 hive_flutter）\n'
          '  · 需要上下文的逻辑（如 MFA 弹窗）改成注册位，由 main.dart 注入\n'
          '违规清单：\n${violations.join('\n')}',
    );
  });

  test('数据层不再 import hive_flutter（只有 HiveInitializer 例外）', () {
    final offenders = <String>[];
    for (final f in Directory('${root.path}/lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final rel = f.path.substring(root.path.length + 1).replaceAll('\\', '/');
      if (rel.endsWith('core/storage/hive_initializer.dart')) continue;
      final text = f.readAsStringSync();
      if (text.contains("import 'package:hive_flutter/hive_flutter.dart';")) {
        offenders.add(rel);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '`hive_flutter` 只为 `Hive.initFlutter` 而存在，数据层用不着它；'
          '换成 `package:hive/hive.dart` 行为完全一致，但 CLI 就能编译。\n'
          '违规清单：\n${offenders.join('\n')}',
    );
  });
}
