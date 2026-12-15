/// 「学习通推送」的**运行期实现**：谁在轮询、谁把通知投递出去。
///
/// 两个平台的能力差别是结构性的，所以这里按平台分成两份实现（**领域口径、
/// 去重账本、文案、通知 id 全部共用** `domain/chaoxing_notice_push.dart`）：
///
/// | | Android | Windows 桌面 |
/// |---|---|---|
/// | 谁在轮询 | 系统 `JobScheduler`（job 8810）拉起 headless isolate | **App 运行期间的 `Timer`**（主 isolate） |
/// | 每趟成本 | ≈6~7 个请求（会话不落盘，要重走换证链） | **1 个请求**（复用内存里的会话） |
/// | 账本存哪 | 原生 SharedPreferences（后台 isolate 不能碰 Hive） | Hive `chaoxingPrefs` |
/// | 投递 | 原生 `NotificationManager`（`NoticePushBridge`） | 原生托盘气泡（`tray_icon.cpp`） |
/// | App 关掉后 | 仍会检查（受系统省电策略影响） | **不会**（纯客户端，没有服务端推送） |
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_bridge.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_state_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_notice_push_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/desktop_chaoxing_check_receipt.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 一条通知的投递件（两个平台共用同一份领域文案，只是出口不同）。
abstract class ChaoxingNoticePushRuntime {
  /// 是否为「系统排程、App 关掉也可能跑」的后台模式（Android）。
  ///
  /// 界面据此说清代价：桌面端只在 App 运行期间检查。
  bool get runsInBackground;

  /// 排程 / 取消。返回是否**已排上**（Android = 周期任务；桌面 = 轮询器已启动）。
  Future<bool> configure(ChaoxingNoticePushConfig config);

  /// 立刻检查一次。桌面端是**同步跑完一趟**（结果立刻可见）；Android 只是排任务。
  Future<bool> checkNow();

  /// 当前运行状态。桌面端指定账号时也纳入该账号的手动检查记录。
  Future<ChaoxingNoticePushState> readState({String? account});

  /// 发一条**测试**通知（设置页按钮；不碰账本）。
  Future<bool> presentTest();

  /// 停止（关开关 / 退出登录）。
  Future<void> stop();
}

/// 其它平台（macOS / Linux）：什么都不做，也不报错。
class ChaoxingNoticePushNoopRuntime implements ChaoxingNoticePushRuntime {
  const ChaoxingNoticePushNoopRuntime();

  @override
  bool get runsInBackground => false;

  @override
  Future<bool> configure(ChaoxingNoticePushConfig config) async => false;

  @override
  Future<bool> checkNow() async => false;

  @override
  Future<ChaoxingNoticePushState> readState({String? account}) async =>
      const ChaoxingNoticePushState();

  @override
  Future<bool> presentTest() async => false;

  @override
  Future<void> stop() async {}
}

/// Android：全部转交给原生（真身在后台 isolate 里跑，见 `chaoxing_notice_poll_entry.dart`）。
class ChaoxingNoticePushAndroidRuntime implements ChaoxingNoticePushRuntime {
  const ChaoxingNoticePushAndroidRuntime();

  @override
  bool get runsInBackground => true;

  @override
  Future<bool> configure(ChaoxingNoticePushConfig config) =>
      ChaoxingNoticePushBridge.configure(config);

  @override
  Future<bool> checkNow() => ChaoxingNoticePushBridge.checkNow();

  @override
  Future<ChaoxingNoticePushState> readState({String? account}) =>
      ChaoxingNoticePushBridge.readState();

  @override
  Future<bool> presentTest() => ChaoxingNoticePushBridge.postNotice(
    id: chaoxingNoticePushOverflowNotifyId,
    title: chaoxingNoticePushTestTitle,
    body: chaoxingNoticePushAndroidTestBody,
  );

  @override
  Future<void> stop() async {
    await ChaoxingNoticePushBridge.configure(
      const ChaoxingNoticePushConfig(),
    );
  }
}

/// Windows 桌面：主 isolate 的定时器轮询 + 托盘气泡投递。
///
/// ⚠ 与 Android 的**结构性差别**：这里没有系统排程，**App 关掉就不再检查**
/// （纯客户端项目没有服务端推送，这是能做到的极限）。好处是便宜得多：会话在内存里，
/// 每趟只有 **1 个请求**（`fetchNoticesOnly`），不像后台 isolate 每趟都要重走换证链。
class ChaoxingNoticePushDesktopRuntime implements ChaoxingNoticePushRuntime {
  ChaoxingNoticePushDesktopRuntime(
    this._ref, {
    ChaoxingNoticePushStateStore? store,
  }) : _store = store ?? const ChaoxingNoticePushStateStore();

