/// 「通知与预警」账本的**桌面端**持久化（Hive `alertsPrefs` box 单 key `alertsState`）。
///
/// ⚠ 与 Android 是**结构性差别，不是重复实现**（照 §46 的账本口径）：
/// - Android：账本在原生 SharedPreferences（`HomeWidgetStore` 的 `alert_state`），
///   因为后台那趟跑在另一个 isolate 里、不能碰 Hive；
/// - 桌面：定时器在主 isolate 里，直接用 Hive。
/// **领域口径（挑选 / 去重 / 文案 / 通知 id）完全共用** `domain/alert_*.dart`。
library;

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_codec.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_storage_keys.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';

/// 读 / 写桌面端的预警账本（任何失败都吞掉：账本坏了不该影响 App 其它功能）。
class AlertStateStore {
  const AlertStateStore({this.openBox});

  final Future<Box<String>> Function()? openBox;

  Future<Box<String>> _box() =>
      openBox?.call() ?? Hive.openBox<String>(alertsPrefsBoxName);

  Future<AlertState> read() async {
    try {
      final box = await _box();
      final raw = box.get(alertsStateKey);
      if (raw == null || raw.isEmpty) return const AlertState();
      return decodeAlertState(raw);
    } catch (e) {
      appLog('[alerts] 账本读取失败（${e.runtimeType}）');
    }
    return const AlertState();
  }

  Future<void> write(AlertState state) async {
    try {
      final box = await _box();
      await box.put(alertsStateKey, encodeAlertState(state));
    } catch (e) {
      appLog('[alerts] 账本写入失败（${e.runtimeType}）');
    }
  }
}
