/// CLI entry points for the shared settings sections. Listing them does not
/// run the commands or imply that every control has a CLI equivalent.
library;

import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_settings_guide.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs_storage.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_start_reminder.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/settings/data/theme_storage.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs_storage.dart';
import 'package:smarter_jxufe/features/settings/domain/settings_pinned_profile.dart';
import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

const _profileArgv = [
  ['student', '--profile-cards', '--cached'],
  ['avatar', 'show', '--cached'],
  ['accounts', 'list', '--cached'],
];

Map<String, Object> settingsPinnedProfileJson() => {
  'title': SettingsPinnedProfile.title,
  'subtitle': SettingsPinnedProfile.subtitle,
  'actionLabel': SettingsPinnedProfile.actionLabel,
  'actionSubtitle': SettingsPinnedProfile.actionSubtitle,
  'entries': [for (final argv in _profileArgv) {'argv': argv}],
};

String settingsPinnedProfileHuman() => [
  '${SettingsPinnedProfile.title}：${SettingsPinnedProfile.subtitle}',
  for (final argv in _profileArgv) '  sjxufe ${argv.join(' ')}',
].join('\n');

typedef _Choice = ({String value, String label});
typedef _Entry = ({
  String kind,
  String usage,
  List<_Choice>? choices,
  ({String title, String note})? guide,
  bool requiresRunningWindowsGui,
});

_Entry _read(String usage, {bool requiresRunningWindowsGui = false}) =>
    (kind: 'read', usage: 'sjxufe $usage', choices: null, guide: null,
        requiresRunningWindowsGui: requiresRunningWindowsGui);
_Entry _write(String usage, {
  List<_Choice>? choices,
  bool requiresRunningWindowsGui = false,
}) => (kind: 'write', usage: 'sjxufe $usage', choices: choices, guide: null,
    requiresRunningWindowsGui: requiresRunningWindowsGui);
_Entry _windowsNotification(String operation) =>
    _write('settings $operation', requiresRunningWindowsGui: true);
_Entry _preview(String usage) =>
    (kind: 'preview', usage: 'sjxufe $usage', choices: null, guide: null,
        requiresRunningWindowsGui: false);
_Entry _set(String key, {List<_Choice>? choices}) =>
    _write('settings set $key VALUE', choices: choices);
_Entry _reset(String key) => _write('settings reset $key');

_Entry _alertPicker<T>(String key, AlertPicker<T> picker, String Function(T) encode) => (
  kind: 'write',
  usage: 'sjxufe settings set $key VALUE',
  choices: [
    for (final (value, label) in picker.options)
      (value: encode(value), label: label),
  ],
  guide: (title: picker.title, note: picker.note),
  requiresRunningWindowsGui: false,
);

String _numberArgument(num value) => value.toString().replaceFirst(RegExp(r'\.0$'), '');

List<_Choice> _homeworkDeadlineFormatChoices() => [
  for (final format in HomeworkDeadlineFormat.values)
    (value: format.name, label: format.label),
];

