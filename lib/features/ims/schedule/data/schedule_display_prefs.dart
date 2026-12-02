/// 课表显示偏好（是否显示周六 / 周日、是否显示表格线）的持久化。
///
/// Hive `schedulePrefs` 单 key JSON，口径与 `school_calendar/data/calendar_prefs.dart`
/// 一致：`ChangeNotifier` + 「尽力而为」落盘（Hive 打不开时仅本次会话生效）。
/// 用户 2026-09-17 需求：「课表加两个设置，是否显示周六、是否显示周日」+
/// 「我希望课表可以设置是否显示表格线」—— 按 §3 的偏好口径，**开关只在设置页**
/// （课表页的齿轮进设置页「课表」节），显示偏好共用这一个 box / key。
library;

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';

import 'schedule_display_prefs_storage.dart';

export 'schedule_display_prefs_storage.dart';

/// 课表显示偏好存储（内存缓存 + Hive 落盘）。
///
/// 由 `scheduleDisplayPrefsStoreProvider` 持有与释放（**不是全局单例**：
/// `ChangeNotifierProvider` 会在容器释放时 dispose 掉实例）。
class ScheduleDisplayPrefsStore extends HiveJsonPrefsStore<ScheduleDisplayPrefs> {
  /// [initial] 用于测试或预览；给定时不读 Hive，也不落盘。
  ScheduleDisplayPrefsStore({ScheduleDisplayPrefs? initial})
    : super(
        schedulePrefsBoxName,
        scheduleDisplayPrefsKey,
        defaults: const ScheduleDisplayPrefs(),
        decode: ScheduleDisplayPrefs.fromJson,
        encode: (value) => value.toJson(),
        initial: initial,
      );

  ScheduleDisplayPrefs get prefs => value;
}
