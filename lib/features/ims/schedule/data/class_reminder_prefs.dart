/// Flutter notifier for the shared class reminder preference.
library;

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs_storage.dart';

export 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_prefs_storage.dart';

/// 课前提醒偏好存储（内存缓存 + Hive 落盘）。
///
/// 由 `classReminderPrefsStoreProvider` 持有与释放（**不是全局单例**：
/// `ChangeNotifierProvider` 会在容器释放时 dispose 掉实例）。
class ClassReminderPrefsStore extends HiveJsonPrefsStore<ClassReminderPrefs> {
  /// [initial] 用于测试或预览；给定时不读 Hive，也不落盘。
  ClassReminderPrefsStore({ClassReminderPrefs? initial, super.openBox})
    : super(
        schedulePrefsBoxName,
        classReminderPrefsKey,
        defaults: const ClassReminderPrefs(),
        decode: ClassReminderPrefs.fromJson,
        encode: (value) => value.toJson(),
        initial: initial,
      );

  ClassReminderPrefs get prefs => value;
}
