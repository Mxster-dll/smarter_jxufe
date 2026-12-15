/// Read and explicitly update the preference subset shared with GUI settings.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_section_catalog.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart' show LocalDataBusyException;
import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_status.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart'
    show AlertPrefs, alertTestNotificationBody, alertTestNotificationTitle;
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs_storage.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_edit.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/home/domain/home_grid_shape.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_snapshot.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart' show ImsSessionPhase;
import 'package:smarter_jxufe/features/ims/auth/domain/ims_token_refresh.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_reminder_lead.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_display_days.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_start_reminder.dart'
    show ClassReminderPlanStatus, ClassReminderProtectionGuide,
        ClassReminderTestPlan, classReminderHorizonDays,
        classTestReminderDelay, classTestReminderLifetime;
import 'package:smarter_jxufe/features/platform_guid/domain/platform_guid_guide.dart';
import 'package:smarter_jxufe/features/school_calendar/data/calendar_prefs_storage.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs_storage.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart' show KernelAuthError;
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

String _settingsBackgroundOverlayLabel(Map background, Object? themeMode) {
  String percent(num value) => '${(value * 100).round()}%';
  final override = background['overlayAlpha'] as num?;
  if (override != null) return percent(override);

  final light = percent(background['lightOverlayAlpha'] as num);
  final dark = percent(background['darkOverlayAlpha'] as num);
  return switch (themeMode) {
    'light' => '$light（默认）',
    'dark' => '$dark（默认）',
    _ => '浅色 $light，深色 $dark（默认）',
  };
}

class SettingsCommand extends CliCommand {
  CliCommandResult _sections(CliOptions options) {
    final args = options.rest;
    if (args.length > 2 || options.has('account') || options.has('stdin') ||
        options.has('force')) {
      throw CliUsageException(usage);
    }
    const resultMeta = {'source': 'built-in', 'account': null};
    final header = settingsPinnedProfileHuman();
    if (args.length == 1) {
      return CliCommandResult(
        {
          'pinnedProfile': settingsPinnedProfileJson(),
          'sections': SettingsSection.values.map(settingsSectionJson).toList(),
        },
        meta: resultMeta,
        human: [header, ...SettingsSection.values.map(settingsSectionHuman)]
            .join('\n\n'),
      );
    }
    for (final section in SettingsSection.values) {
      if (section.name == args[1]) {
        return CliCommandResult(
          {...settingsSectionJson(section), 'pinnedProfile': settingsPinnedProfileJson()},
          meta: resultMeta,
          human: '$header\n\n${settingsSectionHuman(section)}',
        );
      }
    }
    throw CliUsageException('未知的设置分节。请先运行 sjxufe settings sections。');
  }