  final Ref _ref;
  final ChaoxingNoticePushStateStore _store;

  Timer? _timer;
  bool _busy = false;
  Duration _interval = Duration(minutes: chaoxingNoticePushDefaultInterval);

  @override
  bool get runsInBackground => false;

  @override
  Future<bool> configure(ChaoxingNoticePushConfig config) async {
    _interval = Duration(minutes: config.safeIntervalMinutes);
    // ⚠ 托盘图标**不归这个开关管**（2026-11-07 起常显，见 docs/agents/57）：
    // 这里只负责定时器；气泡投得出去与否由每次 `notify` 的返回值说话。
    // 老的「图标租约」（`acquire` / `release`）与「用开关增删图标」的语义都已撤掉
    // —— 图标不再是谁的可见指示，只是应用在托盘里的一份存在。
    if (!config.enabled) {
      stop();
      return false;
    }
    start();
    return DesktopTrayBridge.isSupported;
  }

  /// 启动周期轮询（幂等：重复调用只是把周期对齐到新间隔）。
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => unawaited(tick()));
    debugPrint('[chaoxing_push] 桌面轮询已启动：每 ${_interval.inMinutes} 分钟');
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<bool> checkNow() async {
    return (await checkAndSend()).ledgerRecorded;
  }

  @override
  Future<ChaoxingNoticePushState> readState({String? account}) async =>
      account == null ? _store.read() : (await _store.readStatus(account)).state;

  @override
  Future<bool> presentTest() => presentTestOnWindows();

  static Future<bool> presentTestOnWindows() => DesktopTrayBridge.notify(
    title: chaoxingNoticePushTestTitle,
    body: chaoxingNoticePushWindowsTestBody,
  );

  /// 跑一趟：取通知（1 请求）→ 比对账本 → 投递 → 写回状态。
  ///
  /// [force] = true 时忽略防抖闸门（用户点「立即检查一次」）。
  /// 此兼容返回值只数候选，不代表平台接受。
  Future<int> tick({bool force = false}) async {
    final receipt = await _runCheck(force: force);
    return receipt.ledgerRecorded ? receipt.candidateCount : 0;
  }

  /// GUI「立即检查」与 Windows CLI 共用的正式投递入口。
  Future<DesktopChaoxingCheckReceipt> checkAndSend() =>
      _runCheck(force: true, requireEnabled: true);

  Future<DesktopChaoxingCheckReceipt> _runCheck({
    required bool force,
    bool requireEnabled = false,
  }) async {
    if (_busy) {
      return const DesktopChaoxingCheckReceipt(status: DesktopChaoxingCheckStatus.busy);
    }
    _busy = true;
    var candidateCount = 0;
    var attemptedCount = 0;
    var acceptedCount = 0;
    var recorded = false;
    var accountChanged = false;
    ProviderSubscription<String>? accountSubscription;

    DesktopChaoxingCheckReceipt result(DesktopChaoxingCheckStatus status) =>
        DesktopChaoxingCheckReceipt(
          status: accountChanged ? DesktopChaoxingCheckStatus.accountChanged : status,
          candidateCount: candidateCount,
          attemptedCount: attemptedCount,
          acceptedCount: acceptedCount,
          ledgerRecorded: recorded,
        );

    try {
      final account = _ref.read(currentAccountProvider);
      if (account.isEmpty) return result(DesktopChaoxingCheckStatus.noAccount);
      // 比较首尾账号会漏掉 A → B → A；检查期间一旦换过账号，就不再投递或开新写入。
      accountSubscription = _ref.listen(currentAccountProvider, (previous, next) {
        if (previous != next) accountChanged = true;
      });
      if (requireEnabled) {
        final prefs = _ref.read(chaoxingNoticePushPrefsStoreProvider);
        await prefs.ensureLoaded();
        if (accountChanged || !prefs.config.enabled) {
          return result(DesktopChaoxingCheckStatus.disabled);
        }
      }
      final state = chaoxingNoticePushStateForAccount(await _store.read(), account);
      if (accountChanged) return result(DesktopChaoxingCheckStatus.accountChanged);
      final now = DateTime.now();
      if (!force &&
          !chaoxingNoticePollDue(state: state, now: now, interval: _interval)) {
        return result(DesktopChaoxingCheckStatus.notDue);
      }

      // 复用 App 内的会话：这一趟只有 **1 个请求**（`fetchNoticesOnly`）。
      final notices = await _ref.read(chaoxingNoticeFetcherProvider)();
      if (accountChanged) return result(DesktopChaoxingCheckStatus.accountChanged);
      if (notices == null) {
        recorded = await _store.write(
          state.copyWith(
            lastCheckAt: now,
            lastResult: chaoxingDesktopNoticeCheckText(plan: null, firstRun: !state.seeded),
          ),
          canWrite: () => !accountChanged,
        );
        return result(recorded ? DesktopChaoxingCheckStatus.fetchFailed
            : DesktopChaoxingCheckStatus.failed);
      }

      final firstRun = !state.seeded;
      final plan = chaoxingNoticePushPlan(notices: notices, state: state);
      candidateCount = plan.fresh.length + plan.overflow;
      // ⚠ **投递成功与「抓到几条」是两件事**：`Shell_NotifyIcon` 可能被系统拒
      // （托盘被策略挡住 / 沙箱化的进程给壳进程发消息会被判 ACCESS_DENIED）。
      // 那种情况下不许写「抓到 N 条新通知」——用户会以为通知发出来了。
      Future<void> present(ChaoxingNoticePushText text) async {
        attemptedCount++;
        if (await DesktopTrayBridge.notify(
          title: text.title,
          body: text.body,
          // 点气泡 → 学习通主页。
          route: 'chaoxing',
        )) {
          acceptedCount++;
        }
      }
      for (final notice in plan.fresh) {
        if (accountChanged) return result(DesktopChaoxingCheckStatus.accountChanged);
        await present(chaoxingNoticePushText(notice, now: now));
      }
      if (!accountChanged && plan.overflow > 0) {
        await present(chaoxingNoticePushOverflowText(plan.overflow));
      }
      if (accountChanged) return result(DesktopChaoxingCheckStatus.accountChanged);

      final pushed = plan.newCount;
      final checkText = chaoxingDesktopNoticeCheckText(
        plan: plan, firstRun: firstRun, delivered: acceptedCount,
      );
      recorded = await _store.write(
        state.copyWith(
          seenIds: plan.seenIds,
          seeded: plan.seeded,
          lastCheckAt: now,
          lastNewCount: pushed,
          lastResult: checkText,
          clearChallenge: true,
          clearSessionBlock: true,
        ),
        canWrite: () => !accountChanged,
      );
      debugPrint(
        '[chaoxing_push] 桌面检查完成：通知 ${notices.length} 条，新推 $pushed 条',
      );
      if (!recorded) return result(DesktopChaoxingCheckStatus.failed);
      return result(firstRun ? DesktopChaoxingCheckStatus.seeded
          : DesktopChaoxingCheckStatus.checked);
    } catch (e) {
      debugPrint('[chaoxing_push] 桌面检查失败（${e.runtimeType}）');
      return result(DesktopChaoxingCheckStatus.failed);
    } finally {
      accountSubscription?.close();
      _busy = false;
    }
  }

}