List<_Entry> _entries(SettingsSection section) => switch (section) {
  SettingsSection.appearance => [
    _read('settings show'),
    _read('settings background'),
    _set('theme_mode', choices: [
      for (final option in themeModeOptions)
        (value: option.id, label: option.label),
    ]),
    _set('theme_accent', choices: [
      for (final option in kThemeAccentOptions)
        (value: option.id, label: option.label),
    ]),
    _set('background_app_image'),
    _set('background_splash_image'),
    _set('background_overlay_alpha'),
    _reset('background_overlay_alpha'),
    _set('background_blur'),
    _reset('background_blur'),
    _set('window_buttons_style', choices: [
      for (final style in WindowButtonsStyle.values)
        (value: style.name, label: windowButtonsStyleLabel(style)),
    ]),
    _set('window_swap_sides'),
    _set('window_close_to_tray'),
    _read('settings window status', requiresRunningWindowsGui: true),
    for (final action in DesktopWindowAction.values)
      _write('settings window ${action.command}', requiresRunningWindowsGui: true),
    _write('settings window close', requiresRunningWindowsGui: true),
    _write('settings window quit --force', requiresRunningWindowsGui: true),
    _read('settings window history', requiresRunningWindowsGui: true),
    _write('settings window history back', requiresRunningWindowsGui: true),
    _write('settings window history forward', requiresRunningWindowsGui: true),
    _write('settings window history go ID', requiresRunningWindowsGui: true),
    _write('settings window history open PAGE_ID', requiresRunningWindowsGui: true),
    _write('settings window history open-service SERVICE_ID', requiresRunningWindowsGui: true),
  ],
  SettingsSection.aiAssistant => [
    _read('settings show'),
    _read('ai profiles'),
    _read('ai profile PROFILE_ID --show-sensitive'),
    _read('ai presets'),
    _write('ai create --stdin'),
    _write('ai edit PROFILE_ID --stdin'),
    _write('ai use PROFILE_ID'),
    _preview('ai delete-preview PROFILE_ID'),
    _write('ai delete PROFILE_ID --force'),
    _read('ai models [PROFILE_ID|--stdin]'),
    _read('ai test [PROFILE_ID|--stdin]'),
    _write('ai chat PROMPT...'),
    _set('ai_floating_ball'),
    _set('ai_max_tool_rounds', choices: [
      for (var rounds = kAiMinToolRounds; rounds <= kAiMaxToolRoundsLimit; rounds++)
        (value: '$rounds', label: '$rounds 轮'),
    ]),
  ],
  SettingsSection.campus => [
    _read('campus list'),
    _read('campus hint'),
    _set('my_campus'),
    _set('campus_map_style'),
    _write('campus set ID'),
    _write('campus clear'),
    _write('campus sync'),
  ],
  SettingsSection.scope => [_read('settings show')],
  SettingsSection.homeLayout => [
    _read('settings show'),
    _set('home_layout', choices: [
      for (final layout in HomeLayout.values)
        (value: layout.name, label: layout.label),
    ]),
    _set('home_sidebar_side', choices: [
      for (final side in HomeSidebarSide.values) (value: side.name, label: side.label),
    ]),
    _set('home_auto_collapse_sidebar'),
    _set('home_card_style', choices: [
      for (final style in HomeCardStyle.values)
        (value: style.name, label: style.label),
    ]),
    _set('home_card_gap'),
    _reset('home_card_gap'),
    _set('home_card_radius'),
    _reset('home_card_radius'),
    _set('home_sidebar_card_shadow'),
    _set('home_content_card_shadow'),
    _set('home_sidebar_card_glass'),
    _set('home_content_card_glass'),
    _set('home_card_glass_blur'),
    _reset('home_card_glass_blur'),
    _read('settings home-grid show [--cols N]'),
    _write('settings home-grid apply --stdin'),
    _write('settings home-grid edit --stdin'),
    _write('settings home-grid undo --stdin'),
    _write('settings home-grid reset --force'),
  ],
  SettingsSection.bottomNav => [
    _read('settings show'),
    _set('bottom_nav_items'),
    _set('bottom_nav_left'),
    _set('bottom_nav_right'),
  ],
  SettingsSection.calendar => [
    _read('settings calendar-display [--account ID]'),
    _set('calendar_badge_style', choices: [
      for (final style in CalendarBadgeStyle.values)
        (value: style.name, label: style.label),
    ]),
    _set('calendar_always_show_military'),
    _set('calendar_filter_by_category'),
  ],
  SettingsSection.schedule => [
    _read('settings schedule-display [--account ID]'),
    _set('schedule_show_saturday'),
    _set('schedule_show_sunday'),
    _set('schedule_show_grid_lines'),
  ],
  SettingsSection.classReminder => [
    _read('settings show'),
    _set('class_reminder_enabled'),
    _set('class_reminder_lead_minutes', choices: [
      for (final minutes in classReminderLeadOptions)
        (value: minutes.toString(), label: classReminderLeadLabel(minutes)),
    ]),
    _preview('settings class-reminder-plan [--account ID]'),
    _preview('settings class-reminder-test-preview'),
    _read('settings class-reminder-guidance [MANUFACTURER]'),
  ],
  SettingsSection.libraryEdu => [
    _read('settings show'),
    _set('library_edu_answer_mode', choices: [
      for (final mode in TsgxsAnswerMode.values)
        (value: mode.name, label: mode.label),
    ]),
  ],
  SettingsSection.platformGuid => [
    _read('settings guid guide'),
    _read('settings guid status'),
    _write('settings guid set --stdin'),
    _write('settings guid clear --force'),
  ],
  SettingsSection.liveClass => [
    _read('live-class [--cached|--prefer-cache]'),
    _read('live-class --watch-seconds N [--timeout SECONDS] [--cached|--prefer-cache]'),
  ],
  SettingsSection.imsSession => [
    _read('settings ims-session status [--account ID]'),
    _write('settings ims-session refresh [--account ID]'),
  ],
  SettingsSection.publicQuery => [
    _write('settings set public_query_default_building JSON|none'),
    _read('settings default-building [--campus CODE] [--account ID]'),
    _write('settings default-building set CAMPUS_CODE BUILDING_CODE [--account ID]'),
    _write('settings default-building clear'),
  ],
  SettingsSection.cloudSync => [
    _read('library-sync local-status [--account ID]'),
    _read('library-sync status [--account ID]'),
    _preview('library-sync upload [--account ID]'),
    _preview('library-sync restore [--account ID]'),
    _preview('library-sync auto-upload --cached [--if-changed] [--account ID]'),
    _preview('library-sync enable --cached'),
    _preview('library-sync clear --cached [--account ID]'),
    _write('library-sync enable --confirm-disclosure [--account ID]'),
    _write('library-sync disable [--account ID]'),
    _write('library-sync upload --force [--account ID]'),
    _write('library-sync auto-upload --force [--if-changed] [--account ID]'),
    _write('library-sync restore --force --snapshot-id ID --account ID'),
    _write('library-sync clear --account ID --force'),
  ],
  SettingsSection.homeWidget => [
    _read('settings home-widgets catalog'),
    _preview('settings home-widgets dashboard [--size TAG] [--account ID] [--cached]'),
    _preview('settings home-widgets (electricity|grades) [--size TAG] [--account ID] [--cached]'),
  ],
  SettingsSection.chaoxingNotice => [
    _read('settings notice-push-status [--account ID]'),
    _preview('chaoxing check-now --push-preview [--account ID]'),
    _write('chaoxing check-now --record [--account ID]'),
    _set('chaoxing_notice_push_enabled'),
    _set('chaoxing_notice_push_interval_minutes', choices: [
      for (final minutes in chaoxingNoticePushIntervals)
        (value: minutes.toString(), label: chaoxingNoticePushIntervalLabel(minutes)),
    ]),
    _preview('settings notice-push-test-preview'),
    _windowsNotification(DesktopTestNotification.noticePush.operation),
    _windowsNotification(DesktopThemeHost.noticePushCheckOperation),
  ],
  SettingsSection.alerts => [
    _read('settings show'),
    _read('settings alerts-status [--account ID]'),
    _preview('settings alerts-check [--account ID]'),
    _write('settings alerts-check --record [--account ID]'),
    _windowsNotification(DesktopThemeHost.alertCheckOperation),
    _preview('settings alerts-test-preview'),
    _windowsNotification(DesktopTestNotification.alerts.operation),
    _set('alerts_electricity_enabled'),
    _alertPicker('alerts_electricity_mode', alertElectricityModePicker, (mode) => mode.key),
    _alertPicker('alerts_electricity_threshold', alertElectricityThresholdPicker, _numberArgument),
    _alertPicker('alerts_electricity_days_threshold', alertElectricityDaysPicker, _numberArgument),
    _set('alerts_net_fee_enabled'),
    _alertPicker('alerts_net_fee_days', alertNetFeeDaysPicker, _numberArgument),
    _set('alerts_net_fee_manual_expire_on'),
    _set('alerts_grade_enabled'),
    _set('alerts_grade_score_enabled'),
    _set('alerts_rank_enabled'),
    _set('alerts_tice_enabled'),
    _set('alerts_volunteer_enabled'),
  ],
  SettingsSection.homeworkDeadline => [
    _read('settings show'),
    _set('homework_deadline_threshold_days', choices: [
      for (var days = kHomeworkDeadlineMinDays;
          days <= kHomeworkDeadlineMaxDays; days++)
        (value: days.toString(), label: homeworkDeadlineDaysLabel(days)),
    ]),
    _set('homework_deadline_before_threshold', choices: _homeworkDeadlineFormatChoices()),
    _set('homework_deadline_after_threshold', choices: _homeworkDeadlineFormatChoices()),
  ],
};

