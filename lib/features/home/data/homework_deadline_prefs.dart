/// 首页作业卡「距截止时间」显示偏好。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

const homeworkDeadlinePrefsBoxName = 'homeworkDeadlinePrefs';
const homeworkDeadlinePrefsKey = 'display';

enum HomeworkDeadlineFormat {
  days('天'),
  hours('小时'),
  daysAndHours('天 + 小时');

  const HomeworkDeadlineFormat(this.label);
  final String label;

  static HomeworkDeadlineFormat fromName(Object? value) =>
      HomeworkDeadlineFormat.values.firstWhere(
        (format) => format.name == value,
        orElse: () => HomeworkDeadlineFormat.daysAndHours,
      );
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
    final threshold = value is num ? value.toInt().clamp(1, 30) : 3;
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
    thresholdDays: (thresholdDays ?? this.thresholdDays).clamp(1, 30),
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
}

class HomeworkDeadlinePrefsStore extends ChangeNotifier {
  HomeworkDeadlinePrefsStore({this.skipPersistence = false});

  /// 测试可只验证内存偏好交互，不依赖全局 Hive 初始化。
  final bool skipPersistence;
  HomeworkDeadlinePrefs _value = const HomeworkDeadlinePrefs();
  Box<String>? _box;
  Future<void>? _loading;

  HomeworkDeadlinePrefs get value => _value;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    if (skipPersistence) {
      return;
    }
    try {
      final box = await Hive.openBox<String>(homeworkDeadlinePrefsBoxName);
      _box = box;
      _value = HomeworkDeadlinePrefs.decode(box.get(homeworkDeadlinePrefsKey));
      notifyListeners();
    } catch (_) {
      // Hive 不可用时使用内存默认值，不阻断首页或设置页。
    }
  }

  Future<void> save(HomeworkDeadlinePrefs next) async {
    await ensureLoaded();
    if (next.thresholdDays == _value.thresholdDays &&
        next.beforeThreshold == _value.beforeThreshold &&
        next.afterThreshold == _value.afterThreshold) {
      return;
    }
    _value = next;
    notifyListeners();
    if (skipPersistence) {
      return;
    }
    try {
      await _box?.put(homeworkDeadlinePrefsKey, next.encode());
    } catch (_) {
      // 本次会话内仍应用新值。
    }
  }
}

final homeworkDeadlinePrefsProvider =
    ChangeNotifierProvider<HomeworkDeadlinePrefsStore>((ref) {
  final store = HomeworkDeadlinePrefsStore();
  store.ensureLoaded();
  return store;
});