/// 取通知的唯一入口（桌面轮询器每趟就调它一次）。
///
/// 单独抽成 provider 有两个原因：① 桌面那条路**只允许发这一个请求**
/// （`fetchNoticesOnly` 复用内存里的会话，不像后台 isolate 每趟都要重走换证链）；
/// ② 测试可以把它替换成一个假闭包，从而在不起网络、不造整个仓库的前提下
/// 验证「首轮只播种 / 第二轮才推」这条口径。
typedef ChaoxingNoticeFetcher = Future<List<ChaoxingNotice>?> Function();

final chaoxingNoticeFetcherProvider = Provider<ChaoxingNoticeFetcher>((ref) {
  return () async {
    final repository = await ref.watch(chaoxingRepositoryProvider.future);
    return repository.fetchNoticesOnly();
  };
});

/// 按平台挑实现（**界面层不许判平台**，这条分支就是唯一出处）。
final chaoxingNoticePushRuntimeProvider = Provider<ChaoxingNoticePushRuntime>((
  ref,
) {
  if (kIsWeb) return const ChaoxingNoticePushNoopRuntime();
  if (Platform.isAndroid) return const ChaoxingNoticePushAndroidRuntime();
  if (Platform.isWindows) {
    return ChaoxingNoticePushDesktopRuntime(
      ref,
      store: AppKernel.current?.desktopNoticePushStateStore(),
    );
  }
  return const ChaoxingNoticePushNoopRuntime();
});
