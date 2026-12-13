import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// Use a built CLI for this matrix: every write and read is a new process.
void main() {
  final executable = Platform.environment['SJXUFE_TEST_EXE']?.trim() ?? '';
  test('every advertised settings write survives restart without changing its peers', () async {
    final dir = await Directory('.dart_tool').createTemp('sjxufe-roundtrip-');
    addTearDown(() => dir.delete(recursive: true));
    Future<Map> settings(List<String> args) async {
      final result = await Process.run(executable, [
        'settings', ...args, '--data-dir', dir.absolute.path, '--json',
      ], stdoutEncoding: utf8, stderrEncoding: utf8);
      expect(result.exitCode, 0, reason: '${args.take(2)}: ${result.stderr}');
      final envelope = jsonDecode(result.stdout as String) as Map;
      expect(envelope['ok'], isTrue);
      return envelope['data'] as Map;
    }

    final sections = (await settings(['sections', '--cached']))['sections'] as List;
    Set<String> keys(String verb) => {
      for (final section in sections)
        for (final entry in section['entries'] as List)
          if ((entry['usage'] as String).startsWith('sjxufe settings $verb '))
            (entry['usage'] as String).split(' ')[3],
    };
    const building = {
      'campusCode': '3', 'campusName': '示例校区',
      'buildingCode': '35', 'buildingName': '示例教学楼',
    };
    // Key -> path in settings show and expected stored value (not the CLI echo).
    const cases = <String, (String, Object)>{
      'theme_mode': ('themeMode', 'dark'),
      'theme_accent': ('themeAccent', 'blue'),
      'background_app_image': ('background.hasAppImage', true),
      'background_splash_image': ('background.hasSplashImage', true),
      'background_overlay_alpha': ('background.overlayAlpha', 0.72),
      'background_blur': ('background.blur', 12),
      'window_buttons_style': ('windowBar.buttonsStyle', 'mac'),
      'window_swap_sides': ('windowBar.swapSides', true),
      'window_close_to_tray': ('windowBar.closeToTray', false),
      'ai_floating_ball': ('ai.floatingBall', false),
      'ai_max_tool_rounds': ('ai.maxToolRounds', 4),
      'my_campus': ('myCampus', 'mailu'),
      'campus_map_style': ('campusMapStyle', 'light'),
      'home_layout': ('homeLayout', 'sidebar'),
      'home_sidebar_side': ('homeAppearance.sidebarSide', 'right'),
      'home_auto_collapse_sidebar': ('homeAppearance.autoCollapseSidebar', false),
      'home_card_style': ('homeAppearance.cardStyle', 'both'),
      'home_card_gap': ('homeAppearance.cardGap', 16),
      'home_card_radius': ('homeAppearance.cardRadius', 24),
      'home_sidebar_card_shadow': ('homeAppearance.sidebarCardShadow', true),
      'home_content_card_shadow': ('homeAppearance.contentCardShadow', true),
      'home_sidebar_card_glass': ('homeAppearance.sidebarCardGlass', true),
      'home_content_card_glass': ('homeAppearance.contentCardGlass', true),
      'home_card_glass_blur': ('homeAppearance.cardGlassBlur', 20),
      'bottom_nav_items': ('bottomNav.items', ['schedule', 'home']),
      'bottom_nav_left': ('bottomNav.sides.left', 'grades'),
      'bottom_nav_right': ('bottomNav.sides.right', 'ai'),
      'calendar_badge_style': ('calendarDisplay.badgeStyle', 'cornerTag'),
      'calendar_always_show_military': ('calendarDisplay.alwaysShowMilitary', true),
      'calendar_filter_by_category': ('calendarDisplay.filterByCategory', false),
      'schedule_show_saturday': ('scheduleDisplay.showSaturday', false),
      'schedule_show_sunday': ('scheduleDisplay.showSunday', false),
      'schedule_show_grid_lines': ('scheduleDisplay.showGridLines', false),
      'class_reminder_enabled': ('classReminder.enabled', false),
      'class_reminder_lead_minutes': ('classReminder.leadMinutes', 15),
      'library_edu_answer_mode': ('libraryEducationAnswerMode', 'backdoor'),
      'public_query_default_building': ('publicQueryDefaultBuilding', building),
      'chaoxing_notice_push_enabled': ('chaoxingNoticePush.enabled', true),
      'chaoxing_notice_push_interval_minutes': ('chaoxingNoticePush.intervalMinutes', 60),
      'alerts_electricity_enabled': ('alerts.electricityEnabled', true),
      'alerts_electricity_mode': ('alerts.electricityMode', 'c'),
      'alerts_electricity_threshold': ('alerts.electricityThreshold', 30),
      'alerts_electricity_days_threshold': ('alerts.electricityDaysThreshold', 5),
      'alerts_net_fee_enabled': ('alerts.netFeeEnabled', true),
      'alerts_net_fee_days': ('alerts.netFeeDays', 14),
      'alerts_net_fee_manual_expire_on': ('alerts.netFeeManualExpireOn', '2028-02-29'),
      'alerts_grade_enabled': ('alerts.gradeEnabled', true),
      'alerts_grade_score_enabled': ('alerts.gradeScoreEnabled', true),
      'alerts_rank_enabled': ('alerts.rankEnabled', true),
      'alerts_tice_enabled': ('alerts.ticeEnabled', true),
      'alerts_volunteer_enabled': ('alerts.volunteerEnabled', true),
      'homework_deadline_threshold_days': ('homeworkDeadline.thresholdDays', 7),
      'homework_deadline_before_threshold': ('homeworkDeadline.beforeThreshold', 'hours'),
      'homework_deadline_after_threshold': ('homeworkDeadline.afterThreshold', 'daysAndHours'),
    };
    expect(keys('set'), unorderedEquals(cases.keys));

    Future<Map<String, Object?>> read() async {
      final snapshot = await settings(['show', '--cached']);
      Object? value(String path) {
        dynamic node = snapshot;
        for (final part in path.split('.')) {
          expect((node as Map).containsKey(part), isTrue, reason: path);
          node = node[part];
        }
        return node;
      }
      return cases.map((key, spec) => MapEntry(key, value(spec.$1)));
    }

    final defaults = await read();
    final expected = {...defaults};
    for (final entry in cases.entries) {
      final key = entry.key;
      final target = entry.value.$2;
      expect(defaults[key], isNot(equals(target)), reason: '$key must change');
      final String argument;
      if (key == 'background_app_image' || key == 'background_splash_image') {
        final image = File(p.join(dir.absolute.path, '$key.png'));
        await image.writeAsBytes([0, 1, 2, 3]);
        argument = image.path;
      } else if (target is List) {
        argument = target.join(',');
      } else {
        argument = target is Map ? jsonEncode(target) : target.toString();
      }
      await settings(['set', key, argument]);
      expected[key] = target;
      expect(await read(), expected, reason: 'after writing $key');
    }
    // Older section catalogs omit reset even when the command supports it.
    final resetKeys = {
      'background_overlay_alpha', 'background_blur', 'home_card_gap',
      'home_card_radius', 'home_card_glass_blur', ...keys('reset'),
    };
    for (final key in resetKeys) {
      expect(defaults.containsKey(key), isTrue, reason: key);
      await settings(['reset', key]);
      expected[key] = defaults[key];
      expect(await read(), expected, reason: 'after resetting $key');
    }
  }, skip: executable.isEmpty ? 'Set SJXUFE_TEST_EXE to the built CLI.' : false,
      timeout: const Timeout(Duration(minutes: 5)));
}
