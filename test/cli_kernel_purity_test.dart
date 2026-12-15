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

  test('rules GUI and CLI use AppKernel operations, not the library implementation', () {
    final cli = File('${root.path}/lib/cli/commands/rules_commands.dart')
        .readAsStringSync();
    final gui = File('${root.path}/lib/features/rules/data/rules_repository.dart')
        .readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart')
        .readAsStringSync();

    expect(cli, contains('ctx.kernel.rulesCatalog('));
    expect(cli, contains('ctx.kernel.ruleMarkdown('));
    expect(cli, contains('ctx.kernel.ruleArticle('));
    expect(cli, isNot(contains('features/rules/data/')));
    expect(gui, contains('rulesLibraryProvider'));
    expect(gui, contains('AppKernel.instance.rulesLibrary('));
    expect(kernel, contains('Future<RulesCatalog> rulesCatalog('));
    expect(kernel, contains('Future<({String markdown, DocArticle article})> ruleArticle('));
  });

  test('student CLI reads student data through AppKernel', () {
    final source = File(root.path + '/lib/cli/commands/student_commands.dart')
        .readAsStringSync();
    expect(source, contains('ctx.kernel.readStudentInfo('));
    expect(source, contains('ctx.kernel.studentProfileSources('));
    expect(source, isNot(contains('features/ims/student_info/data/')));
    expect(source, isNot(contains('ctx.kernel.dataCenterRepository(')));
    expect(source, isNot(contains('ctx.kernel.accountAvatars(')));
  });

  test('AA CLI reads its composed ledger through AppKernel, not its store', () {
    final cli = File('${root.path}/lib/cli/commands/aa_commands.dart')
        .readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart')
        .readAsStringSync();
    expect(cli, contains('ctx.kernel.aaLedger(account)'));
    expect(cli, isNot(contains('application.store.loadLedger()')));
    expect(kernel, contains('Future<AaData> aaLedger(String account)'));
  });

  test('AA GUI and CLI share the kernel-assembled ledger reader', () {
    final provider = File(
      '${root.path}/lib/features/aa/data/aa_providers.dart',
    ).readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart')
        .readAsStringSync();
    expect(provider, contains('AppKernel.instance.aaApplication('));
    expect(provider, contains('ref.watch(aaApplicationProvider.future)'));
    expect(provider, contains('return application.readLedger();'));
    expect(provider, isNot(contains('store.loadLedger()')));
    expect(kernel, contains('(await aaApplication(account)).readLedger()'));
  });

  test('mail CLI uses the kernel and the shared domain error contract', () {
    final cli = File('${root.path}/lib/cli/commands/mail_commands.dart')
        .readAsStringSync();
    final guiProvider = File(
      '${root.path}/lib/features/my_mail/data/providers/my_mail_providers.dart',
    ).readAsStringSync();
    expect(cli, contains('ctx.kernel.myMailbox('));
    expect(cli, contains('features/my_mail/domain/my_mail_exception.dart'));
    expect(cli, isNot(contains('my_mail_remote_datasource.dart')));
    expect(guiProvider, contains('features/my_mail/domain/my_mail_exception.dart'));
    expect(guiProvider, contains('AppKernel.instance.myMailbox('));
  });

  test('CLI enrollment-year consumers use the shared offline student read', () {
    for (final path in [
      'lib/cli/commands/grades_commands.dart',
      'lib/cli/commands/curriculum_selection.dart',
    ]) {
      final source = File(root.uri.resolve(path).toFilePath()).readAsStringSync();
      expect(source, contains('ctx.kernel.readStudentInfo('), reason: path);
      expect(source, contains('offline: true'), reason: path);
      expect(source, isNot(contains('studentInfoRepository(')), reason: path);
      expect(source, isNot(contains('getCachedStudentInfo(')), reason: path);
    }
  });

  test('student GUI reads student data through the same AppKernel contract', () {
    final source = File(
      root.uri
          .resolve('lib/features/ims/student_info/presentation/student_info_screen.dart')
          .toFilePath(),
    ).readAsStringSync();
    expect(source, contains('AppKernel.instance.readStudentInfo('));
    expect(source, contains('ref.watch(currentAccountProvider)'));
    expect(source, isNot(contains('studentInfoRepositoryProvider.future')));
    expect(source, isNot(contains('repo.getStudentInfo(')));
  });

  test('GUI and CLI CAS flows share the kernel auth local data source', () {
    final provider = File(
      '${root.path}/lib/features/auth/data/providers/auth_local_datasource_provider.dart',
    ).readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart').readAsStringSync();
    expect(provider, contains('AppKernel.instance.authLocalDataSource()'));
    expect(provider, isNot(contains('authBoxProvider')));
    expect(kernel, contains('Future<AuthLocalDataSource> authLocalDataSource()'));
    expect(kernel, contains('final local = await authLocalDataSource();'));
  });

  test('course-selection CLI gets its application from the kernel', () {
    final path = root.uri.resolve('lib/cli/commands/course_selection_commands.dart').toFilePath();
    final source = File(path).readAsStringSync();
    expect(source, contains('ctx.kernel.courseSelectionApplication('));
    expect(source, isNot(contains('CourseSelectionRepository(')));
    expect(source, isNot(contains('CourseSelectionRemoteDataSource(')));
  });

  test('network CLI gets actionable device references from AppKernel', () {
    final source = File(
      '${root.path}/lib/cli/commands/network_commands.dart',
    ).readAsStringSync();
    expect(source, contains('ctx.kernel.networkSessionKey('));
    expect(source, contains('ctx.kernel.networkDeviceKey('));
    expect(source, isNot(contains('NetworkServiceRemoteDataSource')));
    expect(source, contains('network_service/domain/network_usage_snapshot.dart'));
    expect(source, isNot(contains('network_service/data/')));
  });

  test('net-fee GUI and CLI use the AppKernel checkout contract', () {
    final cli = File('${root.path}/lib/cli/commands/net_fee_commands.dart')
        .readAsStringSync();
    final guiProvider = File(
      '${root.path}/lib/features/net_fee/data/providers/net_fee_providers.dart',
    ).readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart').readAsStringSync();
    expect(cli, contains('ctx.kernel.netFeeCheckout('));
    expect(cli, contains('NetFeeCheckout checkout'));
    expect(cli, isNot(contains('net_fee_recharge_remote_datasource.dart')));
    expect(guiProvider, contains('Provider<NetFeeCheckout Function()>'));
    expect(kernel, contains('NetFeeCheckout netFeeCheckout('));
  });

  test('net-fee CLI depends on the shared domain error, not its datasource', () {
    final source = File('${root.path}/lib/cli/commands/net_fee_commands.dart')
        .readAsStringSync();
    expect(source, contains('features/net_fee/domain/net_fee_exception.dart'));
    expect(source, isNot(contains('features/net_fee/data/datasources/')));
    expect(source, contains('network_service/domain/network_service_failures.dart'));
    expect(source, isNot(contains('network_service/data/datasources/')));
  });

  test('transcript CLI depends on the shared domain error, not its datasource', () {
    final source = File(root.path + '/lib/cli/commands/transcript_commands.dart')
        .readAsStringSync();
    expect(source, contains('grades/domain/transcript_exception.dart'));
    expect(source, isNot(contains('grades/data/')));
  });

  test('read-credit CLI depends on the shared domain error, not its datasource', () {
    for (final path in [
      'lib/cli/commands/read_credit_commands.dart',
      'lib/cli/commands/cxstar_commands.dart',
      'lib/cli/commands/library_edu_commands.dart',
      'lib/cli/commands/ssp_commands.dart',
    ]) {
      final source = File(root.uri.resolve(path).toFilePath()).readAsStringSync();
      expect(source, contains('read_credit/domain/read_credit_exception.dart'), reason: path);
      expect(source, isNot(contains('read_credit/data/datasources/read_credit_api_remote_datasource.dart')), reason: path);
    }
    final datasource = File(
      root.uri.resolve('lib/features/read_credit/data/datasources/read_credit_api_remote_datasource.dart').toFilePath(),
    ).readAsStringSync();
    expect(datasource, contains('read_credit/domain/read_credit_exception.dart'));
    expect(datasource, isNot(contains('class ReadCreditApiException')));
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

  test('leave attachment compression is shared through AppKernel', () {
    final cli = File('${root.path}/lib/cli/commands/leave_commands.dart')
        .readAsStringSync();
    final gui = File(
      '${root.path}/lib/features/leave/presentation/leave_application_screen.dart',
    ).readAsStringSync();
    expect(cli, contains('ctx.kernel.prepareCompressedLeaveMaterial('));
    expect(
      gui,
      matches(r'AppKernel\.instance\s*\.prepareCompressedLeaveMaterial\('),
    );
    expect(gui, isNot(contains('await compressLeaveMaterial(')));
  });

  test('leave draft CLI uses the account-scoped kernel flow contract', () {
    final cli = File('${root.path}/lib/cli/commands/leave_draft_cli.dart')
        .readAsStringSync();
    final kernel = File('${root.path}/lib/kernel/app_kernel.dart')
        .readAsStringSync();
    final contract = File(
      '${root.path}/lib/features/leave/domain/leave_application_flow.dart',
    ).readAsStringSync();
    expect(cli, contains('ctx.kernel.leaveApplicationFlow(account: account)'));
    expect(cli, contains('final flow = await ctx.kernel.leaveApplicationFlow('));
    expect(cli, isNot(contains('features/leave/data/')));
    expect(cli, isNot(contains('LeaveApplicationDraftStore')));
    expect(cli, isNot(contains('LeaveApplicationGateway')));
    expect(cli, isNot(contains('LeaveApplicationRemoteDataSource')));
    expect(kernel, contains('Future<LeaveApplicationFlow> leaveApplicationFlow('));
    expect(contract, contains('Future<void> saveDraft(LeaveSavedDraft draft)'));
    expect(contract, contains('Future<LeaveSubmissionReceipt> submit('));
  });

  test('leave application GUI uses the same workflow seam as CLI', () {
    final gui = File(
      '${root.path}/lib/features/leave/presentation/leave_application_screen.dart',
    ).readAsStringSync();
    final provider = File(
      '${root.path}/lib/features/leave/data/providers/leave_application_providers.dart',
    ).readAsStringSync();
    expect(gui, contains('leaveApplicationFlowProvider.future'));
    expect(gui, contains('flow.uploadMaterial('));
    expect(gui, contains('flow.fetchMaterialPreview('));
    expect(gui, contains('flow.submit('));
    expect(gui, isNot(contains('leaveApplicationGatewayProvider')));
    expect(gui, isNot(contains('LeaveApplicationDraftStore')));
    expect(provider, contains('AppKernel.instance.leaveApplicationFlow('));
    expect(provider, contains('ref.watch(platformGuidProvider)'));
  });

  test('calendar CLI uses the kernel, not calendar data implementations', () {
    final source = File('${root.path}/lib/cli/commands/calendar_commands.dart')
        .readAsStringSync();
    expect(source, contains('ctx.kernel.wxcalArrangements('));
    expect(source, contains('ctx.kernel.refreshSchoolCalendarGrid('));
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

  test('体测 CLI 通过内核按账号查询，不直接传学号给数据源', () {
    final cli = File(root.path + '/lib/cli/commands/tice_commands.dart')
        .readAsStringSync();
    final kernel = File(root.path + '/lib/kernel/app_kernel.dart')
        .readAsStringSync();
    expect(cli, contains('ctx.kernel.ticeYearResult(account, requestedYear)'));
    expect(cli, isNot(contains('ticeRemoteDataSource.query(')));
    expect(kernel, contains('Future<TiceResult?> ticeYearResult(String account, int year)'));
    expect(kernel, contains('ticeRemoteDataSource.queryYears(profile.stuNum, years)'));
  });

  test('schedule GUI cache repository is assembled by AppKernel', () {
    final source = File(
      root.path + '/lib/features/ims/schedule/data/providers/live_class_providers.dart',
    ).readAsStringSync();
    expect(source, contains('AppKernel.instance.scheduleRepository()'));
    expect(source, isNot(contains('ScheduleCacheRepository(inner)')));
    expect(source, isNot(contains('scheduleRepositoryProvider.future')));
  });

  test('schedule CLI validation stays in the shared reschedule domain', () {
    final cli = File(
      '${root.path}/lib/cli/commands/schedule_commands.dart',
    ).readAsStringSync();
    final gui = File(
      '${root.path}/lib/features/ims/schedule/presentation/reschedule_editor_sheet.dart',
    ).readAsStringSync();
    final domain = File(
      '${root.path}/lib/features/ims/schedule/domain/reschedule.dart',
    ).readAsStringSync();
    expect(cli, contains('validateRescheduleRecord(record)'));
    expect(cli, isNot(contains('schedule/data/')));
    expect(gui, contains('validateRescheduleRecord(record)'));
    expect(domain, contains('String? validateRescheduleRecord(Reschedule record)'));
  });

  test('curriculum directory repositories are assembled by AppKernel', () {
    for (final entry in {
      'college': 'collegeRepository(account: account)',
      'major': 'majorRepository(account: account)',
    }.entries) {
      final source = File(
        root.path +
            '/lib/features/' +
            entry.key +
            '/data/providers/' +
            entry.key +
            '_repository_provider.dart',
      ).readAsStringSync();
      expect(source, contains('AppKernel.instance.' + entry.value));
      final typeName = entry.key[0].toUpperCase() + entry.key.substring(1);
      expect(
        source,
        isNot(contains(typeName + 'LocalDataSource(')),
        reason: entry.key,
      );
      expect(
        source,
        isNot(contains(typeName + 'RemoteDataSource(')),
        reason: entry.key,
      );
      expect(
        source,
        isNot(contains(typeName + 'Repository(')),
        reason: entry.key,
      );
    }
  });

  test('college and curriculum Hive providers open boxes through AppKernel', () {
    final providers = {
      'lib/features/college/data/providers/college_box_provider.dart':
          'AppKernel.instance.typedBox<College>(collegeBoxName)',
      'lib/features/major/data/providers/major_box_provider.dart':
          'AppKernel.instance.typedBox<Major>(majorBoxName)',
      'lib/features/ims/curriculum/data/providers/curriculum_box_provider.dart':
          'AppKernel.instance.typedBox<Curriculum>(curriculumBoxName)',
      'lib/features/ims/curriculum/data/providers/curriculum_terms_providers.dart':
          'AppKernel.instance.box(curriculumTermsBoxName)',
    };
    for (final entry in providers.entries) {
      final source = File(root.uri.resolve(entry.key).toFilePath())
          .readAsStringSync();
      expect(source, contains(entry.value), reason: entry.key);
      expect(source, isNot(contains('Hive.openBox')), reason: entry.key);
    }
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
