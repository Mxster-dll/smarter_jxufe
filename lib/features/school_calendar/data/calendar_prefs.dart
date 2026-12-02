/// 校历页「显示设置」的持久化（Hive `schoolCalendarPrefs` 单 key JSON）。
///
/// 三项均为用户可选（2026-09-11 需求）：角标风格、非新生是否显示军训、是否按
/// 培养层次过滤官方事件。用 [ChangeNotifier] 而非 AsyncNotifier：设置面板改动
/// 要立刻反映到当前页面的月历上（无需重新拉数据）。
library;

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';

import 'calendar_prefs_storage.dart';

export 'calendar_prefs_storage.dart';

/// 校历显示偏好存储（内存缓存 + Hive 落盘）。
///
/// 由 `calendarPrefsStoreProvider` 持有与释放（**不是全局单例**：
/// `ChangeNotifierProvider` 会在容器释放时 dispose 掉实例，单例会被误伤）。
/// 落盘是「尽力而为」：Hive 打开失败时仅内存生效，不抛异常、不影响界面。
/// [HiveJsonPrefsStore] 会在外部写入（云同步「从云端恢复」）时重读。
class CalendarPrefsStore extends HiveJsonPrefsStore<CalendarDisplayPrefs> {
  /// [initial] 用于测试或预览；给定时不读 Hive，也不落盘。
  CalendarPrefsStore({
    CalendarDisplayPrefs? initial,
    Future<Box<String>> Function()? openBox,
  })
    : super(
        calendarPrefsBoxName,
        calendarDisplayPrefsKey,
        defaults: const CalendarDisplayPrefs(),
        decode: CalendarDisplayPrefs.fromJson,
        encode: (value) => value.toJson(),
        openBox: openBox,
        initial: initial,
      );

  CalendarDisplayPrefs get prefs => value;
}