  Future<CliCommandResult> _homeWidgets(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.length > 2 || ctx.options.has('force') || ctx.options.has('stdin')) {
      throw CliUsageException(usage);
    }
    final action = args.length == 1 ? 'catalog' : args[1];
    if (action == 'catalog') {
      if (ctx.options.has('account')) throw CliUsageException(usage);
      return CliCommandResult({
        'metrics': [
          for (final metric in HomeWidgetMetric.values)
            {'id': metric.key, 'label': metric.defaultLabel, 'sizes': homeWidgetSizes},
        ],
        'pinnedCounts': null,
        'pinnedCountsStatus': 'platform_only',
      }, meta: const {'source': 'built-in'}, human: [
        for (final metric in HomeWidgetMetric.values)
          '${metric.defaultLabel}：${homeWidgetSizes.join('、')}',
        '已放置数量由 Android 启动器提供。',
      ].join('\n'));
    }
    final metric = HomeWidgetMetric.fromKey(action);
    if (metric == null) throw CliUsageException(usage);
    final size = ctx.options.opt('size');
    if (ctx.options.has('size') &&
        !homeWidgetSizes.contains(size)) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '没有该账号的本地登录记录。');
    }
    final snapshot = await ctx.kernel.homeWidgetPreview(
      metric: metric,
      account: account,
      now: ctx.now,
      cachedOnly: ctx.offline,
      onReadFailure: (label, error) =>
          ctx.log('小组件「$label」读取失败（${error.runtimeType}）'),
    );
    final data = snapshot.toJson()..remove('accent');
    final isDashboard = metric == HomeWidgetMetric.dashboard;
    final projection = size == null
        ? null
        : HomeWidgetDashboardProjection.forSize(snapshot, size);
    final metricDisplay = size == null
        ? null
        : HomeWidgetMetricProjection.forSize(snapshot, size);
    if (projection != null) data['display'] = projection.toJson();
    final String human;
    if (metricDisplay != null) {
      data['display'] = metricDisplay.toJson();
      human = [
        if (metricDisplay.value.isEmpty)
          metricDisplay.label
        else
          '${metricDisplay.label}：${metricDisplay.value} ${metricDisplay.unit}'.trimRight(),
        if (metricDisplay.sub1 case final String text when text.isNotEmpty) text,
        if (metricDisplay.sub2 case final String text when text.isNotEmpty) text,
      ].join('\n');
    } else if (projection != null) {
      human = projection.message ?? [
        for (final cell in projection.visibleCells) '${cell.label}：${cell.value}',
        if (projection.hiddenCellCount > 0) '另有 ${projection.hiddenCellCount} 项未显示',
        if (projection.footer case final String text when text.isNotEmpty) text,
      ].join('\n');
    } else if (snapshot.state != HomeWidgetState.ok) {
      human = isDashboard ? '没有可用的小组件数据。' : snapshot.message;
    } else if (isDashboard) {
      human = [for (final cell in snapshot.cells) '${cell.label}：${cell.value}'].join('\n');
    } else {
      human = [
        '${snapshot.label}：${snapshot.value} ${snapshot.unit}'.trimRight(),
        if (snapshot.sub1.isNotEmpty) snapshot.sub1,
      ].join('\n');
    }
    return CliCommandResult(
      data,
      meta: {'source': ctx.offline ? 'cache-and-bundled' : 'mixed', 'preview': true},
      human: human,
    );
  }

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
      'sjxufe settings [show|background|set KEY VALUE|reset KEY]\n'
      'sjxufe settings window [status|minimize|maximize|restore|toggle-maximize|hide|show|close]\n'
      'sjxufe settings window resize WIDTH HEIGHT  设置可见且已还原窗口的客户区逻辑像素尺寸\n'
      'sjxufe settings window quit --force\n'
      'sjxufe settings window history [back|forward|go ID|open PAGE_ID]\n'
      'sjxufe settings window history open-service SERVICE_ID  按 ai page 或 pageHints 的 serviceId 请求桌面跳转\n'
      'sjxufe settings sections [SECTION_ID] [--cached]\n'
      'sjxufe settings home-widgets [catalog]\n'
      'sjxufe settings home-widgets (dashboard|electricity|grades) [--size TAG] [--account ID] [--cached]\n'
      'sjxufe settings home-grid [show [--cols N]|apply --stdin|edit --stdin|undo --stdin|reset --force]\n'
      'sjxufe settings guid [guide|status|set --stdin|clear --force]\n'
      'sjxufe settings alerts-status [--account ID] [--cached]\n'
      'sjxufe settings alerts-check [--account ID] [--record]\n'
      'sjxufe settings alerts-check-send\n'
      'sjxufe settings alerts-test-preview\n'
      'sjxufe settings alerts-test-send\n'
      'sjxufe settings notice-push-test-preview [--cached]\n'
      'sjxufe settings notice-push-test-send\n'
      'sjxufe settings notice-push-check-send\n'
      'sjxufe settings calendar-display [--account ID] [--cached]\n'
      'sjxufe settings schedule-display [--account ID] [--cached]\n'
      'sjxufe settings default-building [--campus CODE] [--account ID]\n'
      'sjxufe settings default-building set CAMPUS_CODE BUILDING_CODE [--account ID]\n'
      'sjxufe settings default-building clear\n'
      'sjxufe settings class-reminder-plan [--account ID] [--cached]\n'
      'sjxufe settings class-reminder-test-preview [--cached]\n'
      'sjxufe settings class-reminder-guidance [MANUFACTURER] [--cached]\n'
      'sjxufe settings notice-push-status [--account ID] [--cached]\n'
      'sjxufe settings ims-session [status|refresh] [--account ID]\n'
      '  alerts-status / notice-push-status 只读本机偏好与桌面账本，不执行检查或发送通知\n'
      '  未选账号时，alerts-status / notice-push-status 只显示本机偏好\n'
      '  alerts-check 在线预览已开启的预警；--record 可记录检查与候选，但不发送系统通知；全关闭时跳过\n'
      '  alerts-check-send 由运行中的 Windows 应用为当前账号立即检查、投递并写账；可能需要在 GUI 完成认证\n'
      '  alerts-test-preview 离线查看 GUI 测试通知内容，不发送通知\n'
      '  alerts-test-send 由运行中的 Windows 应用发一条测试通知，只确认系统接受\n'
      '  notice-push-test-preview 离线查看 Android / Windows 学习通测试通知内容，不发送通知\n'
      '  notice-push-test-send 由运行中的 Windows 应用发一条学习通测试通知，只确认系统接受\n'
      '  notice-push-check-send 由运行中的 Windows 应用为当前账号检查并按开关投递学习通通知\n'
      '  calendar-display 离线查看校历偏好及基于已缓存学籍的实际分节过滤\n'
      '  schedule-display 离线查看课表显示偏好及本学期周末课程门数\n'
      '  default-building 使用实时教务目录；离线用 settings show 查看已存设置，clear 只修改本地偏好\n'
      '  class-reminder-plan 离线预览课前提醒，不读取或修改系统排期\n'
      '  class-reminder-guidance 离线查看 Android 后台保护说明，不访问设备\n'
      '  ims-session 默认只读本地状态，无账号时显示未就绪；refresh 需要已保存账号，先探活再按需换票\n'
      '  background 显式查看本地图片路径及文件状态；show 不输出路径\n'
      '  reset 恢复单项默认：background_overlay_alpha, background_blur, '
      'home_card_gap, home_card_radius, home_card_glass_blur\n'
      '  「我的校区」：campus hint 在线查看数据中心提示；campus sync 只补齐空设置\n'
      '  home-grid show 返回已保存的布局和服务目录；--cols 1..$kHomeGridMaxColumns 另返回按该列数排出的布局\n'
      '  home-grid apply 从 stdin 读一行 v1 布局 JSON（cols 与 tiles）；reset 删除自定义布局\n'
      '  home-grid edit 从 stdin 读 {expectedSavedLayout, cols, from:[x,y], to:[x,y], single?, edge?}；edge 为 left/right/top/bottom\n'
      '  拆分时用 cuts:[[[x1,y1],[x2,y2]],...] 代替 from、to、single、edge；坐标从 0 开始\n'
      '  home-grid undo 从 stdin 读 {expectedSavedLayout, previousSavedLayout}；expectedSavedLayout 传 edit 返回的 savedLayout\n'
      '  当前存档不匹配则拒绝撤销\n'
      '  guid guide 离线查看配置说明和清除影响；status 返回脱敏状态和设置卡片说明\n'
      '  guid set 从 stdin 读取 {"guid":"..."}，clear 需 --force\n'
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
      '  values: theme_accent campusRed|blue|purple|stoneBlue|graphite; booleans true|false; '
      'campus ${MyCampus.values.map((campus) => campus.name).join('|')}|$myCampusClearId; '
      'electricity mode a|b|c|d; push interval ${chaoxingNoticePushIntervals.join('|')}\n'
      '          window_buttons_style ${WindowButtonsStyle.values.map((style) => style.name).join('|')}; '
      'desktop applies stored window/tray preferences on startup\n'
      '          campus_map_style light|dark|follow-theme\n'
      '          library_edu_answer_mode normal|backdoor\n'
      '          ai_max_tool_rounds $kAiMinToolRounds..$kAiMaxToolRoundsLimit (integer, default $kAiDefaultMaxToolRounds)\n'
      '          home_sidebar_side top|bottom|left|right; home_card_style none|sidebar|content|both\n'
      '          home card integers: gap ${kCardGapMin.toInt()}..${kCardGapMax.toInt()}; radius ${kCardRadiusMin.toInt()}..${kCardRadiusMax.toInt()}; blur 0..${kGlassBlurMax.toInt()}\n'
      '          background images PATH|none; overlay alpha $kAppBackgroundOverlayMin..$kAppBackgroundOverlayMax|default; blur 0..${kGlassBlurMax.toInt()} (integer)\n'
      '          net-fee manual date YYYY-MM-DD|none; thresholds electricity 0.1..100000 degrees / 0.5..60 days; net-fee days 3|5|7|14|30\n'
      '          homework deadline threshold $kHomeworkDeadlineMinDays..$kHomeworkDeadlineMaxDays; formats days|hours|daysAndHours\n'
      '          class reminder lead minutes ${classReminderLeadOptions.join('|')}\n'
      '          bottom navigation GUI center choices: ${bottomNavCenterOptions.map((d) => d.id).join('|')}\n'
      '          side choices / compatible stored IDs: ${kBottomNavDestinations.map((d) => d.id).join('|')}\n'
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
  CliCachedMode cachedModeFor(CliOptions options) {
    final rest = options.rest;
    if (rest.length >= 1 && rest.first == 'window') {
      return CliCachedMode.unavailable;
    }
    if (rest.length == 1 &&
        (rest.first == DesktopThemeHost.alertCheckOperation ||
            rest.first == DesktopThemeHost.noticePushCheckOperation ||
            DesktopTestNotification.values.any((kind) => kind.operation == rest.first))) {
      return CliCachedMode.writes;
    }
    if (rest.isNotEmpty && rest.first == 'default-building') {
      if (rest.length == 1) return CliCachedMode.unavailable;
      if (rest[1] == 'set' || rest[1] == 'clear') return CliCachedMode.writes;
    }
    if (rest.length == 2) {
      switch ((rest.first, rest.last)) {
        case ('guid', 'set' || 'clear'):
        case ('home-grid', 'apply' || 'edit' || 'undo' || 'reset'):
        case ('reset', _):
        case ('ims-session', 'refresh'):
          return CliCachedMode.writes;
      }
    }
    return cachedMode;
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    const acceptedFlags = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
      'stdin', 'force', 'cols', 'campus', 'size', 'record',
    };
    if (ctx.options.flags.keys.any((key) => !acceptedFlags.contains(key))) {
      throw CliUsageException(usage);
    }

    final rest = ctx.options.rest;
    final action = rest.isEmpty ? 'show' : rest.first;
    if ((ctx.options.has('cols') && action != 'home-grid') ||
        (ctx.options.has('campus') && action != 'default-building') ||
        (ctx.options.has('size') && action != 'home-widgets')) {
      throw CliUsageException(usage);
    }
    if (ctx.options.has('record') && action != 'alerts-check') {
      throw CliUsageException(usage);
    }
    if (action == 'sections') return _sections(ctx.options);
    if (action == 'window') return _window(ctx);
    if (action == 'ims-session') return _imsSession(ctx);
    if (action == 'alerts-status') return _alertsStatus(ctx);
    if (action == 'alerts-check') return _alertsCheck(ctx);
    if (action == DesktopThemeHost.alertCheckOperation) {
      return _checkAndSend(ctx, noticePush: false);
    }
    if (action == DesktopThemeHost.noticePushCheckOperation) {
      return _checkAndSend(ctx, noticePush: true);
    }
    if (action == 'alerts-test-preview') return _alertsTestPreview(ctx);
    for (final kind in DesktopTestNotification.values) {
      if (action == kind.operation) return _sendDesktopTest(ctx, kind);
    }
    if (action == 'notice-push-test-preview') return _noticePushTestPreview(ctx);
    if (action == 'calendar-display') return _calendarDisplay(ctx);
    if (action == 'schedule-display') return _scheduleDisplay(ctx);
    if (action == 'default-building') return _defaultBuilding(ctx);
    if (action == 'class-reminder-plan') return _classReminderPlan(ctx);
    if (action == 'class-reminder-test-preview') return _classReminderTestPreview(ctx);
    if (action == 'class-reminder-guidance') return _classReminderGuidance(ctx.options);
    if (action == 'notice-push-status') return _noticePushStatus(ctx);
    if (action == 'home-widgets') return _homeWidgets(ctx);
    if (action == 'guid') return _guid(ctx, rest.skip(1).toList());
    if (ctx.options.has('account')) throw CliUsageException(usage);
    if (action == 'home-grid') return _homeGrid(ctx);
    if (action == 'background') {
      if (rest.length != 1) throw CliUsageException(usage);
      final files = await ctx.kernel.appBackgroundFiles();
      return CliCommandResult(
        {
          'appImagePath': files.app.path,
          'splashImagePath': files.splash.path,
          'appImageStatus': files.app.status.id,
          'splashImageStatus': files.splash.status.id,
        },
        meta: const {'source': 'local-settings'},
        human: '应用背景：${files.app.displayText(fullPath: true)}；'
            '历史开屏背景：${files.splash.displayText(fullPath: true)}',
      );
    }
    if (action == 'show' && rest.length > 1 ||
        action == 'set' && rest.length != 3 ||
        action == 'reset' && (rest.length != 2 || ctx.options.has('force') ||
            ctx.options.has('stdin') || ctx.offline) ||
        !const {'show', 'set', 'reset'}.contains(action)) {
      throw CliUsageException(usage);
    }

    Map<String, Object?>? hostedSettings;
    bool? notificationReady;
    if (action == 'set') {
      if (ctx.offline) {
        throw CliUsageException('`settings set` 会修改本地偏好，不能与 --cached 一起使用。');
      }
      final handoff = await DesktopThemeHost.trySet(
        dataDir: ctx.kernel.dataDir,
        key: rest[1],
        value: rest[2],
        beforeDispatch: () => ctx.beginRemoteWrite(CliException(
          CliErrorCode.unavailable,
          DesktopThemeHost.unconfirmedWrite,
        )),
      );
      if (handoff != null) ctx.endRemoteWrite();
      ctx.ensureActive();
      final changed = handoff?.accepted ?? await ctx.kernel.updateAppSetting(rest[1], rest[2]);
      hostedSettings = handoff?.snapshot;
      notificationReady = handoff?.notificationReady;
      if (!changed) {
        throw CliUsageException('设置项或取值无效。\n$usage');
      }
    } else if (action == 'reset') {
      final handoff = await DesktopThemeHost.tryReset(
        dataDir: ctx.kernel.dataDir,
        key: rest[1],
        beforeDispatch: () => ctx.beginRemoteWrite(CliException(
          CliErrorCode.unavailable,
          DesktopThemeHost.unconfirmedWrite,
        )),
      );
      if (handoff != null) ctx.endRemoteWrite();
      ctx.ensureActive();
      final changed = handoff?.accepted ?? await ctx.kernel.resetAppSetting(rest[1]);
      hostedSettings = handoff?.snapshot;
      if (!changed) {
        throw CliUsageException('该设置项不支持恢复默认。\n$usage');
      }
    }

    Map<String, Object?> settings;
    try {
      settings = hostedSettings ?? await ctx.kernel.appSettingsSnapshot();
    } on LocalDataBusyException {
      if (action != 'show') rethrow;
      final snapshot = await DesktopThemeHost.trySnapshot(
        dataDir: ctx.kernel.dataDir,
        beforeDispatch: ctx.ensureActive,
      );
      if (snapshot == null) rethrow;
      settings = hostedSettings = snapshot;
    }
    final building = PublicQueryBuilding.fromJson(
      settings['publicQueryDefaultBuilding'],
    );
    final background = settings['background'] as Map;
    final windowBar = settings['windowBar'] as Map;
    final home = settings['homeAppearance'] as Map;
    final homeLayout = HomeLayout.fromName(settings['homeLayout'] as String?);
    final sidebarSide = HomeSidebarSide.fromName(home['sidebarSide'] as String?);
    final cardStyle = HomeCardStyle.fromName(home['cardStyle'] as String?);
    final schedule = settings['scheduleDisplay'] as Map;
    final reminder = settings['classReminder'] as Map;
    final ai = settings['ai'] as Map;
    final push = settings['chaoxingNoticePush'] as Map;
    final bottomNav = settings['bottomNav'] as Map;
    final bottomSides = bottomNav['sides'] as Map;
    final bottomNavStatus = settings['bottomNavAvailability'] as Map;
    String navLabel(Object? id) =>
        id is String ? bottomNavDestinationById(id)?.label ?? id : '无';
    final navItems = (bottomNav['items'] as List).map(navLabel).join('、');
    final calendar = CalendarDisplayPrefs.fromJson(
      settings['calendarDisplay'] as Map<String, dynamic>,
    );
    final deadline = HomeworkDeadlinePrefs.fromJson(settings['homeworkDeadline']);
    final campusEffectDisplay = (settings['campusEffects'] as Map)['display'] as Map;
    final notificationRequested = notificationReady != null &&
        (rest[1].startsWith('alerts_')
            ? settings['alertsAnyEnabled'] == true
            : push['enabled'] == true);
    String onOff(Object? value) => value == true ? '开启' : '关闭';
    return CliCommandResult(
      settings,
      meta: {
        'source': 'local-settings',
        if (hostedSettings != null) 'desktopHost': true,
        if (hostedSettings != null) 'account': null,
        if (notificationReady != null) 'notificationReady': notificationReady,
      },
      human: '设置：外观 ${settings['themeMode']}（主题色 ${settings['themeAccent']}）；主页 ${homeLayout.label}；'
          '侧栏 ${sidebarSide.label}，窄窗自动收起 ${onOff(home['autoCollapseSidebar'])}；'
          '区域卡片 ${cardStyle.label}，间距 ${home['cardGap']}，圆角 ${home['cardRadius']}，'
          '阴影（侧栏/内容）${onOff(home['sidebarCardShadow'])}/${onOff(home['contentCardShadow'])}，'
          '毛玻璃（侧栏/内容）${onOff(home['sidebarCardGlass'])}/${onOff(home['contentCardGlass'])}，强度 ${home['cardGlassBlur']}；'
          '应用背景 ${background['hasAppImage'] == true ? '已设置' : '未设置'}，'
          '遮罩 ${_settingsBackgroundOverlayLabel(background, settings['themeMode'])}，'
          '模糊 ${background['blur']}；'
          '窗口三键 ${windowBar['buttonsStyle']}（${windowBar['buttonsOnLeft'] == true ? '左' : '右'}侧），关闭时收进托盘 ${onOff(windowBar['closeToTray'])}；'
          '我的校区 ${settings['myCampus'] ?? '未设置'}；'
          '${campusEffectDisplay['title']}${(campusEffectDisplay['lines'] as List).join('；')}；'
          '校历显示：${calendar.badgeStyle.label}、非新生显示军训 ${onOff(calendar.alwaysShowMilitary)}、按培养层次过滤 ${onOff(calendar.filterByCategory)}；'
          '默认教学楼 ${building?.label ?? '未设置'}；'
          '课表显示：周六 ${onOff(schedule['showSaturday'])}、周日 ${onOff(schedule['showSunday'])}、网格线 ${onOff(schedule['showGridLines'])}；'
          '上课提醒 ${onOff(reminder['enabled'])}（提前 ${reminder['leadMinutes']} 分钟）；'
          '底部导航：${navItems.isEmpty ? '无' : navItems}（左 ${navLabel(bottomSides['left'])}、右 ${navLabel(bottomSides['right'])}）；'
          '${bottomNavStatus['description']} '
          '作业倒计时：阈值 ${deadline.thresholdDays} 天、阈值前 ${deadline.beforeThreshold.label}、超过阈值后 ${deadline.afterThreshold.label}；'
          'AI 悬浮球 ${onOff(ai['floatingBall'])}，工具调用轮次上限 ${ai['maxToolRounds']} 轮；'
          '通知预警 ${onOff(settings['alertsAnyEnabled'])}（${_alertSwitchText(_alertSwitches(settings['alerts'] as Map))}）；'
          '学习通推送 ${onOff(push['enabled'])}（检查间隔 ${push['intervalMinutes']} 分钟）'
          '${notificationReady == false && notificationRequested ? '\n偏好已保存，但本机未报告通知排程就绪。' : ''}',
    );
  }

  Future<CliCommandResult> _window(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final action = rest.length == 1 ? 'status' : rest[1];
    final allowedFlags = {
      'data-dir', 'timeout', 'json', 'human', 'verbose',
      if (action == 'quit') 'force',
    };
    final closeAction = switch (action) {
      'close' => DesktopWindowCloseAction.close,
      'quit' => DesktopWindowCloseAction.quit,
      _ => null,
    };
    final windowAction = DesktopWindowAction.fromCommand(action);
    if (action == 'history' &&
        ctx.options.flags.keys.every(allowedFlags.contains)) {
      return _windowHistory(ctx);
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      '窗口操作已发送，但未收到确认；请先检查窗口状态，不要直接重试。',
    );
    if (action == 'resize' && ctx.options.flags.keys.every(allowedFlags.contains)) {
      return _resizeWindow(ctx, uncertain);
    }
    if (rest.length > 2 ||
        ctx.options.flags.keys.any((key) => !allowedFlags.contains(key)) ||
        (action == 'quit' && !ctx.options.boolOf('force')) ||
        (action != 'status' && closeAction == null && windowAction == null)) {
      throw CliUsageException(usage);
    }
    final mutating = action != 'status';
    if (closeAction != null) {
      return _requestWindowClose(ctx, closeAction, uncertain);
    }
    Map<String, Object?>? state;
    try {
      state = await DesktopThemeHost.tryControlWindow(
        dataDir: ctx.kernel.dataDir,
        action: mutating ? action : null,
        beforeDispatch: mutating
            ? () => ctx.beginRemoteWrite(uncertain)
            : ctx.ensureActive,
      );
    } on LocalDataBusyException {
      throw uncertain;
    }
    if (mutating) ctx.endRemoteWrite();
    ctx.ensureActive();
    if (state == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '需要同一数据目录下运行中的 Windows GUI 才能读取或控制窗口。',
      );
    }
    final maximized = state['maximized'] == true;
    final minimized = state['minimized'] == true;
    if (windowAction == DesktopWindowAction.toggleMaximize) {
      final blocked = state['toggleUnavailable'];
      if (blocked == 'hidden' || blocked == 'minimized') {
        throw CliException(
          CliErrorCode.unavailable,
          '当前无法切换窗口的最大化状态，请先执行 settings window show。',
          details: {'reason': blocked},
        );
      }
    }
    final statusText = switch ((state['visible'], minimized, maximized)) {
      (false, _, _) => '隐藏',
      (null, true, _) => '最小化（可见性未知）',
      (null, _, true) => '最大化（可见性未知）',
      (null, _, _) => '可见性未知',
      (_, true, _) => '最小化',
      (_, _, true) => '最大化',
      _ => '普通窗口',
    };
    final activityText = switch (state['active']) {
      true => '窗口活动：是',
      false => '窗口活动：否',
      _ => '',
    };
    final trayMenu = switch (state['trayMenu']) {
      final List items => items.whereType<Map>().toList(),
      _ => null,
    };
    const trayCommands = {
      'show': ['settings', 'window', 'show'],
      'hide': ['settings', 'window', 'hide'],
      'quit': ['settings', 'window', 'quit', '--force'],
    };
    final trayArgv = trayMenu == null ? null : [
      for (final item in trayMenu)
        if (item['enabled'] == true)
          if (trayCommands[item['id']] case final List<String> argv) argv,
    ];
    final executionConfirmed = windowAction?.matchesObservedState(state);
    final menuText = trayMenu?.map((item) =>
      "${item['label']}（${item['enabled'] == true ? '可用' : '禁用'}"
      "${item['default'] == true ? '，默认项' : ''}）",
    ).join('、');
    final trayCommandText = trayArgv?.map((argv) => 'sjxufe ${argv.join(' ')}').join('\n');
    return CliCommandResult(
      {
        ...state,
        'trayArgv': ?trayArgv,
        'action': action,
        'accepted': true,
        'executionConfirmed': ?executionConfirmed,
      },
      meta: const {'account': null, 'desktopHost': true},
      human: mutating
          ? 'Windows 已接受窗口${switch (action) {
              'minimize' => '最小化',
              'maximize' => '最大化',
              'toggle-maximize' => '最大化 / 还原切换',
              'hide' => '隐藏',
              'show' => '显示',
              _ => '还原',
            }}请求；当前状态：$statusText。'
            '${executionConfirmed == true ? '已观察到目标状态。' : '未确认达到目标状态。'}'
          : '窗口状态：$statusText。$activityText${_clientSizeText(state)}'
            '${menuText == null ? '' : '\n托盘菜单：$menuText。'}'
            '${trayCommandText?.isNotEmpty == true ? '\n$trayCommandText' : ''}',
    );
  }

  String _clientSizeText(Map<String, Object?> state) {
    final size = state['clientSize'];
    if (size is! Map) return '';
    String dimension(num value) => value.toStringAsFixed(value % 1 == 0 ? 0 : 2);
    return '\n客户区：${dimension(size['width'] as num)} × '
        '${dimension(size['height'] as num)} 逻辑像素。';
  }

  Future<CliCommandResult> _resizeWindow(CliRunContext ctx, CliException uncertain) async {
    final rest = ctx.options.rest;
    if (rest.length != 4) throw CliUsageException(usage);
    final width = int.tryParse(rest[2], radix: 10);
    final height = int.tryParse(rest[3], radix: 10);
    if (width == null || height == null || !DesktopThemeHost.validWindowSize(width, height)) {
      throw CliUsageException('客户区宽度须为 ${DesktopThemeHost.minWindowWidth}–'
          '${DesktopThemeHost.maxWindowDimension}，高度须为 ${DesktopThemeHost.minWindowHeight}–'
          '${DesktopThemeHost.maxWindowDimension} 的整数逻辑像素。');
    }
    final status = await DesktopThemeHost.tryControlWindow(
      dataDir: ctx.kernel.dataDir, beforeDispatch: ctx.ensureActive,
    );
    ctx.ensureActive();
    if (status?['resizeSupported'] != true) {
      throw CliException(
        CliErrorCode.unavailable,
        '需要同一数据目录下支持调整尺寸的 Windows GUI 正在运行。',
        details: {'reason': status == null ? 'no_desktop_host' : 'resize_unsupported'},
      );
    }
    final DesktopWindowResizeReceipt? reply;
    try {
      reply = await DesktopThemeHost.tryResizeWindow(
        dataDir: ctx.kernel.dataDir, width: width, height: height,
        beforeDispatch: () => ctx.beginRemoteWrite(uncertain),
      );
    } on LocalDataBusyException {
      throw uncertain;
    }
    ctx.endRemoteWrite();
    ctx.ensureActive();
    if (reply?.accepted != true) {
      final reason = reply?.reason ?? 'no_desktop_host';
      throw CliException(
        CliErrorCode.unavailable,
        switch (reason) {
          'hidden' || 'minimized' => '请先显示窗口，再调整客户区尺寸。',
          'maximized' => '请先还原窗口，再调整客户区尺寸。',
          'invalid_size' => '按当前窗口 DPI 和边框换算后，尺寸超出 Windows 可表示范围。',
          _ => 'Windows 未接受调整客户区尺寸的请求。',
        },
        details: {'reason': reason},
      );
    }
    final state = reply!.state!;
    return CliCommandResult(
      {
        ...state,
        'action': 'resize',
        'accepted': true,
        'executionConfirmed': reply.executionConfirmed,
        'requestedClientSize': {'width': width, 'height': height},
      },
      meta: const {'account': null, 'desktopHost': true},
      human: 'Windows 已接受调整客户区尺寸的请求。'
          '${reply.executionConfirmed ? '已观察到目标尺寸。' : '未确认达到目标尺寸。'}'
          '${_clientSizeText(state)}',
    );
  }

  Future<CliCommandResult> _windowHistory(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final service = switch (rest) {
      [_, _, 'open-service', final name] =>
        HomeServiceId.values.where((item) => item.name == name).firstOrNull,
      _ => null,
    };
    if (service != null && service.desktopPageId == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '该首页服务不支持桌面直达。',
        details: const {'reason': 'navigation_unavailable'},
      );
    }
    final (action, id) = switch (rest) {
      [_, _] => (null, null),
      [_, _, 'back'] => (DesktopHistoryAction.back, null),
      [_, _, 'forward'] => (DesktopHistoryAction.forward, null),
      [_, _, 'go', final id] when DesktopThemeHost.validWindowHistoryId(id) =>
        (DesktopHistoryAction.go, id),
      [_, _, 'open', final id] when DesktopThemeHost.validWindowPageId(id) =>
        (DesktopHistoryAction.open, id),
      [_, _, 'open-service', _] when service != null =>
        (DesktopHistoryAction.open, service.desktopPageId!),
      _ => throw CliUsageException(usage),
    };
    const meta = {'account': null, 'desktopHost': true};
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      DesktopThemeHost.unconfirmedWindowHistory,
    );
    final ({Map<String, Object?>? history})? reply;
    try {
      reply = await DesktopThemeHost.tryWindowHistory(
        dataDir: ctx.kernel.dataDir,
        action: action,
        id: id,
        beforeDispatch: action == null
            ? ctx.ensureActive
            : () => ctx.beginRemoteWrite(uncertain),
      );
    } on LocalDataBusyException {
      throw uncertain;
    }
    if (action != null) ctx.endRemoteWrite();
    ctx.ensureActive();
    final history = reply?.history;
    if (history == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '需要同一数据目录下支持路由历史的 Windows GUI 正在运行。',
        details: {'reason': reply == null ? 'no_desktop_host' : 'host_rejected'},
      );
    }
    if (action != null) {
      final source = history['source'];
      if (source == null) {
        throw CliException(
          CliErrorCode.unavailable,
          '当前没有可执行的导航；请重新读取窗口历史。',
          details: {'reason': 'navigation_unavailable'},
        );
      }
      return CliCommandResult(
        {
          'action': action.name,
          'source': source,
          if (action == DesktopHistoryAction.open) 'pageId': id,
          if (service != null) 'serviceId': service.name,
          'accepted': true,
          'executionConfirmed': false,
        },
        meta: meta,
        human: '已向${source == 'app' ? '应用' : '内嵌网页'}发出导航请求；未确认页面已切换。',
      );
    }
    final entries = (history['entries'] as List).cast<Map>();
    final pages = (history['pages'] as List? ?? []).cast<Map>();
    const prefix = ['settings', 'window', 'history'];
    final actions = <List<String>>[
      for (final direction in ['back', 'forward'])
        if (const {'app', 'webview'}.contains(history['${direction}Target']))
          [...prefix, direction],
      for (final entry in entries)
        if (entry['id'] case final String id when entry['canRestore'] == true &&
            id != history['currentId'] && DesktopThemeHost.validWindowHistoryId(id))
          [...prefix, 'go', id],
      for (final page in pages) [...prefix, 'open', page['id'] as String],
    ];
    final nodeNumbers = {
      for (final (index, entry) in entries.indexed)
        if (entry['id'] != null) entry['id']: index + 1,
    };
    String describeNode(Map entry) {
      final id = entry['id'];
      final parent = nodeNumbers[entry['parentId']];
      final current = id == history['currentId'];
      final tags = [
        if (entry['canRestore'] == false) '（不可恢复）',
        if (entry['activePath'] == true && !current) '（当前路径）',
        if (history['forwardTarget'] == 'app' && id == history['appForwardId'] &&
            entry['canRestore'] == true) '（前进目标）',
      ];
      return "#${nodeNumbers[id]} ${current ? '*' : ' '} ${entry['label']} [$id]"
          "${tags.join()}${parent == null ? '' : ' ← #$parent'}";
    }
    String targetLabel(Object? target) => switch (target) {
      'app' => '应用历史',
      'webview' => '内嵌网页',
      _ => '不可用',
    };
    return CliCommandResult(
      {...history, 'navigationArgv': actions},
      meta: meta,
      human: [
        '后退：${targetLabel(history['backTarget'])}',
        '前进：${targetLabel(history['forwardTarget'])}',
        if (entries.isEmpty) '没有路由历史。',
        for (final entry in entries) describeNode(entry),
        if (pages.isNotEmpty) '可直接打开的页面（open PAGE_ID）：',
        for (final page in pages) "  ${page['label']} [${page['id']}]",
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _requestWindowClose(
    CliRunContext ctx,
    DesktopWindowCloseAction action,
    CliException uncertain,
  ) async {
    final bool? accepted;
    try {
      accepted = await DesktopThemeHost.tryRequestWindowClose(
        dataDir: ctx.kernel.dataDir,
        action: action,
        beforeDispatch: () => ctx.beginRemoteWrite(uncertain),
      );
    } on LocalDataBusyException {
      throw uncertain;
    }
    ctx.endRemoteWrite();
    ctx.ensureActive();
    if (accepted != true) {
      throw CliException(
        CliErrorCode.unavailable,
        accepted == null
            ? '需要同一数据目录下运行中的 Windows GUI 才能关闭或退出窗口。'
            : '运行中的 Windows GUI 拒绝了窗口关闭或退出请求。',
        details: {'reason': accepted == null ? 'no_desktop_host' : 'host_rejected'},
      );
    }
    return CliCommandResult(
      {'action': action.name, 'accepted': true, 'executionConfirmed': false},
      meta: const {'account': null, 'desktopHost': true},
      human: action == DesktopWindowCloseAction.close
          ? '桌面应用已接收关闭请求，将按当前关闭设置执行；尚未确认窗口状态。'
          : '桌面应用已接收退出请求；尚未确认进程退出。',
    );
  }

  Future<CliCommandResult> _defaultBuilding(CliRunContext ctx) async {
    final options = ctx.options;
    final rest = options.rest;
    final campusCode = options.opt('campus')?.trim();
    final accountOption = options.opt('account')?.trim();
    if (options.has('stdin') || options.has('force') ||
        (options.has('campus') && (campusCode?.isEmpty ?? true)) ||
        (options.has('account') && (accountOption?.isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    if (rest.length > 1) {
      if (options.has('campus')) throw CliUsageException(usage);
      if (rest.length == 2 && rest[1] == 'clear' && !options.has('account')) {
        await ctx.kernel.saveDefaultPublicQueryBuilding(
          null, beforeWrite: ctx.ensureActive,
        );
        return CliCommandResult(
          const {'saved': null},
          meta: const {'source': 'local-settings'},
          human: '已清除默认教学楼',
        );
      }
      if (rest.length != 4 || rest[1] != 'set' ||
          rest[2].trim().isEmpty || rest[3].trim().isEmpty) {
        throw CliUsageException(usage);
      }
      final building = await ctx.kernel.setDefaultPublicQueryBuilding(
        account: await ctx.ensureAccount(),
        campusCode: rest[2].trim(),
        buildingCode: rest[3].trim(),
        beforeWrite: ctx.ensureActive,
      );
      return CliCommandResult(
        {'saved': building.toJson()},
        meta: const {'source': 'local-settings'},
        human: '已保存默认教学楼：${building.label}',
      );
    }

    final picker = await ctx.kernel.defaultPublicQueryBuildingPicker(
      account: await ctx.ensureAccount(),
      campusCode: campusCode,
    );
    final campus = picker.campus;
    final saved = picker.saved;
    final buildings = picker.buildings;
    final campuses = [
      for (final c in picker.campuses) {'code': c.code, 'displayName': c.displayName},
    ];
    if (buildings == null) {
      throw CliException(
        CliErrorCode.network,
        '楼房列表加载失败；校区目录仍可用。',
        hint: '可用 --campus CODE 选择其他校区。',
        details: {
          'reason': 'buildings_unavailable',
          'saved': saved?.toJson(),
          'campusCode': campus?.code,
          'campuses': campuses,
        },
      );
    }
    final buildingCode = campus == null
        ? null
        : saved?.codeInCampus(campus.code, buildings.map((b) => b.code));
    return CliCommandResult(
      {
        'saved': saved?.toJson(),
        'campusCode': campus?.code,
        'buildingCode': buildingCode,
        'campuses': campuses,
        'buildings': [
          for (final b in buildings) {'code': b.code, 'displayName': b.displayName},
        ],
      },
      meta: const {'source': 'ims-directory'},
      human: [
        '已保存：${saved?.label ?? '无'}',
        if (campus == null) ...[
          '尚未选中校区，可用 --campus CODE 指定：',
          for (final c in picker.campuses) '${c.code}  ${c.displayName}',
        ] else ...[
          '${campus.displayName}（${campus.code}）：',
          if (buildings.isEmpty) '没有可选楼房',
          for (final b in buildings) '${b.code}  ${b.displayName}',
        ],
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _calendarDisplay(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1 || ctx.options.has('stdin') ||
        ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
    final account = await ctx.kernel.resolveAccount(
      explicit: ctx.options.opt('account'),
    );
    final viewer = await ctx.kernel.calendarViewer(account: account);
    final prefs = await ctx.kernel.calendarDisplayPrefs();
    final options = prefs.markOptions(viewer);
    return CliCommandResult(
      {
        'preferences': prefs.toJson(),
        'viewer': {
          'enrollYear': viewer.enrollYear,
          'trainLevel': viewer.trainLevel,
          'label': viewer.label,
        },
        'categoryFilter': {
          'studentGroup': options.activeViewerGroup,
          'excludesStaffEvents': options.excludesStaffEvents,
          'label': options.categoryFilterLabel,
        },
      },
      meta: const {'source': 'local'},
      human: [prefs.badgeStyle.label, viewer.label, options.categoryFilterLabel]
          .join('；'),
    );
  }

  Future<CliCommandResult> _scheduleDisplay(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1 || ctx.options.has('stdin') ||
        ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
    final account = await ctx.kernel.resolveAccount(
      explicit: ctx.options.opt('account'),
    );
    final prefs = await ctx.kernel.scheduleDisplayPrefs();
    final summary = await ctx.kernel.scheduleWeekendSummary(
      account: account,
      now: ctx.now,
    );
    final counts = summary.counts;
    final (status, human) = counts != null
        ? ('ready', '本学期周六 ${counts.saturday} 门课，周日 ${counts.sunday} 门课')
        : account.isEmpty
        ? ('no_account', '没有选中的账号')
        : ('schedule_unavailable', '未取得该账号的本学期课表缓存');
    return CliCommandResult(
      {
        'status': status,
        'term': {'xn': summary.term.xn, 'xq': summary.term.xq},
        'preferences': prefs.toJson(),
        'weekendVisibility': scheduleWeekendVisibilityDescription,
        'weekendCourseCounts': counts == null ? null : {
          'saturday': counts.saturday, 'sunday': counts.sunday,
        },
      },
      meta: const {'source': 'local'},
      human: '$human；$scheduleWeekendVisibilityDescription',
    );
  }

  CliCommandResult _classReminderGuidance(CliOptions options) {
    const allowed = {'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh'};
    if (options.rest.length > 2 ||
        options.flags.keys.any((flag) => !allowed.contains(flag))) {
      throw CliUsageException('后台保护说明只接受可选厂商名。', hint: usage);
    }
    final guide = ClassReminderProtectionGuide(
      options.rest.length == 2 ? options.rest[1] : null,
    );
    const labels = [ClassReminderProtectionGuide.startupLabel,
      ClassReminderProtectionGuide.batteryLabel];
    const manualHint = ClassReminderProtectionGuide.manualHint;
    return CliCommandResult({
      'platform': 'android',
      'deviceStatus': 'not_checked',
      'title': guide.title,
      'body': guide.body,
      'settingsLabels': labels,
      'manualHint': manualHint,
    }, meta: const {'account': null, 'source': 'built-in'}, human: [
      guide.title, guide.body, 'GUI 按钮：${labels.join('、')}', manualHint,
      '仅提供 Android 设置说明，未访问设备或打开系统设置。',
    ].join('\n'));
  }

  CliCommandResult _classReminderTestPreview(CliRunContext ctx) {
    const allowed = {'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh'};
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((flag) => !allowed.contains(flag))) {
      throw CliUsageException('测试提醒预览不接受账号或发送参数。', hint: usage);
    }
    final plan = ClassReminderTestPlan(ctx.now);
    final delay = classTestReminderDelay.inSeconds;
    final duration = classTestReminderLifetime.inSeconds;
    return CliCommandResult({
      'previewOnly': true,
      'platform': 'android',
      'title': plan.title,
      'body': plan.body,
      'delaySeconds': delay,
      'dismissAfterSeconds': duration,
      'triggerAt': plan.when.toIso8601String(),
      'dismissAt': plan.dismissAt.toIso8601String(),
      'ongoing': plan.ongoing,
      'countdown': plan.countdown,
      'preferExact': plan.preferExact,
    }, meta: const {'account': null, 'source': 'built-in'},
      human: '${plan.title}\n${plan.body}\n预计 $delay 秒后出现，显示 $duration 秒（仅预览，未排期）。',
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
    if ((action == 'edit' || action == 'undo') &&
        options.boolOf('stdin') && !hasForce) {
      return _changeHomeGrid(ctx, undo: action == 'undo');
    }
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

  Future<CliCommandResult> _changeHomeGrid(
    CliRunContext ctx, {required bool undo}
  ) async {
    final line = await ctx.readInputLine?.call();
    final Object? raw;
    try {
      raw = jsonDecode(line ?? '');
    } on FormatException {
      throw CliUsageException('请通过 --stdin 提供一行宫格操作 JSON。');
    }
    final keys = undo
        ? const {'expectedSavedLayout', 'previousSavedLayout'}
        : const {'expectedSavedLayout', 'cols', 'from', 'to', 'single', 'edge', 'cuts'};
    if (raw is! Map<String, dynamic> || raw.keys.any((key) => !keys.contains(key))) {
      throw CliUsageException('宫格操作 JSON 格式无效。');
    }
    final input = raw;
    HomeGridLayout? snapshot(String key) {
      if (input.containsKey(key)) {
        final value = input[key];
        if (value == null) return null;
        final parsed = HomeGridLayout.parseImport(value);
        if (parsed != null) return parsed;
      }
      throw CliUsageException('宫格操作必须提供有效的 $key（默认布局用 null）。');
    }

    Never conflict() => throw CliException(
      CliErrorCode.usage, '首页宫格存档已变化，未写入。',
      hint: '重新执行 settings home-grid show 核对存档。',
      details: const {'reason': 'home_grid_conflict'},
    );
    const meta = {'source': 'local-settings'};
    final expected = snapshot('expectedSavedLayout');
    if (undo) {
      final previous = snapshot('previousSavedLayout');
      if (!await ctx.kernel.restoreHomeGridLayout(
        expectedSavedLayout: expected,
        previousSavedLayout: previous,
        beforeWrite: ctx.ensureActive,
      )) {
        conflict();
      }
      return CliCommandResult(
        {'savedLayout': previous?.toJson()}, meta: meta,
        human: '已恢复首页宫格的先前布局。',
      );
    }

    final cols = input['cols'];
    if (cols is! int || cols < 1 || cols > kHomeGridMaxColumns) {
      throw CliUsageException('操作列数必须是 1..$kHomeGridMaxColumns 的整数。');
    }
    GridCell cell(Object? value) {
      if (value case [final int x, final int y]
          when x >= 0 && x < cols && y >= 0 && y <= kHomeGridMaxImportRow) {
        return (x: x, y: y);
      }
      throw CliUsageException('宫格坐标必须是有效的零基整数对 [列,行]。');
    }

    final HomeGridEdit edit;
    if (input.containsKey('cuts')) {
      final cuts = input['cuts'];
      if (cuts is! List || cuts.isEmpty ||
          const ['from', 'to', 'single', 'edge'].any(input.containsKey)) {
        throw CliUsageException('cuts 必须是非空的缝列表，且不可与拖动参数同用。');
      }
      edit = HomeGridCut(cuts.map((cut) {
        if (cut case [final a, final b]) return (a: cell(a), b: cell(b));
        throw CliUsageException('每条缝须提供两个相邻坐标。');
      }));
    } else {
      final single = input['single'];
      if (input.containsKey('single') && single is! bool) {
        throw CliUsageException('single 必须是布尔值。');
      }
      final edge = HomeGridMergeEdge.values.where((e) => e.name == input['edge']).firstOrNull;
      if (input.containsKey('edge') && edge == null) {
        throw CliUsageException('edge 必须是 left、right、top 或 bottom。');
      }
      edit = HomeGridDrag(from: cell(input['from']), to: cell(input['to']),
        single: single == true, edge: edge);
    }

    final change = await ctx.kernel.editHomeGrid(
      cols: cols, expectedSavedLayout: expected, edit: edit, beforeWrite: ctx.ensureActive,
    );
    switch (change.status) {
      case HomeGridChangeStatus.conflict:
        conflict();
      case HomeGridChangeStatus.invalid:
        throw CliUsageException('无法应用此宫格操作：请检查来源、落点、外露边或卡片内部格缝。');
      case HomeGridChangeStatus.saved:
      case HomeGridChangeStatus.unchanged:
        final changed = change.status == HomeGridChangeStatus.saved;
        return CliCommandResult({
          'changed': changed,
          'savedLayout': change.layout?.toJson(),
          'previousSavedLayout': change.previous?.toJson(),
        }, meta: meta, human: changed ? '已保存首页宫格布局。' : '首页宫格布局未变化。');
    }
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
    if (action == 'guide' && args.length == 1 &&
        !ctx.options.has('stdin') && !ctx.options.has('force')) {
      const guide = platformGuidGuide;
      const setCommand = 'sjxufe settings guid set --stdin';
      const clearCommand = 'sjxufe settings guid clear --force';
      const manualInput = 'CLI 不自动获取标识。已有标识时，通过标准输入提供'
          '一行 UTF-8 JSON：{"guid":"..."}；不要把原值放进命令参数。';
      return CliCommandResult(
        {
          'title': guide.title,
          'description': guide.description,
          'privacyNotice': guide.privacyNotice,
          'automaticCaptureAvailableInCli': false,
          'manualInput': manualInput,
          'setCommand': setCommand,
          'clearCommand': clearCommand,
          'clearConfirmation': {
            'title': guide.clearConfirmation.title,
            'message': guide.clearConfirmation.message,
            'confirmLabel': guide.clearConfirmation.confirmLabel,
          },
        },
        meta: const {'source': 'built-in', 'account': null},
        human: [guide.title, guide.description, guide.privacyNotice,
          manualInput, setCommand, guide.clearConfirmation.message,
          clearCommand].join('\n'),
      );
    }
    if (action == 'status' && args.length <= 1 && !stdin && !force) {
      final display = PlatformGuidCardDisplay(await ctx.kernel.platformGuid());
      return CliCommandResult(
        {
          'configured': display.configured,
          'masked': ?display.masked,
          'display': {
            'statusLabel': display.statusLabel,
            'message': display.message,
            'actionLabel': display.actionLabel,
          },
        },
        meta: const {'source': 'local-settings'},
        human: '平台 GUID ${display.statusLabel}\n${display.message}',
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
          guid = decoded['guid'] as String;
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

  void _validateDesktopStatusOptions(CliRunContext ctx) {
    if (ctx.options.rest.length != 1 ||
        ctx.options.has('stdin') || ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
  }

  Future<String?> _desktopStatusAccount(
    CliRunContext ctx, {
    bool allowNoAccount = false,
  }) async {
    _validateDesktopStatusOptions(ctx);
    final account = allowNoAccount && !ctx.options.has('account')
        ? await ctx.kernel.resolveAccount()
        : await ctx.ensureAccount();
    if (account.isEmpty) return null;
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

  /// The keys match the account ledger, but these switches are device-wide.
  Map<String, bool> _alertSwitches(Map prefs) => {
    for (final key in _alertLabels.keys) key: prefs['${key}Enabled'] == true,
  };

  String _alertSwitchText(Map<String, bool> switches) => [
    for (final entry in _alertLabels.entries)
      '${entry.value} ${switches[entry.key] == true ? '开启' : '关闭'}',
  ].join('、');

  Future<CliCommandResult> _alertsCheck(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1 || ctx.options.has('cached') ||
        ctx.options.has('no-refresh') || ctx.options.has('force')) {
      throw CliUsageException(usage);
    }
    if (ctx.offline) {
      throw CliUsageException('alerts-check 需要联网；离线请改用 alerts-status。');
    }
    final account = (await _desktopStatusAccount(ctx))!;
    final recording = ctx.options.has('record');
    final result = recording
        ? await ctx.kernel.recordDesktopAlerts(account, ctx.now)
        : await ctx.kernel.previewDesktopAlerts(account, ctx.now);
    final statuses = _alertStatuses(result?.state ?? const AlertState());
    final candidates = result?.notifications ?? const [];
    final unavailableReadings = [
      if (result != null)
        for (final kind in result.unavailableReadings) kind.name,
    ];
    return CliCommandResult(
      {
        'account': account,
        'preview': !recording,
        'delivery': 'not_attempted',
        'checkStatus': result == null ? 'disabled' : 'checked',
        'checkedAt': result?.state.lastCheckAt?.toIso8601String(),
        'statuses': statuses,
        'unavailableReadings': unavailableReadings,
        'candidates': [
          for (final n in candidates)
            {'id': n.id, 'title': n.title, 'body': n.body, 'route': n.route},
        ],
      },
      meta: {
        'account': account,
        'source': recording ? 'desktop-alert-ledger' : 'desktop-alert-preview',
      },
      human: [
        if (result == null) '所有预警均未开启，未执行检查'
        else recording
            ? '检查已记录：${candidates.length} 条候选提醒（未发送系统通知）'
            : '检查预览：${candidates.length} 条候选提醒（未发送、未更新预警账本）',
        if (unavailableReadings.isNotEmpty)
          '本次缺少判定数据：${unavailableReadings.map((key) => _alertLabels[key] ?? key).join('、')}',
        for (final entry in statuses.entries)
          if (entry.value != null) '${_alertLabels[entry.key]}：${entry.value}',
        for (final n in candidates) '${n.title}：${n.body}',
      ].join('\n'),
    );
  }

  CliCommandResult _alertsTestPreview(CliRunContext ctx) {
    if (ctx.options.has('account') || ctx.options.has('cached') ||
        ctx.options.has('no-refresh') || ctx.options.has('force') ||
        ctx.options.rest.length != 1) {
      throw CliUsageException(usage);
    }
    return CliCommandResult(
      {
        'title': alertTestNotificationTitle,
        'body': alertTestNotificationBody,
        'sent': false,
      },
      meta: const {'source': 'shared-alert-test-notification'},
      human: '$alertTestNotificationTitle\n$alertTestNotificationBody\n（仅预览，未发送）',
    );
  }

  Future<CliCommandResult> _checkAndSend(
    CliRunContext ctx, {
    required bool noticePush,
  }) async {
    const flags = {'data-dir', 'timeout', 'json', 'human', 'verbose'};
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException(usage);
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      noticePush ? DesktopThemeHost.unconfirmedNoticePushCheck
          : DesktopThemeHost.unconfirmedAlertCheck,
    );
    final data = await (() async {
      void beforeDispatch() => ctx.beginRemoteWrite(uncertain);
      if (noticePush) {
        return (await DesktopThemeHost.tryCheckNoticePush(
          dataDir: ctx.kernel.dataDir, beforeDispatch: beforeDispatch,
        ))?.toJson();
      }
      return (await DesktopThemeHost.tryCheckAlerts(
        dataDir: ctx.kernel.dataDir, beforeDispatch: beforeDispatch,
      ))?.toJson();
    })().onError<LocalDataBusyException>((_, _) => throw uncertain);
    ctx.endRemoteWrite();
    ctx.ensureActive();
    if (data == null) {
      throw CliException(
        CliErrorCode.unavailable,
        noticePush ? '需要同一数据目录下支持学习通检查且已就绪的 Windows GUI。'
            : '需要同一数据目录下支持预警检查且已就绪的 Windows GUI。',
      );
    }
    return CliCommandResult(
      {...data, 'deliveryConfirmed': false},
      meta: const {'account': null, 'desktopHost': true},
      human: '检查状态：${data['checkStatus']}；候选 ${data['candidateCount']} 条，'
          '尝试 ${data['attemptedCount']} 条，Windows 接受 ${data['acceptedCount']} 条（不保证显示）；'
          '本次结果${data['ledgerRecorded'] == true ? '已写账' : '未写账'}。',
    );
  }

  Future<CliCommandResult> _sendDesktopTest(
    CliRunContext ctx,
    DesktopTestNotification kind,
  ) async {
    const flags = {'data-dir', 'timeout', 'json', 'human', 'verbose'};
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException(usage);
    }
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      DesktopThemeHost.unconfirmedAlertTest,
      details: const {'reason': 'receipt_unconfirmed'},
    );
    final bool? accepted;
    try {
      accepted = await DesktopThemeHost.tryPresentTest(
        dataDir: ctx.kernel.dataDir,
        kind: kind,
        beforeDispatch: () => ctx.beginRemoteWrite(uncertain),
      );
    } on LocalDataBusyException {
      throw uncertain;
    }
    ctx.endRemoteWrite();
    ctx.ensureActive();
    if (accepted == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '需要同一数据目录下运行中的 Windows GUI 才能发送测试通知。',
        details: const {'reason': 'no_desktop_host'},
      );
    }
    if (!accepted) {
      throw CliException(
        CliErrorCode.unavailable,
        '未获得 Windows 托盘的接受确认，请检查应用版本与系统托盘。',
        details: const {'reason': 'host_rejected'},
      );
    }
    return CliCommandResult(
      const {'accepted': true, 'deliveryConfirmed': false},
      meta: const {'account': null, 'desktopHost': true},
      human: 'Windows 已接受测试通知请求；不保证通知已显示。',
    );
  }

  CliCommandResult _noticePushTestPreview(CliRunContext ctx) {
    if (ctx.options.has('account') || ctx.options.has('force') ||
        ctx.options.has('no-refresh') || ctx.options.rest.length != 1) {
      throw CliUsageException(usage);
    }
    return CliCommandResult(
      {
        'sent': false,
        'notifications': {
          'android': {
            'title': chaoxingNoticePushTestTitle,
            'body': chaoxingNoticePushAndroidTestBody,
          },
          'windows': {
            'title': chaoxingNoticePushTestTitle,
            'body': chaoxingNoticePushWindowsTestBody,
          },
        },
      },
      meta: const {'source': 'shared-chaoxing-test-notification'},
      human: [
        'Android：$chaoxingNoticePushTestTitle',
        chaoxingNoticePushAndroidTestBody,
        'Windows：$chaoxingNoticePushTestTitle',
        chaoxingNoticePushWindowsTestBody,
        '（仅预览，未发送）',
      ].join('\n'),
    );
  }

  Future<Map<String, dynamic>?> _hostedNotificationStatus(
    CliRunContext ctx, {
    required bool alerts,
  }) async {
    _validateDesktopStatusOptions(ctx);
    // Consult the host before opening any Hive box. The CLI could otherwise
    // hold an account box that the host needs to resolve the current account.
    // The host only projects its current account. Never substitute it for
    // a caller's explicit account selection.
    if (ctx.options.has('account')) return null;
    return DesktopThemeHost.tryNotificationStatus(
      dataDir: ctx.kernel.dataDir,
      alerts: alerts,
      beforeDispatch: ctx.ensureActive,
    );
  }

  Future<CliCommandResult> _alertsStatus(CliRunContext ctx) async {
    String? account;
    late AlertState state;
    late AlertPrefs prefs;
    final reply = await _hostedNotificationStatus(ctx, alerts: true);
    if (reply == null) {
      account = await _desktopStatusAccount(ctx, allowNoAccount: true);
      state = account == null
          ? const AlertState()
          : alertStateForAccount(
              await ctx.kernel.desktopAlertStateStore().read(), account,
            );
      prefs = await ctx.kernel.alertPreferences();
    } else {
      account = reply['account'] as String?;
      state = AlertState.fromJson(reply['state'] as Map<String, dynamic>);
      prefs = AlertPrefs.fromJson(reply['prefs'] as Map<String, dynamic>);
    }
    final status = alertStatus(prefs: prefs, state: state, background: false);
    final switches = _alertSwitches(prefs.toJson());
    final statuses = _alertStatuses(state);
    final checkedAt = state.lastCheckAt?.toIso8601String();
    final lastResult = _nonEmptyStatus(state.lastResult);
    return CliCommandResult(
      {
        'account': account,
        'enabled': prefs.anyEnabled,
        'enabledByType': switches,
        'intervalMinutes': status.intervalMinutes,
        'status': status.code,
        'statusText': status.text,
        'lastCheckAt': checkedAt,
        'lastResult': lastResult,
        'statuses': statuses,
      },
      meta: {
        'account': account,
        'source': account == null ? 'local-settings' : 'desktop-alert-ledger',
        if (reply != null) 'desktopHost': true,
      },
      human: [
        status.text,
        '本机开关：${_alertSwitchText(switches)}',
        if (checkedAt != null && !prefs.anyEnabled)
          '历史记录：$checkedAt · ${lastResult ?? '检查完成'}'
        else if (checkedAt != null) '检查时间：$checkedAt',
        for (final entry in statuses.entries)
          if (entry.value != null)
            '${_alertLabels[entry.key]}${switches[entry.key] == true ? '' : '（历史记录）'}：${entry.value}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _noticePushStatus(CliRunContext ctx) async {
    String? account;
    late ChaoxingNoticePushConfig config;
    late ChaoxingNoticePushState state;
    int? lastNewCount;
    final reply = await _hostedNotificationStatus(ctx, alerts: false);
    if (reply == null) {
      account = await _desktopStatusAccount(ctx, allowNoAccount: true);
      config = await ctx.kernel.chaoxingNoticePushConfig();
      final desktopStatus = account == null
          ? null
          : await ctx.kernel.desktopNoticePushStateStore().readStatus(account);
      state = desktopStatus?.state ?? const ChaoxingNoticePushState();
      lastNewCount = desktopStatus?.lastNewCount;
    } else {
      account = reply['account'] as String?;
      config = ChaoxingNoticePushConfig.fromJson(reply['prefs'] as Map<String, dynamic>);
      final fields = reply['state'] as Map<String, dynamic>;
      state = ChaoxingNoticePushState.fromJson(fields);
      lastNewCount = fields['lastNewCount'] as int?;
    }
    final status = chaoxingNoticePushStatus(
      config: config, state: state, now: ctx.now, background: false,
    );
    final checkedAt = state.lastCheckAt?.toIso8601String();
    final lastResult = _nonEmptyStatus(state.lastResult);
    final challengeUntil = state.challengeUntil;
    final sessionBlockedUntil = state.sessionBlockedUntil;
    return CliCommandResult(
      {
        'account': account,
        'enabled': config.enabled,
        'intervalMinutes': config.safeIntervalMinutes,
        'status': status.code,
        'statusText': status.text,
        'lastCheckAt': checkedAt,
        'lastResult': lastResult,
        'lastNewCount': lastNewCount,
        'challengeUntil': challengeUntil?.toIso8601String(),
        'sessionBlockedUntil': sessionBlockedUntil?.toIso8601String(),
      },
      meta: {
        'account': account,
        'source': account == null ? 'local-settings' : 'desktop-notice-push-ledger',
        if (reply != null) 'desktopHost': true,
      },
      human: [
        status.text,
        '检查频率：${chaoxingNoticePushIntervalLabel(config.safeIntervalMinutes)}',
        if (checkedAt != null && status.code != 'checked')
          '历史记录：$checkedAt${lastResult == null ? '' : ' · $lastResult'}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _imsSession(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.length > 2 ||
        (args.length == 2 && !const {'status', 'refresh'}.contains(args.last))) {
      throw CliUsageException(usage);
    }
    final refresh = args.length == 2 && args.last == 'refresh';
    final selected = refresh
        ? await ctx.ensureAccount()
        : await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account'));
    if (selected.isNotEmpty && await ctx.kernel.savedAccount(selected) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final account = selected.isEmpty ? null : selected;
    final session = ctx.kernel.imsSessionForAccount(selected);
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
        details: {
          'probe': result!.probe.name,
          'probeLabel': imsProbeLabel(result.probe),
          'refreshOutcome': imsRefreshOutcomeText(
            probe: result.probe,
            success: false,
          ),
        },
      );
    }
    final local = await session.localStatus();
    final issuedAtLabel = ImsSessionDisplay.issuedAtLabel(local.issuedAt);
    final refreshOutcome = result == null
        ? null
        : imsRefreshOutcomeText(probe: result.probe, success: true);
    return CliCommandResult(
      {
        'account': account,
        'hasSession': local.hasSession,
        'phase': local.phase.name,
        'statusLabel': imsLocalSessionLabel(
          hasSession: local.hasSession,
          renewalFailed: local.phase == ImsSessionPhase.failed,
        ),
        'issuedAt': local.issuedAt?.toIso8601String(),
        if (result != null) 'probe': result.probe.name,
        if (result != null) 'probeLabel': imsProbeLabel(result.probe),
        if (result != null) 'renewed': result.renewed,
        'display': {
          'title': ImsSessionDisplay.title,
          'subtitle': ImsSessionDisplay.subtitle,
          'issuedAtLabel': issuedAtLabel,
          'refreshLabel': ImsSessionDisplay.refreshLabel,
          'refreshNotice': ImsSessionDisplay.refreshNotice,
          'refreshOutcome': refreshOutcome,
        },
      },
      meta: {'account': account, 'source': refresh ? 'ims-session' : 'local'},
      human: [
        refreshOutcome ??
            (local.hasSession ? '本地有教务会话（未探活）' : '本地没有教务会话'),
        ImsSessionDisplay.title,
        ImsSessionDisplay.subtitle,
        issuedAtLabel,
        '${ImsSessionDisplay.refreshLabel}：${ImsSessionDisplay.refreshNotice}',
      ].join('\n'),
    );
  }
}
