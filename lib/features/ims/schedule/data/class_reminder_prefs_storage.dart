import 'dart:convert';

import 'package:smarter_jxufe/features/ims/schedule/domain/class_reminder_lead.dart';

/// 单 key（与课表显示偏好的 `display` 分开，互不覆盖）。
const String classReminderPrefsKey = 'classReminder';

/// 课前提醒偏好。
class ClassReminderPrefs {
  /// 是否开启课前提醒（默认开 —— 用户 2026-09-22 立项即想要这个功能）。
  final bool enabled;

  /// 提前量（分钟），默认 30。
  final int leadMinutes;

  const ClassReminderPrefs({
    this.enabled = true,
    this.leadMinutes = classReminderDefaultLeadMinutes,
  });

  /// 提前量（[Duration] 形态，排期直接用）。
  Duration get lead => Duration(minutes: leadMinutes);

  ClassReminderPrefs copyWith({bool? enabled, int? leadMinutes}) =>
      ClassReminderPrefs(
        enabled: enabled ?? this.enabled,
        leadMinutes: leadMinutes ?? this.leadMinutes,
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'leadMinutes': leadMinutes,
  };

  /// CLI reads a persisted preference without depending on a GUI notifier.
  static ClassReminderPrefs decode(String? raw) {
    if (raw == null || raw.isEmpty) return const ClassReminderPrefs();
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) return ClassReminderPrefs.fromJson(json);
    } catch (_) {
      // Corrupt local data must not prevent reading settings.
    }
    return const ClassReminderPrefs();
  }

  /// 容错解析：字段缺失 / 类型异常一律回落默认值，并把提前量夹进合法区间。
  ///
  /// ⚠ 不能用 `json['x'] as bool?`：脏数据（如 `'no'`）会抛
  /// `type 'String' is not a subtype of type 'bool?'`（课表显示偏好实测抓到过）。
  factory ClassReminderPrefs.fromJson(Map<String, dynamic> json) {
    final rawLead = json['leadMinutes'];
    return ClassReminderPrefs(
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      leadMinutes: clampClassReminderLead(
        rawLead is num ? rawLead.toInt() : classReminderDefaultLeadMinutes,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClassReminderPrefs &&
      other.enabled == enabled &&
      other.leadMinutes == leadMinutes;

  @override
  int get hashCode => Object.hash(enabled, leadMinutes);
}
