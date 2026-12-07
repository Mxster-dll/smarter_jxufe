/// 「通知与预警」的**运行期实现**：谁在检查、谁把通知投递出去。
///
/// 两个平台的能力差别是结构性的，所以按平台分成两份实现（**领域口径、账本语义、
/// 文案、通知 id 全部共用** `domain/alert_*.dart`，照 §46 的架构抄）：
///
/// 七类：电费 / 网费 / 出成绩了 / 成绩分数 / 排名 / 体测 / 志愿
/// （后四条 2026-11-09 追加，见 §51.14）。
///
/// | | Android | Windows 桌面 |
/// |---|---|---|
/// | 谁在检查 | 系统 `JobScheduler`（job 8802，16 分钟）拉起 headless isolate，搭现成的小组件后台那趟 | **App 运行期间的 `Timer`**（主 isolate） |
/// | 账本存哪 | 原生 SharedPreferences（后台 isolate 不能碰 Hive） | Hive `alertsPrefs` |
/// | 投递 | 原生 `NotificationManager`（`HomeWidgetBridge.postAlertNotice`） | 原生托盘气泡（`tray_icon.cpp`） |
/// | App 关掉后 | 仍会检查（受系统省电策略影响） | **不会**（纯客户端，没有服务端推送） |
///
/// ⚠ **平台门控只在 `alertsRuntimeProvider` 一处**（在 `data/providers/alerts_providers.dart`）：
/// 设置页的卡片**不许**判平台（照 §35 / §46 同款守卫）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_check_readers.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_codec.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_bridge.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart' show alertsDue;
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/desktop_alert_check_receipt.dart';

/// 「通知与预警」的运行期实现。
abstract class AlertsRuntime {
  /// 是否为「系统排程、App 关掉也可能跑」的后台模式（Android）。
  ///
  /// 界面据此说清代价：桌面端只在 App 运行期间检查（⑦ 的固有限制）。
  bool get runsInBackground;

  /// 同步偏好（Android = 写运行期镜像；桌面 = 起停定时器与托盘图标）。
  /// 返回**运行期是否已就绪**。
  Future<bool> configure(AlertPrefs prefs);

  /// 立刻检查一次。桌面端**当场跑完**；Android 只是把一个一次性任务排给系统。
  Future<bool> checkNow();

  /// 当前账本（含三类状态行）。
  Future<AlertState> readState();

  /// 发一条**测试**通知（设置页按钮；不碰账本）。
  Future<bool> presentTest();

  /// 停止（关开关 / 退出登录）。
  Future<void> stop();
}

/// 其它平台（macOS / Linux）：什么都不做，也不报错。
class AlertsNoopRuntime implements AlertsRuntime {
  const AlertsNoopRuntime();

  @override
  bool get runsInBackground => false;

  @override
  Future<bool> configure(AlertPrefs prefs) async => false;

  @override
  Future<bool> checkNow() async => false;

  @override
  Future<AlertState> readState() async => const AlertState();

  @override
  Future<bool> presentTest() async => false;

  @override
  Future<void> stop() async {}
}

/// Android：全部转交给原生（真身在后台那趟里跑，见 `home_widget_background.dart`）。
class AlertsAndroidRuntime implements AlertsRuntime {
  const AlertsAndroidRuntime();

  @override
  bool get runsInBackground => true;

  @override
  Future<bool> configure(AlertPrefs prefs) async {
    // ⚠ **无论开关是不是全关都要写镜像**：后台那趟读的就是这一份，
    // 不写的话「刚关掉电费预警」会被旧的镜像覆盖回去。
    await AlertsBridge.writePrefs(_alertPrefsJson(prefs));
    // 小组件的周期任务在 App 一启动就排好了（`WidgetRefreshScheduler.ensurePeriodic`），
    // 预警搭的就是那一趟 → 这里没有自己的排程要管。
    return true;
  }

  @override
  Future<bool> checkNow() => AlertsBridge.requestCheckNow();

  @override
  Future<AlertState> readState() async =>
      decodeAlertState(await AlertsBridge.readState());

  @override
  Future<bool> presentTest() => AlertsBridge.postNotice(
    id: alertTestNotifyId,
    title: alertTestNotificationTitle,
    body: alertTestNotificationBody,
  );

  @override
  Future<void> stop() async {
    await AlertsBridge.writePrefs(_alertPrefsJson(const AlertPrefs()));
  }
}

/// Windows 桌面：主 isolate 的定时器 + 托盘气泡投递。
///
/// ⚠ 与 Android 的**结构性差别**：这里没有系统排程，**App 关掉就不再检查**
/// （纯客户端项目没有服务端推送，这是能做到的极限）。
class AlertsDesktopRuntime implements AlertsRuntime {
  AlertsDesktopRuntime({
    required String Function() readAccount,
    required AlertPrefs Function() readPrefs,
    required AlertCheckReaders Function(String, DateTime) readersFor,
    this.store = const AlertStateStore(),
    this.interval = const Duration(minutes: alertDesktopIntervalMinutes),
  }) : _readAccount = readAccount,
       _readPrefs = readPrefs,
       _readersFor = readersFor;

  final String Function() _readAccount;
  final AlertPrefs Function() _readPrefs;
  final AlertCheckReaders Function(String, DateTime) _readersFor;
  final AlertStateStore store;

