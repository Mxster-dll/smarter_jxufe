/// 把「通知与预警」偏好同步给运行期实现（按平台分流）。
///
/// 触发点与 §35 课前提醒 / §46 学习通推送**同一处**：
/// `HomeWidgetSyncScope._sync()` 的首帧 + 回前台
/// （`lib/features/home_widget/presentation/home_widget_sync_scope.dart`）。
/// 那里也是认证快照（含 GUID）的写入点 —— 顺序上它在前，所以 Android 的后台那趟
/// 一定能读到当下这份镜像。
///
/// 口径：
/// - **三个开关全关 / 未登录 → 一律 configure(全关)**（Android 写全关镜像让后台那趟
///   直接跳过；桌面摘托盘图标并停定时器）；偏好本身留在 Hive，开回来还在；
/// - 两个平台都幂等（Android 只是写一份 JSON；桌面只是重置周期），
///   所以每次回前台都调一次不会重置周期；
/// - 不支持的平台走 `AlertsNoopRuntime`，静默返回 false。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/alerts/data/providers/alerts_providers.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';

/// 偏好 → 运行期的同步器。
class AlertsSync {
  AlertsSync(this._ref);

  final Ref _ref;

  /// 幂等同步：返回**运行期是否已就绪**（Android = 镜像已写；桌面 = 定时器 + 托盘图标）。
  ///
  /// 任何异常都吞掉（预警配置坏了不该影响首页任何功能）。
  Future<bool> syncNow() async {
    try {
      final store = _ref.read(alertPrefsStoreProvider);
      await store.ensureLoaded();
      final runtime = _ref.read(alertsRuntimeProvider);
      final account = _ref.read(currentAccountProvider);
      // 未登录时就算排着也只会白跑（Android 读不到宿舍绑定，桌面取不到成绩）。
      final prefs = store.prefs;
      final eligible = prefs.anyEnabled && account.isNotEmpty;
      return await runtime.configure(eligible ? prefs : const AlertPrefs());
    } catch (e) {
      debugPrint('[alerts] 运行期同步失败: $e');
      return false;
    }
  }

  /// 立刻检查一次（设置页按钮）。
  ///
  /// ⚠ 两个平台的**语义不同**：桌面端这行调用会同步跑完一趟（结果立刻可见）；
  /// Android 只是把一个一次性后台刷新排给系统，真正取数在另一个 isolate 里。
  Future<bool> checkNow() => _ref.read(alertsRuntimeProvider).checkNow();

  /// 发一条测试通知（设置页按钮；不碰账本、不改开关）。
  Future<bool> presentTest() =>
      _ref.read(alertsRuntimeProvider).presentTest();
}

final alertsSyncProvider = Provider<AlertsSync>(AlertsSync.new);
