/// 「通知与预警」偏好的持久化（Hive `alertsPrefs` box 单 key `alerts`）。
///
/// 口径与 §35 的课前提醒 / §46 的学习通推送逐条一致（`my_campus_prefs.dart` 是同族模板）：
/// - **唯一写入点 = 设置页「通知与预警」节**（§3：新增偏好一律收拢到设置页）；
/// - `ChangeNotifier` + 内存缓存 + Hive 落盘，`save()` 绝不抛异常；
/// - 存档坏了回落默认值（三个开关**默认全关**：预警要用户明确点头）。
///
/// ⚠ 这份是**用户偏好**；原生 SharedPreferences 里那份（`smarter_home_widget` 的
/// `alert_prefs`）是它的**运行期镜像**，由 `AlertsSync` 写过去 —— Android 后台那趟
/// 跑在另一个 isolate 里，不能碰 Hive（两个 isolate 争同一个 box 会写冲突，§10.2）。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';

/// 预警偏好的 box 名（与 `myCampusPrefs` / `chaoxingPrefs` 分开）。
const String alertsPrefsBoxName = 'alertsPrefs';

/// 偏好键。
const String alertsPrefsKey = 'alerts';

/// 桌面端账本键（Android 那份账本在原生 SharedPreferences，见 `alert_state_store.dart`）。
const String alertsStateKey = 'alertsState';

/// 「通知与预警」偏好存储。
class AlertPrefsStore extends ChangeNotifier {
  /// [initial] 用于测试或预览直接给定偏好（此时不再读 Hive，也不落盘）。
  AlertPrefsStore({AlertPrefs? initial})
    : _prefs = initial ?? const AlertPrefs(),
      _loaded = initial != null;

  AlertPrefs _prefs;
  bool _loaded;
  Box<String>? _box;

  AlertPrefs get prefs => _prefs;

  bool get isLoaded => _loaded;

  /// 首次读取落盘值（幂等；失败保持默认值）。
  ///
  /// ⚠ 必须把 `Hive.openBox` 包在 try/catch 里：设置页的整页渲染型测试只初始化
  /// 少数几个 box，未初始化时 `openBox` 会抛 `HiveError`，而那个异常会顺着
  /// widget 的 build 冒成「zone 级未处理异步异常」把**别人的**用例打红。
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final box = await Hive.openBox<String>(alertsPrefsBoxName);
      _box = box;
      final raw = box.get(alertsPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _prefs = AlertPrefs.fromJson(
          decoded.map((k, v) => MapEntry('$k', v)),
        );
        notifyListeners();
      }
    } catch (_) {
      // 存档不可用 / 损坏：保留默认值（三个开关全关）。
    }
  }

  /// 写入新偏好（设置页每次改动调用）。绝不抛异常。
  Future<void> save(AlertPrefs next) async {
    if (next == _prefs) return;
    _prefs = next;
    notifyListeners();
    final box = _box;
    if (box == null) return; // 存储不可用 → 仅本次会话生效
    try {
      await box.put(alertsPrefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // 落盘失败不影响本次会话内的开关状态。
    }
  }
}
