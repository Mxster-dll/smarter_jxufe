/// 课前提醒的 provider（偏好 store）。
///
/// `classReminderSyncProvider`（排期驱动）在 `data/class_reminder_sync.dart`：
/// 它反过来 import 本文件，故两者**只能单向依赖**，本文件不 import 它。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 课前提醒偏好（Hive `schedulePrefs` / key `classReminder`）。
///
/// GUI 的写入入口为设置页「上课提醒」；CLI 通过内核读写同一个键。
final classReminderPrefsStoreProvider =
    ChangeNotifierProvider<ClassReminderPrefsStore>((ref) {
      final store = ClassReminderPrefsStore(
        openBox: AppKernel.instance.openSchedulePrefsBox,
      );
      unawaited(store.ensureLoaded());
      return store;
    });
