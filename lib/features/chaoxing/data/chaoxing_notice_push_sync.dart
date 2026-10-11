/// 把「学习通消息推送」偏好同步给运行期实现（按平台分流）。
///
/// 触发点与 §35 的课前提醒**同一处**：`HomeWidgetSyncScope._sync()` 的首帧 + 回前台
/// （`lib/features/home_widget/presentation/home_widget_sync_scope.dart`）。
/// 那里也是认证快照（含 TGC）的写入点 —— 顺序上它在前，所以 Android 的后台那趟
/// 一定能读到当下这一枚票据。
///
/// 口径：
/// - **关闭开关 / 未登录 → 一律 configure(disabled)**（Android 撤周期任务、
///   桌面摘托盘图标并停轮询）；偏好本身留在 Hive，开回来还在；
/// - 两个平台都幂等（Android `hasPending` 早退；桌面只是重置周期），
///   所以每次回前台都调一次不会重置周期；
/// - 不支持的平台走 `ChaoxingNoticePushNoopRuntime`，静默返回 false。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_notice_push_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// 偏好 → 运行期的同步器。
class ChaoxingNoticePushSync {
  ChaoxingNoticePushSync(this._ref);

  final Ref _ref;

  /// 幂等同步：返回**是否已排上**（Android = 周期任务；桌面 = 轮询器已启动）。
  ///
  /// 任何异常都吞掉（推送配置坏了不该影响首页任何功能）。
  Future<bool> syncNow() async {
    try {
      final store = _ref.read(chaoxingNoticePushPrefsStoreProvider);
      await store.ensureLoaded();
      final runtime = _ref.read(chaoxingNoticePushRuntimeProvider);
      final config = store.config;
      final account = _ref.read(currentAccountProvider);
      // 未登录时就算排着也只会白跑（Android 读不到 TGC、桌面取不到通知）。
      final eligible = config.enabled && account.isNotEmpty;
      return await runtime.configure(
        eligible ? config : const ChaoxingNoticePushConfig(),
      );
    } catch (e) {
      debugPrint('[chaoxing_push] 排程同步失败: $e');
      return false;
    }
  }

  /// 立刻检查一次（设置页按钮）。
  ///
  /// ⚠ 两个平台的**语义不同**：桌面端这行调用会同步跑完一趟（结果立刻可见）；
  /// Android 只是把一个一次性任务排给系统，真正取数在后台 isolate 里。
  Future<bool> checkNow() =>
      _ref.read(chaoxingNoticePushRuntimeProvider).checkNow();

  /// 发一条测试通知（设置页按钮；不碰账本、不改开关）。
  Future<bool> presentTest() =>
      _ref.read(chaoxingNoticePushRuntimeProvider).presentTest();
}

final chaoxingNoticePushSyncProvider = Provider<ChaoxingNoticePushSync>(
  ChaoxingNoticePushSync.new,
);
