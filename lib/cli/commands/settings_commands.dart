/// Read and explicitly update the preference subset shared with GUI settings.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs_storage.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_layout.dart';
import 'package:smarter_jxufe/features/ims/auth/domain/ims_token_refresh.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_reminder_lead.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_start_reminder.dart'
    show ClassReminderPlanStatus, classReminderHorizonDays;
import 'package:smarter_jxufe/features/platform_guid/data/platform_guid_store.dart';
import 'package:smarter_jxufe/features/school_calendar/data/calendar_prefs_storage.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart' show KernelAuthError;

class SettingsCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => const CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_app_settings',
      description: '读取 GUI 共用的外观、窗口与托盘、主页、底部导航、校区及地图风格、校历与课表显示、上课提醒、作业倒计时、入馆教育答题模式、AI、通知预警和学习通推送偏好；不会返回密钥。',
      parameters: {'type': 'object', 'properties': {}},
    ),
    requiresAccount: false,
    cachedByDefault: true,
    invocation: emptyCliAiToolInvocation,
  );

  @override
  String get name => 'settings';

  @override
  String get summary => '查看或修改共用偏好，或读取预警和教务会话状态';

  @override
  String get usage =>
      'sjxufe settings [show|background|set KEY VALUE]\n'
      'sjxufe settings home-grid [show [--cols N]|apply --stdin|reset --force]\n'
      'sjxufe settings guid [status|set --stdin|clear --force]\n'
      'sjxufe settings alerts-status [--account ID] [--cached]\n'
      'sjxufe settings alerts-check [--account ID]\n'
      'sjxufe settings class-reminder-plan [--account ID] [--cached]\n'
      'sjxufe settings notice-push-status [--account ID] [--cached]\n'
      'sjxufe settings ims-session [status|refresh] [--account ID]\n'
      '  alerts-status / notice-push-status 只读本机桌面账本，不执行检查或发送通知\n'
      '  alerts-check 在线预览已开启的预警；全关闭时跳过，不发送通知或更新预警账本\n'
      '  class-reminder-plan 离线预览课前提醒，不读取或修改系统排期\n'
      '  ims-session 默认只读本地状态；refresh 先探活，非健康才换票\n'
      '  background 显式查看本地图片路径；show 不输出路径\n'
      '  home-grid show 返回已保存的布局和服务目录；--cols 1..$kHomeGridMaxColumns 另返回按该列数排出的布局\n'
      '  home-grid apply 从 stdin 读一行 v1 布局 JSON（cols 与 tiles）；reset 删除自定义布局\n'
      '  guid status 仅返回配置状态和前 8 位掩码；set 从 stdin 读取 {"guid":"..."}，clear 需 --force\n'
      '  keys: theme_mode, theme_accent, home_layout, my_campus, public_query_default_building, ai_floating_ball, ai_max_tool_rounds\n'
      '        window_buttons_style, window_swap_sides, window_close_to_tray\n'
      '        campus_map_style\n'
      '        home_sidebar_side, home_auto_collapse_sidebar, home_card_style, home_card_gap, home_card_radius\n'
      '        home_sidebar_card_shadow, home_content_card_shadow, home_sidebar_card_glass, home_content_card_glass, home_card_glass_blur\n'
      '        background_app_image, background_splash_image, background_overlay_alpha, background_blur\n'
      '        schedule_show_saturday, schedule_show_sunday, schedule_show_grid_lines\n'
      '        class_reminder_enabled, class_reminder_lead_minutes\n'
      '        bottom_nav_items, bottom_nav_left, bottom_nav_right\n'
      '        calendar_badge_style, calendar_always_show_military, calendar_filter_by_category\n'
      '        homework_deadline_threshold_days, homework_deadline_before_threshold, homework_deadline_after_threshold\n'
      '        alerts_electricity_enabled, alerts_electricity_mode, alerts_electricity_threshold, alerts_electricity_days_threshold\n'
      '        alerts_net_fee_enabled, alerts_net_fee_days, alerts_net_fee_manual_expire_on\n'
      '        alerts_grade_enabled, alerts_grade_score_enabled, alerts_rank_enabled, alerts_tice_enabled, alerts_volunteer_enabled\n'
      '        chaoxing_notice_push_enabled, chaoxing_notice_push_interval_minutes\n'
      '        library_edu_answer_mode\n'
      '  values: theme_accent campusRed|blue|purple|stoneBlue|graphite; booleans true|false; campus jiaoqiao|mailu|fenglin|shenzhen|none; electricity mode a|b|c|d; push interval 15|30|60\n'
      '          window_buttons_style windows|mac; desktop applies stored window/tray preferences on startup\n'
      '          campus_map_style light|dark|follow-theme\n'
      '          library_edu_answer_mode normal|backdoor\n'
      '          home_sidebar_side top|bottom|left|right; home_card_style none|sidebar|content|both\n'
      '          home card integers: gap ${kCardGapMin.toInt()}..${kCardGapMax.toInt()}; radius ${kCardRadiusMin.toInt()}..${kCardRadiusMax.toInt()}; blur 0..${kGlassBlurMax.toInt()}\n'
      '          background images PATH|none; overlay alpha $kAppBackgroundOverlayMin..$kAppBackgroundOverlayMax|default; blur 0..${kGlassBlurMax.toInt()} (integer)\n'
      '          net-fee manual date YYYY-MM-DD|none; thresholds electricity 0.1..100000 degrees / 0.5..60 days; net-fee days 1..60\n'
      '          homework deadline threshold $kHomeworkDeadlineMinDays..$kHomeworkDeadlineMaxDays; formats days|hours|daysAndHours\n'
      '          class reminder lead minutes ${classReminderLeadOptions.join('|')}\n'
      '          bottom navigation IDs: ${kBottomNavDestinations.map((d) => d.id).join('|')}\n'
      '          bottom_nav_items: ordered comma-separated IDs (up to $kBottomNavMaxItems), or none; each side: one ID or none\n'
      '          calendar badge style ${CalendarBadgeStyle.values.map((style) => style.name).join('|')}\n'
      '          public-query default building: {"campusCode":"CODE","buildingCode":"CODE"} (optional campusName/buildingName), or none\n'
      '          find codes with public-options campuses / public-options buildings --campus CODE\n'
      '  系统通知的调度与权限仍由 GUI 处理';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      (options.rest.length == 2 &&
              options.rest[0] == 'guid' &&
              options.rest[1] == 'set' ||
          options.rest.length == 2 &&
              options.rest[0] == 'guid' &&
              options.rest[1] == 'clear' ||
          options.rest.length == 2 &&
              options.rest.first == 'home-grid' &&
              const {'apply', 'reset'}.contains(options.rest.last) ||
          options.rest.length == 2 &&
          options.rest.first == 'ims-session' &&
          options.rest.last == 'refresh')
      ? CliCachedMode.writes
      : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    const acceptedFlags = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
      'stdin', 'force', 'cols',
    };
    if (ctx.options.flags.keys.any((key) => !acceptedFlags.contains(key))) {
      throw CliUsageException(usage);
    }

    final rest = ctx.options.rest;
    final action = rest.isEmpty ? 'show' : rest.first;
    if (ctx.options.has('cols') && action != 'home-grid') {
      throw CliUsageException(usage);
    }
    if (action == 'ims-session') return _imsSession(ctx);
    if (action == 'alerts-status') return _alertsStatus(ctx);
    if (action == 'alerts-check') return _alertsCheck(ctx);
    if (action == 'class-reminder-plan') return _classReminderPlan(ctx);
    if (action == 'notice-push-status') return _noticePushStatus(ctx);
    if (action == 'guid') return _guid(ctx, rest.skip(1).toList());
    if (ctx.options.has('account')) throw CliUsageException(usage);
    if (action == 'home-grid') return _homeGrid(ctx);
    if (action == 'background') {
      if (rest.length != 1) throw CliUsageException(usage);
      final prefs = await ctx.kernel.appBackgroundPrefs();
      return CliCommandResult(
        {
          'appImagePath': prefs.appImagePath,
          'splashImagePath': prefs.splashImagePath,
        },
        meta: const {'source': 'local-settings'},
        human: '应用背景：${prefs.appImagePath ?? '未设置'}；'
            '历史开屏背景：${prefs.splashImagePath ?? '未单独设置'}',
      );
    }
    if (action == 'show' && rest.length > 1 ||
        action == 'set' && rest.length != 3 ||
        !const {'show', 'set'}.contains(action)) {
      throw CliUsageException(usage);
    }

    if (action == 'set') {
      if (ctx.offline) {
        throw CliUsageException('`settings set` 会修改本地偏好，不能与 --cached 一起使用。');
      }
      final changed = await ctx.kernel.updateAppSetting(rest[1], rest[2]);
      if (!changed) {
        throw CliUsageException('设置项或取值无效。\n$usage');
      }
    }

    final settings = await ctx.kernel.appSettingsSnapshot();
    final building = PublicQueryBuilding.fromJson(
      settings['publicQueryDefaultBuilding'],
    );
    final background = settings['background'] as Map;
    final windowBar = settings['windowBar'] as Map;
    final home = settings['homeAppearance'] as Map;
    final schedule = settings['scheduleDisplay'] as Map;
    final reminder = settings['classReminder'] as Map;
    final bottomNav = settings['bottomNav'] as Map;
    final bottomSides = bottomNav['sides'] as Map;
    String navLabel(Object? id) =>
        id is String ? bottomNavDestinationById(id)?.label ?? id : '无';
    final navItems = (bottomNav['items'] as List).map(navLabel).join('、');
    final calendar = CalendarDisplayPrefs.fromJson(
      settings['calendarDisplay'] as Map<String, dynamic>,
    );
    final deadline = HomeworkDeadlinePrefs.fromJson(settings['homeworkDeadline']);
    String onOff(Object? value) => value == true ? '开启' : '关闭';
    return CliCommandResult(
      settings,
      meta: const {'source': 'local-settings'},
      human: '设置：外观 ${settings['themeMode']}（主题色 ${settings['themeAccent']}）；主页 ${settings['homeLayout']}；'
          '侧栏 ${home['sidebarSide']}，窄窗自动收起 ${onOff(home['autoCollapseSidebar'])}；'
          '区域卡片 ${home['cardStyle']}，间距 ${home['cardGap']}，圆角 ${home['cardRadius']}，'
          '阴影（侧栏/内容）${onOff(home['sidebarCardShadow'])}/${onOff(home['contentCardShadow'])}，'
          '毛玻璃（侧栏/内容）${onOff(home['sidebarCardGlass'])}/${onOff(home['contentCardGlass'])}，强度 ${home['cardGlassBlur']}；'
          '应用背景 ${background['hasAppImage'] == true ? '已设置' : '未设置'}，'
          '遮罩 ${background['overlayAlpha'] ?? '默认'}，模糊 ${background['blur']}；'
          '窗口三键 ${windowBar['buttonsStyle']}（${windowBar['buttonsOnLeft'] == true ? '左' : '右'}侧），关闭时收进托盘 ${onOff(windowBar['closeToTray'])}；'
          '我的校区 ${settings['myCampus'] ?? '未设置'}；'
          '校历显示：${calendar.badgeStyle.label}、非新生显示军训 ${onOff(calendar.alwaysShowMilitary)}、按培养层次过滤 ${onOff(calendar.filterByCategory)}；'
          '默认教学楼 ${building?.label ?? '未设置'}；'
          '课表显示：周六 ${onOff(schedule['showSaturday'])}、周日 ${onOff(schedule['showSunday'])}、网格线 ${onOff(schedule['showGridLines'])}；'
          '上课提醒 ${onOff(reminder['enabled'])}（提前 ${reminder['leadMinutes']} 分钟）；'
          '底部导航：${navItems.isEmpty ? '无' : navItems}（左 ${navLabel(bottomSides['left'])}、右 ${navLabel(bottomSides['right'])}）；'
          '作业倒计时：阈值 ${deadline.thresholdDays} 天、阈值前 ${deadline.beforeThreshold.label}、超过阈值后 ${deadline.afterThreshold.label}；'
          'AI 悬浮球 ${((settings['ai'] as Map)['floatingBall'] as bool) ? '开启' : '关闭'}；'
          '通知预警 ${settings['alertsAnyEnabled'] == true ? '开启' : '关闭'}；'
          '学习通推送 ${((settings['chaoxingNoticePush'] as Map)['enabled'] == true) ? '开启' : '关闭'}',
    );
  }

  Future<CliCommandResult> _classReminderPlan(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1 || ctx.options.has('stdin') ||
        ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
    final plan = await ctx.kernel.classReminderPlan(
      account: await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account')),
      now: ctx.now,
    );
    final reminders = plan.reminders;
    final term = plan.term;
    final (status, heading) = switch (plan.status) {
      ClassReminderPlanStatus.ready => ('ready', '未来 $classReminderHorizonDays 天的课前提醒预览（${reminders!.length} 条）'),
      ClassReminderPlanStatus.disabled => ('disabled', '上课提醒已关闭'),
      ClassReminderPlanStatus.noAccount => ('no_account', '没有选中的账号，无法预览'),
      ClassReminderPlanStatus.calendarUnavailable => ('calendar_unavailable', '本机缺少当前学期的校历，无法预览'),
      ClassReminderPlanStatus.scheduleUnavailable => ('schedule_unavailable', '本机缺少该账号的课表缓存，无法预览'),
    };
    return CliCommandResult(
      {
        'status': status,
        'previewOnly': true,
        'asOf': ctx.now.toIso8601String(),
        'horizonDays': classReminderHorizonDays,
        'leadMinutes': plan.lead.inMinutes,
        'term': term == null ? null : {'xn': term.xn, 'xq': term.xq},
        'teachingWeek': plan.teachingWeek,
        'reminders': reminders == null ? null : [
          for (final r in reminders)
            {
              'id': r.id,
              'courseName': r.courseName,
              'classroom': r.classroom,
              'campus': r.campus,
              'periodLabel': r.periodLabel,
              'triggerAt': r.when.toIso8601String(),
              'startAt': r.startAt.toIso8601String(),
              'dismissAfterSeconds': r.dismissAfter.inSeconds,
              'title': r.title,
              'body': r.body,
            },
        ],
      },
      meta: const {'source': 'local', 'calendar': 'bundled'},
      human: [
        heading,
        for (final r in reminders ?? const [])
          '${r.when.toIso8601String()}  ${r.title} · ${r.body}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _homeGrid(CliRunContext ctx) async {
    final options = ctx.options;
    final rest = options.rest;
    if (rest.length > 2) throw CliUsageException(usage);
    final action = rest.length == 1 ? 'show' : rest.last;
    final hasCols = options.has('cols');
    final hasInput = options.has('stdin');
    final hasForce = options.has('force');
    final services = ctx.kernel.homeGridServices;
    const meta = {'source': 'local-settings'};

    if (action == 'show' && !hasInput && !hasForce) {
      final cols = options.intOpt('cols');
      if (hasCols && (cols == null || cols < 1 || cols > kHomeGridMaxColumns)) {
        throw CliUsageException('宫格列数必须是 1..$kHomeGridMaxColumns 的整数。');
      }
      final saved = await ctx.kernel.savedHomeGridLayout();
      final preview = cols == null ? null : HomeGridLayout.forDisplay(
        saved: saved, titles: services, cols: cols,
      );
      final layout = preview ?? saved;
      return CliCommandResult(
        {
          'savedLayout': saved?.toJson(),
          'services': services,
          if (preview != null) 'displayLayout': preview.toJson(),
        },
        meta: meta,
        human: [
          saved == null ? '首页宫格：默认布局' : '首页宫格：自定义布局',
          if (layout == null) services.join(' · '),
          if (layout != null) ...[
            '${layout.cols} 列（${preview == null ? '存档' : '预览'}；坐标从 0 开始）',
            for (final tile in layout.tiles)
              [for (var i = 0; i < tile.titles.length; i++)
                '${tile.titles[i]} (${tile.cells[i].x},${tile.cells[i].y})',
              ].join(' · '),
          ],
        ].join('\n'),
      );
    }

    if (ctx.offline || hasCols) throw CliUsageException(usage);
    if (action == 'apply' && options.boolOf('stdin') && !hasForce) {
      final line = await ctx.readInputLine?.call();
      Object? raw;
      try {
        raw = jsonDecode(line ?? '');
      } on FormatException {
        throw CliUsageException('请通过 --stdin 提供一行 v1 宫格布局 JSON。');
      }
      final layout = await ctx.kernel.importHomeGridLayout(
        raw, beforeWrite: ctx.ensureActive,
      );
      if (layout == null) {
        throw CliUsageException('宫格布局无效：请检查版本、列数、服务标题及格子坐标。');
      }
      return CliCommandResult(
        {'savedLayout': layout.toJson()}, meta: meta,
        human: '已保存首页宫格布局。',
      );
    }
    if (action == 'reset' && options.boolOf('force') && !hasInput) {
      await ctx.kernel.resetHomeGridLayout(beforeWrite: ctx.ensureActive);
      return CliCommandResult(
        {'savedLayout': null}, meta: meta, human: '首页宫格已恢复默认布局。',
      );
    }
    throw CliUsageException(usage);
  }

  Future<CliCommandResult> _guid(
    CliRunContext ctx,
    List<String> args,
  ) async {
    final action = args.isEmpty ? 'status' : args.first;
    final stdin = ctx.options.boolOf('stdin');
    final force = ctx.options.boolOf('force');
    if (ctx.options.has('account')) throw CliUsageException(usage);
    if (ctx.offline && (action == 'set' || action == 'clear')) {
      throw CliUsageException('平台 GUID 设置不能与 --cached 一起使用。');
    }
    if (action == 'status' && args.length <= 1 && !stdin && !force) {
      final guid = await ctx.kernel.platformGuid();
      final masked = guid == null
          ? null
          : guid.length <= 8
          ? guid
          : '${guid.substring(0, 8)}…';
      return CliCommandResult(
        {'configured': guid != null, 'masked': ?masked},
        meta: const {'source': 'local-settings'},
        human: guid == null ? '平台 GUID 未配置' : '平台 GUID 已配置（$masked）',
      );
    }
    if (action == 'set' && args.length == 1 && stdin && !force) {
      final readLine = ctx.readInputLine;
      if (readLine == null) {
        throw CliUsageException('请使用 --stdin 提供一行 UTF-8 JSON：{"guid":"..."}。');
      }
      String? guid;
      try {
        final decoded = jsonDecode((await readLine()) ?? '');
        if (decoded is Map<String, dynamic> &&
            decoded.length == 1 &&
            decoded['guid'] is String) {
          guid = extractPlatformGuid(decoded['guid'] as String);
        }
      } catch (_) {
        // Input may contain the account-level identifier; never echo parse errors.
      }
      if (guid == null || !await ctx.kernel.setPlatformGuid(guid)) {
        throw CliUsageException('无法读取有效的平台 GUID；请通过 stdin 提供 {"guid":"..."}。');
      }
      return CliCommandResult(
        {'configured': true, 'updated': true},
        meta: {'source': 'local-settings'},
        human: '平台 GUID 已保存（未回显）',
      );
    }
    if (action == 'clear' && args.length == 1 && force && !stdin) {
      await ctx.kernel.setPlatformGuid(null);
      return CliCommandResult(
        {'configured': false, 'updated': true},
        meta: {'source': 'local-settings'},
        human: '平台 GUID 已清除',
      );
    }
    throw CliUsageException(usage);
  }

  Future<String> _desktopStatusAccount(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1 ||
        ctx.options.has('stdin') || ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  String? _nonEmptyStatus(String value) => value.trim().isEmpty ? null : value;

  Map<String, String?> _alertStatuses(AlertState state) => {
    'electricity': _nonEmptyStatus(state.electricityStatus),
    'netFee': _nonEmptyStatus(state.netFeeStatus),
    'grade': _nonEmptyStatus(state.gradeStatus),
    'gradeScore': _nonEmptyStatus(state.gradeScoreStatus),
    'rank': _nonEmptyStatus(state.rankStatus),
    'tice': _nonEmptyStatus(state.ticeStatus),
    'volunteer': _nonEmptyStatus(state.volunteerStatus),
  };

  static const _alertLabels = {
    'electricity': '电费', 'netFee': '网费', 'grade': '成绩',
    'gradeScore': '分数', 'rank': '排名', 'tice': '体测', 'volunteer': '志愿',
  };

  Future<CliCommandResult> _alertsCheck(CliRunContext ctx) async {
    if (ctx.offline) {
      throw CliUsageException('alerts-check 需要联网；离线请改用 alerts-status。');
    }
    final account = await _desktopStatusAccount(ctx);
    final result = await ctx.kernel.previewDesktopAlerts(account, ctx.now);
    final statuses = _alertStatuses(result?.state ?? const AlertState());
    final candidates = result?.notifications ?? const [];
    return CliCommandResult(
      {
        'account': account,
        'preview': true,
        'checkStatus': result == null ? 'disabled' : 'checked',
        'checkedAt': result?.state.lastCheckAt?.toIso8601String(),
        'statuses': statuses,
        'candidates': [
          for (final n in candidates)
            {'id': n.id, 'title': n.title, 'body': n.body, 'route': n.route},
        ],
      },
      meta: {'account': account, 'source': 'desktop-alert-preview'},
      human: [
        if (result == null) '所有预警均未开启，未执行检查'
        else '检查预览：${candidates.length} 条候选提醒（未发送、未更新预警账本）',
        for (final entry in statuses.entries)
          if (entry.value != null) '${_alertLabels[entry.key]}：${entry.value}',
        for (final n in candidates) '${n.title}：${n.body}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _alertsStatus(CliRunContext ctx) async {
    final account = await _desktopStatusAccount(ctx);
    final stored = await ctx.kernel.desktopAlertStateStore().read();
    final state = alertStateForAccount(stored, account);
    final statuses = _alertStatuses(state);
    final checkedAt = state.lastCheckAt?.toIso8601String();
    final lastResult = _nonEmptyStatus(state.lastResult);
    return CliCommandResult(
      {
        'account': account,
        'lastCheckAt': checkedAt,
        'lastResult': lastResult,
        'statuses': statuses,
      },
      meta: {'account': account, 'source': 'desktop-alert-ledger'},
      human: [
        if (checkedAt == null) '没有此账号的本机桌面预警检查记录'
        else '上次检查：$checkedAt · ${lastResult ?? '检查完成'}',
        for (final entry in statuses.entries)
          if (entry.value != null) '${_alertLabels[entry.key]}：${entry.value}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _noticePushStatus(CliRunContext ctx) async {
    final account = await _desktopStatusAccount(ctx);
    final stored = await ctx.kernel.desktopNoticePushStateStore().read();
    final state = chaoxingNoticePushStateForAccount(stored, account);
    final checkedAt = state.lastCheckAt?.toIso8601String();
    final lastResult = _nonEmptyStatus(state.lastResult);
    final challengeUntil = state.challengeUntil;
    final sessionBlockedUntil = state.sessionBlockedUntil;
    final String human;
    if (challengeUntil != null && challengeUntil.isAfter(ctx.now)) {
      human = '学习通安全验证冷却至 ${challengeUntil.toIso8601String()}';
    } else if (sessionBlockedUntil != null && sessionBlockedUntil.isAfter(ctx.now)) {
      human = '${lastResult ?? '登录态需要刷新'}；${sessionBlockedUntil.toIso8601String()} 之后重试';
    } else {
      human = checkedAt == null
          ? '没有此账号的本机桌面学习通推送检查记录'
          : '上次检查：$checkedAt · ${lastResult ?? '检查完成'}';
    }
    return CliCommandResult(
      {
        'account': account,
        'lastCheckAt': checkedAt,
        'lastResult': lastResult,
        'lastNewCount': checkedAt == null ? null : state.lastNewCount,
        'challengeUntil': challengeUntil?.toIso8601String(),
        'sessionBlockedUntil': sessionBlockedUntil?.toIso8601String(),
      },
      meta: {'account': account, 'source': 'desktop-notice-push-ledger'},
      human: human,
    );
  }

  Future<CliCommandResult> _imsSession(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.length > 2 ||
        (args.length == 2 && !const {'status', 'refresh'}.contains(args.last))) {
      throw CliUsageException(usage);
    }
    final refresh = args.length == 2 && args.last == 'refresh';
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final session = await ctx.kernel.imsSession(account: account);
    final result = refresh
        ? await session.refreshIfNeeded(beforeRenew: ctx.ensureActive)
        : null;
    final error = result?.error;
    if (error != null) {
      final authFailed = error is KernelAuthError;
      throw CliException(
        authFailed ? CliErrorCode.auth : CliErrorCode.network,
        authFailed ? '无法通过统一身份认证续期教务会话。' : '无法完成教务会话续期。',
        hint: authFailed ? '请在 App 或 CLI 重新登录该账号后重试。' : '请检查校园网络后重试。',
        details: {'probe': result!.probe.name},
      );
    }
    final local = await session.localStatus();
    return CliCommandResult(
      {
        'account': account,
        'hasSession': local.hasSession,
        'phase': local.phase.name,
        'issuedAt': local.issuedAt?.toIso8601String(),
        if (result != null) 'probe': result.probe.name,
        if (result != null) 'renewed': result.renewed,
      },
      meta: {'account': account, 'source': refresh ? 'ims-session' : 'local'},
      human: result == null
          ? (local.hasSession ? '本地有教务会话（未探活）' : '本地没有教务会话')
          : imsRefreshOutcomeText(probe: result.probe, success: true),
    );
  }
}
