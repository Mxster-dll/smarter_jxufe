import 'dart:convert';

import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';

/// 存储 box 名（与 `wxPlatform`、`scheduleReschedules` 等分开）。
const calendarPrefsBoxName = 'schoolCalendarPrefs';

/// 单 key（整表 JSON 存取，容错优先）。
const calendarDisplayPrefsKey = 'display';

/// 校历显示偏好。
class CalendarDisplayPrefs {
  /// 角标风格。
  final CalendarBadgeStyle badgeStyle;

  /// 非新生也显示军训角标（默认关：军训只在本人入学年显示）。
  final bool alwaysShowMilitary;

  /// 按本人培养层次过滤官方事件（默认开）。
  final bool filterByCategory;

  const CalendarDisplayPrefs({
    this.badgeStyle = CalendarBadgeStyle.underNumber,
    this.alwaysShowMilitary = false,
    this.filterByCategory = true,
  });

  CalendarMarkOptions markOptions(CalendarViewer viewer) => CalendarMarkOptions(
    enrollYear: viewer.enrollYear,
    trainLevel: viewer.trainLevel,
    alwaysShowMilitary: alwaysShowMilitary,
    filterByCategory: filterByCategory,
  );

  CalendarDisplayPrefs copyWith({
    CalendarBadgeStyle? badgeStyle,
    bool? alwaysShowMilitary,
    bool? filterByCategory,
  }) => CalendarDisplayPrefs(
    badgeStyle: badgeStyle ?? this.badgeStyle,
    alwaysShowMilitary: alwaysShowMilitary ?? this.alwaysShowMilitary,
    filterByCategory: filterByCategory ?? this.filterByCategory,
  );

  Map<String, dynamic> toJson() => {
    'badgeStyle': badgeStyle.name,
    'alwaysShowMilitary': alwaysShowMilitary,
    'filterByCategory': filterByCategory,
  };

  /// 缺字段或枚举名过期时回落默认值；类型异常由存储调用方处理。
  factory CalendarDisplayPrefs.fromJson(Map<String, dynamic> json) =>
      CalendarDisplayPrefs(
        badgeStyle: CalendarBadgeStyle.fromName(json['badgeStyle'] as String?),
        alwaysShowMilitary: json['alwaysShowMilitary'] as bool? ?? false,
        filterByCategory: json['filterByCategory'] as bool? ?? true,
      );

  @override
  bool operator ==(Object other) =>
      other is CalendarDisplayPrefs &&
      other.badgeStyle == badgeStyle &&
      other.alwaysShowMilitary == alwaysShowMilitary &&
      other.filterByCategory == filterByCategory;

  @override
  int get hashCode =>
      Object.hash(badgeStyle, alwaysShowMilitary, filterByCategory);
}

CalendarDisplayPrefs decodeCalendarDisplayPrefs(String? raw) {
  if (raw == null || raw.isEmpty) return const CalendarDisplayPrefs();
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return CalendarDisplayPrefs.fromJson(decoded);
    }
  } catch (_) {
    // Invalid local preferences must not prevent CLI startup.
  }
  return const CalendarDisplayPrefs();
}
