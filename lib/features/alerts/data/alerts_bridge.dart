/// Flutter ↔ 原生的**通知与预警**数据桥（自研，零第三方依赖）。
///
/// 通道 `smarter_jxufe/alerts`，原生实现 = `android/.../alerts/AlertsBridge.kt`。
///
/// ⚠ **为什么另起一条通道**（而不是搭 `smarter_jxufe/home_widget` 那条）：
/// 预警的偏好镜像与账本要同时被三方读写 ——
/// ① 后台那趟（跑在小组件 job 的 headless 引擎里）；
/// ② 设置页（主引擎）；
/// ③ 桌面端的定时器（不用通道）。
/// 若挂在 home_widget 的桥上，`alerts` 就得 import `home_widget`，而 `home_widget`
/// 的后台入口又要 import `alerts` 来做预警判定 —— 一条 feature 双向依赖环
/// （`test/core_conventions_test.dart` 的棘轮钉着）。自己的通道让依赖只剩单向：
/// `home_widget → alerts`（后台那趟调预警判定）。
///
/// **存储仍是同一份**（`smarter_home_widget` 的 `alert_prefs` / `alert_state`）：
/// 两个桥读写的键完全一样，所以谁写谁读都看得见。
///
/// 非 Android（Windows 桌面调试）一律静默降级成空值 —— 与 `HomeWidgetBridge`
/// 同口径：桌面没有这套后台能力，但也不该让任何页面报错。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AlertsBridge {
  AlertsBridge._();

  /// 与原生 `AlertsBridge.CHANNEL` 必须逐字一致（守卫测试钉着）。
  static const MethodChannel channel = MethodChannel('smarter_jxufe/alerts');

  static const Duration _timeout = Duration(seconds: 5);

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// 读预警偏好镜像（JSON 串；没写过返回空串）。
  static Future<String> readPrefs() async {
    if (!isSupported) return '';
    try {
      final raw = await channel.invokeMethod<String>('readPrefs').timeout(_timeout);
      return raw ?? '';
    } catch (e) {
      debugPrint('[alerts] readPrefs 失败: $e');
      return '';
    }
  }

  /// 写预警偏好镜像（JSON 串）。
  static Future<void> writePrefs(String json) async {
    if (!isSupported) return;
    try {
      await channel.invokeMethod<void>('writePrefs', json).timeout(_timeout);
    } catch (e) {
      debugPrint('[alerts] writePrefs 失败: $e');
    }
  }

  /// 读预警账本（JSON 串；没写过返回空串）。
  static Future<String> readState() async {
    if (!isSupported) return '';
    try {
      final raw = await channel
          .invokeMethod<String>('readState')
          .timeout(_timeout);
      return raw ?? '';
    } catch (e) {
      debugPrint('[alerts] readState 失败: $e');
      return '';
    }
  }

  /// 写预警账本（JSON 串）。
  static Future<void> writeState(String json) async {
    if (!isSupported) return;
    try {
      await channel.invokeMethod<void>('writeState', json).timeout(_timeout);
    } catch (e) {
      debugPrint('[alerts] writeState 失败: $e');
    }
  }

  /// 原生发一条预警通知（**同 id 原地更新**）。[route] = 点通知跳到哪一页
  /// （取值与 `HomeWidgetLauncher.openRoute` 的 switch 一致）。
  static Future<bool> postNotice({
    required int id,
    required String title,
    required String body,
    String route = 'dashboard',
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('postNotice', {
            'id': id,
            'title': title,
            'body': body,
            'route': route,
          })
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[alerts] postNotice 失败: $e');
      return false;
    }
  }

  /// 让系统**立刻**跑一趟后台检查（搭的是小组件那个 8802 任务）。
  ///
  /// 返回是否已把一次性任务排给系统 —— **排上≠跑完**（取数在另一个 isolate 里）。
  static Future<bool> requestCheckNow() async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('requestCheckNow')
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[alerts] requestCheckNow 失败: $e');
      return false;
    }
  }
}