List<String> _notInCli(SettingsSection section) => switch (section) {
  SettingsSection.appearance => ['系统文件选择器（CLI 可传入图片路径）'],
  SettingsSection.aiAssistant => ['显示或拖动 GUI 悬浮球（可修改开关）'],
  SettingsSection.bottomNav => ['渲染底栏（当前版本在 GUI 中也停用）'],
  SettingsSection.classReminder => ['打开 Android 启动管理或电池设置、系统通知权限、实际排期与测试投递'],
  SettingsSection.platformGuid => ['Windows GUI 一键获取与系统剪贴板导入（CLI 仅接收显式提供的标识）'],
  SettingsSection.liveClass => ['Android 通知栏常驻倒计时及其页面内临时开关（不保存为偏好）'],
  SettingsSection.cloudSync => ['变更后防抖及应用回前台时自动触发云同步'],
  SettingsSection.homeWidget => ['在 Android 启动器固定小组件及查看已放置数量'],
  SettingsSection.chaoxingNotice =>
    ['后台调度、系统通知权限和 Android 通知投递'],
  SettingsSection.alerts => ['后台调度、系统通知权限和 Android 通知投递'],
  _ => const [],
};

List<String> _openSectionArgv(SettingsSection section) =>
    ['settings', 'window', 'history', 'open', section.desktopPageId];

