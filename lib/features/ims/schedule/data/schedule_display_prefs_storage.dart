import 'dart:convert';

import 'package:meta/meta.dart';

/// 存储 box 名（与 `schoolCalendarPrefs`、`scheduleCache` 等分开）。
const schedulePrefsBoxName = 'schedulePrefs';

/// 单 key（整表 JSON 存取，容错优先）。
const scheduleDisplayPrefsKey = 'display';

/// 课表显示偏好。
@immutable
class ScheduleDisplayPrefs {
  /// 显示周六（默认开）。
  final bool showSaturday;

  /// 显示周日（默认开）。
  final bool showSunday;

  /// 显示表格线（默认开 = 改动前的观感）。
  ///
  /// 用户 2026-09-17：「我希望课表可以设置是否显示表格线」。关掉后竖版 / 横版的
  /// **所有**表格分隔线都不画（含表头里的白线），课格靠自身底色区分；
  /// **语义标记线**（调课格的橙色上边、`补/调/停` 角标）不属于表格线，照旧。
  final bool showGridLines;

  const ScheduleDisplayPrefs({
    this.showSaturday = true,
    this.showSunday = true,
    this.showGridLines = true,
  });

  ScheduleDisplayPrefs copyWith({
    bool? showSaturday,
    bool? showSunday,
    bool? showGridLines,
  }) => ScheduleDisplayPrefs(
    showSaturday: showSaturday ?? this.showSaturday,
    showSunday: showSunday ?? this.showSunday,
    showGridLines: showGridLines ?? this.showGridLines,
  );

  Map<String, dynamic> toJson() => {
    'showSaturday': showSaturday,
    'showSunday': showSunday,
    'showGridLines': showGridLines,
  };

  /// 容错解析：字段缺失 / 类型异常一律回落默认值（默认 = 都显示 / 显示表格线）。
  ///
  /// ⚠ 不能用 `json['x'] as bool?`：脏数据（如 `'no'`）会抛
  /// `type 'String' is not a subtype of type 'bool?'`（守卫测试实测抓到）。
  /// 旧存档没有 `showGridLines` 键 → [_boolOf] 给 true（= 历史观感，不改变老用户）。
  factory ScheduleDisplayPrefs.fromJson(Map<String, dynamic> json) =>
      ScheduleDisplayPrefs(
        showSaturday: _boolOf(json['showSaturday']),
        showSunday: _boolOf(json['showSunday']),
        showGridLines: _boolOf(json['showGridLines']),
      );

  factory ScheduleDisplayPrefs.decode(String? raw) {
    if (raw == null || raw.isEmpty) return const ScheduleDisplayPrefs();
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) {
        return ScheduleDisplayPrefs.fromJson(json);
      }
    } on FormatException {
      return const ScheduleDisplayPrefs();
    }
    return const ScheduleDisplayPrefs();
  }

  String encode() => jsonEncode(toJson());

  /// 只认真正的 bool，其余（null / 字符串 / 数字）一律当作默认 true。
  static bool _boolOf(Object? raw) => raw is bool ? raw : true;

  @override
  bool operator ==(Object other) =>
      other is ScheduleDisplayPrefs &&
      other.showSaturday == showSaturday &&
      other.showSunday == showSunday &&
      other.showGridLines == showGridLines;

  @override
  int get hashCode => Object.hash(showSaturday, showSunday, showGridLines);
}
