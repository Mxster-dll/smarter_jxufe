/// 「通知与预警」的 JSON 编解码（偏好镜像 + 账本）。
///
/// ⚠ 单独成文件、**只依赖 `dart:convert` 与领域模型**：Android 的后台那趟
/// （`home_widget_background.dart`）也要编解码，而它**绝不能碰 Hive**
/// （另一个 isolate 打开同一个 box 会写冲突，§10.2）—— 若把这两个函数留在
/// `alerts_runtime.dart` / `alert_state_store.dart` 里，后台那条链路就会被
/// 动 import 进 Hive（行为上没事，但下一次读代码的人会以为这里是安全的）。
library;

import 'dart:convert';

import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';

/// 偏好 → JSON（给原生 SharedPreferences 的镜像）。
String encodeAlertPrefs(AlertPrefs prefs) => jsonEncode(prefs.toJson());

/// 账本 → JSON。
String encodeAlertState(AlertState state) => jsonEncode(state.toJson());

/// JSON → 偏好（空串 / 坏串 / 非对象一律回落**默认值 = 七类开关全关**）。
AlertPrefs decodeAlertPrefs(String raw) {
  final map = _decodeMap(raw, '偏好镜像');
  return map == null ? const AlertPrefs() : AlertPrefs.fromJson(map);
}

/// JSON → 账本（空串 / 坏串一律回落空账本，绝不抛）。
AlertState decodeAlertState(String raw) {
  final map = _decodeMap(raw, '账本');
  return map == null ? const AlertState() : AlertState.fromJson(map);
}

Map<String, dynamic>? _decodeMap(String raw, String what) {
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry('$k', v));
    }
  } catch (e) {
    appLog('[alerts] $what 解析失败（${e.runtimeType}）');
  }
  return null;
}