Map<String, Object> settingsSectionJson(SettingsSection section) => {
  'id': section.name,
  'label': section.label,
  'desktopOpen': {
    'pageId': section.desktopPageId,
    'argv': _openSectionArgv(section),
    'requiresRunningWindowsGui': true,
  },
  'entries': [
    for (final entry in _entries(section))
      {
        'kind': entry.kind,
        'usage': entry.usage,
        if (entry.requiresRunningWindowsGui) 'requiresRunningWindowsGui': true,
        if (entry.guide case final guide?) ...{
          'title': guide.title,
          'note': guide.note,
        },
        if (entry.choices case final choices?)
          'choices': [
            for (final choice in choices)
              {'value': choice.value, 'label': choice.label},
          ],
      },
  ],
  'notInCli': _notInCli(section),
  if (section == SettingsSection.chaoxingNotice) ...{
    'intervalPicker': const {
      'title': ChaoxingNoticePushGuide.intervalTitle,
      'note': ChaoxingNoticePushGuide.intervalNote,
    },
    'platformGuidance': {
      'common': ChaoxingNoticePushGuide.common,
      'android': ChaoxingNoticePushGuide.android,
      'desktop': ChaoxingNoticePushGuide.desktop,
    },
  },
  if (section == SettingsSection.alerts)
    'platformGuidance': {
      for (final runtime in AlertRuntimeGuide.values) runtime.name: runtime.guidance,
    },
};

String settingsSectionHuman(SettingsSection section) => [
  '${section.label}（${section.name}）',
  '  打开此节：sjxufe ${_openSectionArgv(section).join(' ')}（需运行中的 Windows 应用）',
  for (final entry in _entries(section)) ...[
    '  ${entry.usage}${entry.requiresRunningWindowsGui ? '（需运行中的 Windows 应用）' : ''}',
    if (entry.guide case final guide?)
      '    ${guide.title}：${guide.note}',
    for (final choice in entry.choices ?? const <_Choice>[])
      '    ${choice.value}：${choice.label}',
  ],
  for (final operation in _notInCli(section)) '  CLI 不提供：$operation',
  if (section == SettingsSection.chaoxingNotice) ...[
    '  ${ChaoxingNoticePushGuide.intervalTitle}：${ChaoxingNoticePushGuide.intervalNote}',
    '  平台说明（不读取设备状态）：',
    for (final line in ChaoxingNoticePushGuide.common) '    $line',
    for (final line in ChaoxingNoticePushGuide.android) '    Android：$line',
    for (final line in ChaoxingNoticePushGuide.desktop) '    桌面：$line',
  ],
  if (section == SettingsSection.alerts) ...[
    '  平台说明（不读取设备状态）：',
    for (final runtime in AlertRuntimeGuide.values) ...[
      '    ${runtime.label}：',
      for (final line in runtime.guidance) '      $line',
    ],
  ],
].join('\n');
