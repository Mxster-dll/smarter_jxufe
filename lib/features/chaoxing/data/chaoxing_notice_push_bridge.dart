import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// Flutter ↔ 原生的**学习通通知轮询**数据桥（自研，零第三方依赖）。
///
/// 通道 `smarter_jxufe/notice_poll`。
///
/// 为什么要有这个桥：后台那趟取数跑在**另一个 isolate**（原生
/// `JobScheduler` → headless `FlutterEngine`），而两个 isolate 同时打开同一个
/// Hive box 会有写冲突（§10.2 的老坑）—— 所以后台所需的一切都走原生
/// SharedPreferences：偏好镜像、已推账本、认证快照（复用桌面小组件那份）。
///
/// Dart → 原生：
/// - `configure`：写偏好镜像并**排程/取消**周期任务（返回是否已排上）；
/// - `checkNow`：立刻排一次一次性任务（设置页「立即检查一次」）；
/// - `readConfig` / `readState` / `writeState`：后台 isolate 与设置页共用；
/// - `readAuth`：读桌面小组件那份认证快照里的 `username` / `tgc`（**凭据**，
///   只在后台 isolate 内存里过一手，绝不落日志）；
/// - `postNotice`：原生侧发一条系统通知（点击唤起 App）；
/// - `backgroundDone`：告诉 JobService「这趟跑完了，可以回收引擎」。
///
/// 非 Android（Windows 桌面调试）一律静默降级成空值 —— 与 `HomeWidgetBridge`
/// 同口径：桌面没有这套后台能力，但也不该让任何页面报错。
class ChaoxingNoticePushBridge {
  ChaoxingNoticePushBridge._();

  static const MethodChannel channel = MethodChannel(
    'smarter_jxufe/notice_poll',
  );

  static const Duration _timeout = Duration(seconds: 5);

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// 写偏好镜像 + 排程/取消周期任务。返回**是否已排上**周期任务。
  static Future<bool> configure(ChaoxingNoticePushConfig config) async {
    if (!isSupported) return false;
    try {
      final scheduled = await channel
          .invokeMethod<bool>('configure', config.toJson())
          .timeout(_timeout);
      return scheduled ?? false;
    } catch (e) {
      debugPrint('[chaoxing_push] configure 失败: $e');
      return false;
    }
  }

  /// 立刻检查一次（一次性任务；已在排队则原样返回 false）。
  static Future<bool> checkNow() async {
    if (!isSupported) return false;
    try {
      final scheduled = await channel
          .invokeMethod<bool>('checkNow')
          .timeout(_timeout);
      return scheduled ?? false;
    } catch (e) {
      debugPrint('[chaoxing_push] checkNow 失败: $e');
      return false;
    }
  }

  /// 读原生侧的偏好镜像（后台 isolate 用；设置页那份真身在 Hive）。
  static Future<ChaoxingNoticePushConfig> readConfig() async {
    if (!isSupported) return const ChaoxingNoticePushConfig();
    try {
      final raw = await channel
          .invokeMethod<Map<Object?, Object?>>('readConfig')
          .timeout(_timeout);
      if (raw == null) return const ChaoxingNoticePushConfig();
      return ChaoxingNoticePushConfig.fromJson(
        raw.map((k, v) => MapEntry(k.toString(), v)),
      );
    } catch (e) {
      debugPrint('[chaoxing_push] readConfig 失败: $e');
      return const ChaoxingNoticePushConfig();
    }
  }

  /// 读运行状态（已推账本 / 上次检查时刻 / 冷却）。
  static Future<ChaoxingNoticePushState> readState() async {
    if (!isSupported) return const ChaoxingNoticePushState();
    try {
      final raw = await channel
          .invokeMethod<String>('readState')
          .timeout(_timeout);
      return _decodeState(raw);
    } catch (e) {
      debugPrint('[chaoxing_push] readState 失败: $e');
      return const ChaoxingNoticePushState();
    }
  }

  /// 写回运行状态（后台 isolate 跑完一趟后调用）。
  static Future<void> writeState(ChaoxingNoticePushState state) async {
    if (!isSupported) return;
    try {
      await channel
          .invokeMethod<void>('writeState', jsonEncode(state.toJson()))
          .timeout(_timeout);
    } catch (e) {
      debugPrint('[chaoxing_push] writeState 失败: $e');
    }
  }

  /// 读认证快照里的 `username` / `tgc`（**凭据**：只许在内存里传给换证链）。
  ///
  /// 原生侧读的是桌面小组件那份 `smarter_home_widget` 的 `auth` 键 —— 同一份
  /// 数据、同一个「App 首帧 + 回前台」的写入时机（`HomeWidgetSync.pushAuthSnapshot`），
  /// 因此不必再存一份凭据。
  static Future<({String account, String tgc})> readAuth() async {
    if (!isSupported) return (account: '', tgc: '');
    try {
      final raw = await channel
          .invokeMethod<Map<Object?, Object?>>('readAuth')
          .timeout(_timeout);
      if (raw == null) return (account: '', tgc: '');
      return (
        account: (raw['username'] ?? '').toString().trim(),
        tgc: (raw['tgc'] ?? '').toString().trim(),
      );
    } catch (e) {
      debugPrint('[chaoxing_push] readAuth 失败: $e');
      return (account: '', tgc: '');
    }
  }

  /// 发一条系统通知（`id` 相同则原地更新，不叠加）。
  static Future<bool> postNotice({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('postNotice', {
            'id': id,
            'title': title,
            'body': body,
          })
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[chaoxing_push] postNotice 失败: $e');
      return false;
    }
  }

  /// 回报原生：本趟结束，可以回收引擎 / 结束 JobService。
  static Future<void> backgroundDone() async {
    if (!isSupported) return;
    try {
      await channel.invokeMethod<void>('backgroundDone').timeout(_timeout);
    } catch (e) {
      debugPrint('[chaoxing_push] backgroundDone 失败: $e');
    }
  }

  static ChaoxingNoticePushState _decodeState(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const ChaoxingNoticePushState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ChaoxingNoticePushState.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (e) {
      debugPrint('[chaoxing_push] 状态解析失败: $e');
    }
    return const ChaoxingNoticePushState();
  }
}
