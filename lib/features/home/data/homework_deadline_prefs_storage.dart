/// 首页作业卡「距截止时间」显示偏好。
library;

import 'dart:convert';

import 'package:meta/meta.dart';

const homeworkDeadlinePrefsBoxName = 'homeworkDeadlinePrefs';
const homeworkDeadlinePrefsKey = 'display';
const kHomeworkDeadlineMinDays = 1;
const kHomeworkDeadlineMaxDays = 30;

String homeworkDeadlineDaysLabel(int days) => '$days 天';

enum HomeworkDeadlineFormat {
  days('天'),
  hours('小时'),
  daysAndHours('天 + 小时');

  const HomeworkDeadlineFormat(this.label);
  final String label;

  static HomeworkDeadlineFormat? tryParse(Object? value) {
    for (final format in values) {
      if (format.name == value) return format;
    }
    return null;
  }

  static HomeworkDeadlineFormat fromName(Object? value) =>
      tryParse(value) ?? HomeworkDeadlineFormat.daysAndHours;
}

@immutable
class HomeworkDeadlinePrefs {
  final int thresholdDays;
  final HomeworkDeadlineFormat beforeThreshold;
  final HomeworkDeadlineFormat afterThreshold;

  const HomeworkDeadlinePrefs({
    this.thresholdDays = 3,
    this.beforeThreshold = HomeworkDeadlineFormat.daysAndHours,
    this.afterThreshold = HomeworkDeadlineFormat.days,
  });

  factory HomeworkDeadlinePrefs.fromJson(Object? raw) {
    if (raw is! Map) return const HomeworkDeadlinePrefs();
    final value = raw['thresholdDays'];
    final threshold = value is num
        ? value.toInt().clamp(kHomeworkDeadlineMinDays, kHomeworkDeadlineMaxDays)
        : 3;
    return HomeworkDeadlinePrefs(
      thresholdDays: threshold,
      beforeThreshold: HomeworkDeadlineFormat.fromName(raw['beforeThreshold']),
      afterThreshold: HomeworkDeadlineFormat.fromName(raw['afterThreshold']),
    );
  }

  factory HomeworkDeadlinePrefs.decode(String? raw) {
    if (raw == null || raw.isEmpty) return const HomeworkDeadlinePrefs();
    try {
      return HomeworkDeadlinePrefs.fromJson(jsonDecode(raw));
    } catch (_) {
      return const HomeworkDeadlinePrefs();
    }
  }

  Map<String, Object> toJson() => {
    'thresholdDays': thresholdDays,
    'beforeThreshold': beforeThreshold.name,
    'afterThreshold': afterThreshold.name,
  };

  String encode() => jsonEncode(toJson());

  HomeworkDeadlinePrefs copyWith({
    int? thresholdDays,
    HomeworkDeadlineFormat? beforeThreshold,
    HomeworkDeadlineFormat? afterThreshold,
  }) => HomeworkDeadlinePrefs(
    thresholdDays: (thresholdDays ?? this.thresholdDays).clamp(
      kHomeworkDeadlineMinDays,
      kHomeworkDeadlineMaxDays,
    ),
    beforeThreshold: beforeThreshold ?? this.beforeThreshold,
    afterThreshold: afterThreshold ?? this.afterThreshold,
  );

  /// 依据阈值选择格式；超过阈值后默认只显示完整天数。
  String remainingText(DateTime? dueAt, DateTime now) {
    if (dueAt == null) return '截止时间未知';
    final remaining = dueAt.difference(now);
    if (remaining.isNegative) return '已截止';
    final format = remaining.inDays > thresholdDays
        ? afterThreshold
        : beforeThreshold;
    final roundedHours =
        (remaining.inMicroseconds + Duration.microsecondsPerHour - 1) ~/
        Duration.microsecondsPerHour;
    final days = roundedHours ~/ 24;
    final hours = roundedHours % 24;
    final wholeDays = remaining.inDays;
    return switch (format) {
      HomeworkDeadlineFormat.days => '还剩 $wholeDays 天',
      HomeworkDeadlineFormat.hours => '还剩 $roundedHours 小时',
      HomeworkDeadlineFormat.daysAndHours => '还剩 $days 天 $hours 小时',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is HomeworkDeadlinePrefs &&
      other.thresholdDays == thresholdDays &&
      other.beforeThreshold == beforeThreshold &&
      other.afterThreshold == afterThreshold;

  @override
  int get hashCode => Object.hash(thresholdDays, beforeThreshold, afterThreshold);
}
