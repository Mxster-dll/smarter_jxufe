/// 「通知与预警」偏好的持久化（Hive `alertsPrefs` box 单 key `alerts`）。
///
/// 口径与 §35 的课前提醒 / §46 的学习通推送逐条一致（`my_campus_prefs.dart` 是同族模板）：
/// - **唯一写入点 = 设置页「通知与预警」节**（§3：新增偏好一律收拢到设置页）；
/// - `ChangeNotifier` + 内存缓存 + Hive 落盘，`save()` 绝不抛异常；
/// - 存档坏了回落默认值（七类开关**默认全关**：预警要用户明确点头）。
///
/// ⚠ 这份是**用户偏好**；原生 SharedPreferences 里那份（`smarter_home_widget` 的
/// `alert_prefs`）是它的**运行期镜像**，由 `AlertsSync` 写过去 —— Android 后台那趟
/// 跑在另一个 isolate 里，不能碰 Hive（两个 isolate 争同一个 box 会写冲突，§10.2）。
library;

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_storage_keys.dart';
export 'package:smarter_jxufe/features/alerts/data/alert_prefs_storage_keys.dart';

/// 预警偏好的 box 名（与 `myCampusPrefs` / `chaoxingPrefs` 分开）。
/// 「通知与预警」偏好存储。
class AlertPrefsStore extends HiveJsonPrefsStore<AlertPrefs> {
  /// [initial] 用于测试或预览；给定时不读 Hive，也不落盘。
  AlertPrefsStore({AlertPrefs? initial})
    : super(
        alertsPrefsBoxName,
        alertsPrefsKey,
        defaults: const AlertPrefs(),
        decode: AlertPrefs.fromJson,
        encode: (value) => value.toJson(),
        initial: initial,
      );

  AlertPrefs get prefs => value;
}
