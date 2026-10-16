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
/// | 投递 | 原生 `NotificationManager`（`NoticePushBridge`） | 原生托盘气泡（`NoticeToast`） |
/// | App 关掉后 | 仍会检查（受系统省电策略影响） | **不会**（纯客户端，没有服务端推送） |
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_bridge.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_toast_bridge.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// 运行期状态在 Hive 里的键（**只桌面端用**：Android 那份在原生 SharedPreferences）。
const String chaoxingNoticePushStateKey = 'noticePushState';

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

  /// 当前运行状态（账本 / 上次检查 / 冷却）。
  Future<ChaoxingNoticePushState> readState();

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
  Future<ChaoxingNoticePushState> readState() async =>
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
  Future<ChaoxingNoticePushState> readState() =>
      ChaoxingNoticePushBridge.readState();

  @override
  Future<bool> presentTest() => ChaoxingNoticePushBridge.postNotice(
    id: chaoxingNoticePushOverflowNotifyId,
    title: '学习通推送测试',
    body: '看到这条说明系统通知这条路是通的。',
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
  ChaoxingNoticePushDesktopRuntime(this._ref);

  final Ref _ref;

  /// 托盘图标的租约方标识。
  static const String _trayOwner = 'chaoxing';

  Timer? _timer;
  bool _busy = false;
  Duration _interval = Duration(minutes: chaoxingNoticePushDefaultInterval);

  @override
  bool get runsInBackground => false;

  @override
  Future<bool> configure(ChaoxingNoticePushConfig config) async {
    _interval = Duration(minutes: config.safeIntervalMinutes);
    // 托盘图标 = 「推送开着」的可见指示（也解释了为什么托盘里多了个图标）。
    //
    // ⚠ 2026-10-11 起走**租约**而不是直接 `configure(enabled:)`：托盘图标现在有
    // 两个租约方（本模块与「通知与预警」§51），直接摘图标会把对方的气泡一起掐掉。
    if (!config.enabled) {
      await ChaoxingNoticeToastBridge.release(_trayOwner);
      stop();
      return false;
    }
    final iconReady = await ChaoxingNoticeToastBridge.acquire(
      _trayOwner,
      tooltip: '智慧er江财 · 学习通推送已开启',
    );
    start();
    return iconReady;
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
    await tick(force: true);
    return true;
  }

  @override
  Future<ChaoxingNoticePushState> readState() => _loadState();

  @override
  Future<bool> presentTest() => ChaoxingNoticeToastBridge.notify(
    title: '学习通推送测试',
    body: '看到这条说明桌面通知这条路是通的。',
  );

  /// 跑一趟：取通知（1 请求）→ 比对账本 → 投递 → 写回状态。
  ///
  /// [force] = true 时忽略防抖闸门（用户点「立即检查一次」）。
  /// 返回本次推出去的条数；任何失败都不抛（推送坏了不该影响 App 其它功能）。
  Future<int> tick({bool force = false}) async {
    if (_busy) return 0; // 上一趟还没跑完（网络慢 / 定时器与手动点重叠）
    _busy = true;
    try {
      final account = _ref.read(currentAccountProvider);
      var state = chaoxingNoticePushStateForAccount(await _loadState(), account);
      final now = DateTime.now();
      if (!force &&
          !chaoxingNoticePollDue(state: state, now: now, interval: _interval)) {
        return 0;
      }
      if (account.isEmpty) {
        await _saveState(state);
        return 0;
      }

      // 复用 App 内的会话：这一趟只有 **1 个请求**（`fetchNoticesOnly`）。
      final notices = await _ref.read(chaoxingNoticeFetcherProvider)();
      if (notices == null) {
        await _saveState(
          state.copyWith(
            lastCheckAt: now,
            lastResult: '本次没取到通知（网络或学习通限额），下一趟再试',
          ),
        );
        return 0;
      }

      final firstRun = !state.seeded;
      final plan = chaoxingNoticePushPlan(notices: notices, state: state);
      // ⚠ **投递成功与「抓到几条」是两件事**：`Shell_NotifyIcon` 可能被系统拒
      // （托盘被策略挡住 / 沙箱化的进程给壳进程发消息会被判 ACCESS_DENIED）。
      // 那种情况下不许写「抓到 N 条新通知」——用户会以为通知发出来了。
      var delivered = 0;
      for (final notice in plan.fresh) {
        final text = chaoxingNoticePushText(notice, now: now);
        if (await ChaoxingNoticeToastBridge.notify(
          title: text.title,
          body: text.body,
        )) {
          delivered++;
        }
      }
      if (plan.overflow > 0) {
        final text = chaoxingNoticePushOverflowText(plan.overflow);
        if (await ChaoxingNoticeToastBridge.notify(
          title: text.title,
          body: text.body,
        )) {
          delivered++;
        }
      }

      final pushed = plan.fresh.length + plan.overflow;
      final String result;
      if (firstRun) {
        result = '首次检查只记账（不补推历史通知）';
      } else if (pushed == 0) {
        result = '本次没有新通知';
      } else if (delivered == 0) {
        result = '抓到 $pushed 条新通知，但系统没接受桌面通知（检查托盘与通知设置）';
      } else {
        result = '抓到 $pushed 条新通知';
      }
      await _saveState(
        state.copyWith(
          seenIds: plan.seenIds,
          seeded: plan.seeded,
          lastCheckAt: now,
          lastNewCount: pushed,
          lastResult: result,
          clearChallenge: true,
          clearSessionBlock: true,
        ),
      );
      debugPrint(
        '[chaoxing_push] 桌面检查完成：通知 ${notices.length} 条，新推 $pushed 条',
      );
      return pushed;
    } catch (e) {
      debugPrint('[chaoxing_push] 桌面检查失败: $e');
      return 0;
    } finally {
      _busy = false;
    }
  }

  Future<ChaoxingNoticePushState> _loadState() async {
    try {
      final box = await Hive.openBox<String>(chaoxingPrefsBoxName);
      final raw = box.get(chaoxingNoticePushStateKey);
      if (raw == null || raw.isEmpty) return const ChaoxingNoticePushState();
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ChaoxingNoticePushState.fromJson(
          decoded.map((k, v) => MapEntry('$k', v)),
        );
      }
    } catch (e) {
      debugPrint('[chaoxing_push] 账本读取失败: $e');
    }
    return const ChaoxingNoticePushState();
  }

  Future<void> _saveState(ChaoxingNoticePushState state) async {
    try {
      final box = await Hive.openBox<String>(chaoxingPrefsBoxName);
      await box.put(chaoxingNoticePushStateKey, jsonEncode(state.toJson()));
    } catch (e) {
      debugPrint('[chaoxing_push] 账本写入失败: $e');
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
  if (Platform.isWindows) return ChaoxingNoticePushDesktopRuntime(ref);
  return const ChaoxingNoticePushNoopRuntime();
});