  /// 检查周期（与 Android 那趟同频 = 16 分钟）。
  final Duration interval;

  Timer? _timer;
  bool _busy = false;

  @override
  bool get runsInBackground => false;

  /// 托盘图标不再由开关增删（2026-11-07 起常显，见 docs/agents/57）：
  /// 这里只管定时器；老的「图标租约」与「开关摘图标」的语义都撤了。
  @override
  Future<bool> configure(AlertPrefs prefs) async {
    if (!prefs.anyEnabled) {
      await stop();
      return false;
    }
    start();
    return DesktopTrayBridge.isSupported;
  }

  /// 启动周期检查（幂等：重复调用只是把周期对齐）。
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(tick()));
    debugPrint('[alerts] 桌面检查已启动：每 ${interval.inMinutes} 分钟');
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
  Future<AlertState> readState() => store.read();

  @override
  Future<bool> presentTest() => presentTestOnWindows();

  /// Shared by the settings button and the desktop host. No polling, ledger
  /// writes, preferences, or notification plugin initialization are involved.
  static Future<bool> presentTestOnWindows() => DesktopTrayBridge.notify(
    title: alertTestNotificationTitle,
    body: alertTestNotificationBody,
  );

  /// 跑一趟：取数 → 比对账本 → 投递 → 写回状态。
  ///
  /// [force] = true 时忽略防抖闸门（用户点「立即检查一次」）。
  /// 保留定时检查的旧计数接口；需要投递回执的调用方用 [checkWithReceipt]。
  Future<int> tick({bool force = false}) async {
    final result = await checkWithReceipt(force: force);
    return switch (result.status) {
      DesktopAlertCheckStatus.checked => result.candidateCount,
      DesktopAlertCheckStatus.accountChanged => result.acceptedCount,
      _ => 0,
    };
  }

  /// 同一检查路径提供候选数、实际尝试数、系统接受数和写账结果。
  Future<DesktopAlertCheckReceipt> checkWithReceipt({bool force = false}) async {
    if (_busy) {
      return const DesktopAlertCheckReceipt(status: DesktopAlertCheckStatus.busy);
    }
    var candidates = 0;
    var attempted = 0;
    var accepted = 0;
    DesktopAlertCheckReceipt receipt(DesktopAlertCheckStatus status) =>
        DesktopAlertCheckReceipt(
          status: status,
          candidateCount: candidates,
          attemptedCount: attempted,
          acceptedCount: accepted,
          ledgerRecorded: status == DesktopAlertCheckStatus.checked,
        );
    _busy = true;
    try {
      final account = _readAccount();
      final state = alertStateForAccount(await store.read(), account);
      if (_readAccount() != account) {
        return receipt(DesktopAlertCheckStatus.accountChanged);
      }
      final now = DateTime.now();
      if (!force &&
          !alertsDue(state: state, now: now, interval: interval)) {
        return receipt(DesktopAlertCheckStatus.notDue);
      }
      if (account.isEmpty) {
        await store.write(state);
        return receipt(DesktopAlertCheckStatus.noAccount);
      }

      final prefs = _readPrefs();
      if (!prefs.anyEnabled) {
        await store.write(state);
        return receipt(DesktopAlertCheckStatus.disabled);
      }

      final result = await _readersFor(account, now).check(
        prefs: prefs, state: state, now: now,
      );
      // 网络请求期间切换账号：旧账号结果不得投递到新账号或覆盖账本。
      if (_readAccount() != account) {
        return receipt(DesktopAlertCheckStatus.accountChanged);
      }

      candidates = result.notifications.length;
      for (final n in result.notifications) {
        if (_readAccount() != account) {
          return receipt(DesktopAlertCheckStatus.accountChanged);
        }
        // 点气泡跳到对应页面（电费 / 网费 / 成绩 / 体测 / 志愿各一页）——
        // 路由的唯一出处是 `alertRouteOf`，别在这里另判一套。
        attempted++;
        if (await DesktopTrayBridge.notify(
          title: n.title,
          body: n.body,
          route: n.route,
        )) {
          accepted++;
        }
      }

      final status = candidates == 0 || candidates == accepted
          ? result.state.lastResult
          : accepted == 0
          // 投递成功与「抓到几条」是两件事（照 §46.5.2 的第 4 个坑）：
          // `Shell_NotifyIcon` 可能被系统拒，那时不许写「已提醒 N 条」。
          ? '抓到 $candidates 条提醒，但系统没接受桌面通知（检查托盘与通知设置）'
          : '抓到 $candidates 条提醒，系统接受 $accepted 条桌面通知请求';
      if (_readAccount() != account) {
        return receipt(DesktopAlertCheckStatus.accountChanged);
      }
      await store.write(result.state.copyWith(lastResult: status));
      debugPrint(
        '[alerts] 桌面检查完成：候选 $candidates 条，系统接受 $accepted 条',
      );
      return receipt(DesktopAlertCheckStatus.checked);
    } catch (e) {
      debugPrint('[alerts] 桌面检查失败: $e');
      return receipt(DesktopAlertCheckStatus.failed);
    } finally {
      _busy = false;
    }
  }
}

/// 偏好 → 镜像 JSON（Android 那趟读的就是它）。
String _alertPrefsJson(AlertPrefs prefs) => encodeAlertPrefs(prefs);
