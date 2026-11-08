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
import 'package:smarter_jxufe/features/alerts/data/alert_codec.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_bridge.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';

/// 电费取数口（桌面端由 provider 注入；测试可换成假闭包）。
typedef AlertElectricityReader = Future<ElectricityReading?> Function();

/// 网费取数口。
typedef AlertNetFeeReader = Future<NetFeeReading?> Function();

/// 成绩取数口：返回**当前课程名集合 + 分数表**（`null` = 没取到，
/// 不许当成「没有变更」）。一次 HTML 解析同时供给「出成绩了」与「分数变了」。
typedef AlertGradeReader = Future<GradeSnapshot?> Function();

/// 排名取数口：加权成绩的班级 / 专业 / 年级（`null` = 没取到）。
typedef AlertRankReader = Future<WeightedRankReading?> Function();

/// 体测取数口：学年总评（`null` = 没取到；服务端限制时段时返回 `notice`）。
typedef AlertTiceReader = Future<TiceReading?> Function();

/// 志愿时长取数口：累计认定时长（`null` = 没取到）。
typedef AlertVolunteerReader = Future<double?> Function();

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
    title: '通知与预警测试',
    body: '看到这条说明系统通知这条路是通的。',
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
    required AlertElectricityReader electricityReader,
    required AlertNetFeeReader netFeeReader,
    required AlertGradeReader gradeReader,
    AlertRankReader? rankReader,
    AlertTiceReader? ticeReader,
    AlertVolunteerReader? volunteerReader,
    this.store = const AlertStateStore(),
    this.interval = const Duration(minutes: alertDesktopIntervalMinutes),
  }) : _readAccount = readAccount,
       _readPrefs = readPrefs,
       _electricityReader = electricityReader,
       _netFeeReader = netFeeReader,
       _gradeReader = gradeReader,
       _rankReader = rankReader,
       _ticeReader = ticeReader,
       _volunteerReader = volunteerReader;

  final String Function() _readAccount;
  final AlertPrefs Function() _readPrefs;
  final AlertElectricityReader _electricityReader;
  final AlertNetFeeReader _netFeeReader;
  final AlertGradeReader _gradeReader;

  /// 后加的四类取数口可空：测试只关心前三类时不必造四个假闭包
  /// （`null` = 这一类取不到，状态行会如实说「没取到」）。
  final AlertRankReader? _rankReader;
  final AlertTiceReader? _ticeReader;
  final AlertVolunteerReader? _volunteerReader;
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
  Future<bool> presentTest() => DesktopTrayBridge.notify(
    title: '通知与预警测试',
    body: '看到这条说明桌面通知这条路是通的。',
  );

  /// 跑一趟：取数 → 比对账本 → 投递 → 写回状态。
  ///
  /// [force] = true 时忽略防抖闸门（用户点「立即检查一次」）。
  /// 返回本次推出去的条数；任何失败都不抛（预警坏了不该影响 App 其它功能）。
  Future<int> tick({bool force = false}) async {
    if (_busy) return 0; // 上一趟还没跑完（网络慢 / 定时器与手动点重叠）
    _busy = true;
    try {
      final account = _readAccount();
      var state = alertStateForAccount(await store.read(), account);
      final now = DateTime.now();
      if (!force &&
          !alertsDue(state: state, now: now, interval: interval)) {
        return 0;
      }
      if (account.isEmpty) {
        await store.write(state);
        return 0;
      }

      final prefs = _readPrefs();
      if (!prefs.anyEnabled) {
        await store.write(state);
        return 0;
      }

      // 七类各自独立容错：一类取不到不影响另外几类（null = 没取到，如实记账）。
      final electricity = prefs.electricityEnabled
          ? await _guard(_electricityReader)
          : null;
      final netFee = prefs.netFeeEnabled ? await _guard(_netFeeReader) : null;
      // 成绩那一次 HTML 解析同时供给「出成绩了」与「分数变了」两个开关。
      final gradeSnapshot = (prefs.gradeEnabled || prefs.gradeScoreEnabled)
          ? await _guard(_gradeReader)
          : null;
      final rank = prefs.rankEnabled && _rankReader != null
          ? await _guard(_rankReader)
          : null;
      final tice = prefs.ticeEnabled && _ticeReader != null
          ? await _guard(_ticeReader)
          : null;
      final volunteer = prefs.volunteerEnabled && _volunteerReader != null
          ? await _guard(_volunteerReader)
          : null;

      final result = runAlertCheck(
        prefs: prefs,
        state: state,
        electricity: electricity,
        netFee: netFee,
        gradeNames: gradeSnapshot?.names,
        gradeScores: gradeSnapshot?.scores,
        rank: rank,
        tice: tice,
        volunteerHours: volunteer,
        now: now,
      );

      var delivered = 0;
      for (final n in result.notifications) {
        // 点气泡跳到对应页面（电费 / 网费 / 成绩 / 体测 / 志愿各一页）——
        // 路由的唯一出处是 `alertRouteOf`，别在这里另判一套。
        if (await DesktopTrayBridge.notify(
          title: n.title,
          body: n.body,
          route: n.route,
        )) {
          delivered++;
        }
      }

      final pushed = result.notifications.length;
      final status = pushed == 0
          ? result.state.lastResult
          : delivered == 0
          // 投递成功与「抓到几条」是两件事（照 §46.5.2 的第 4 个坑）：
          // `Shell_NotifyIcon` 可能被系统拒，那时不许写「已提醒 N 条」。
          ? '抓到 $pushed 条提醒，但系统没接受桌面通知（检查托盘与通知设置）'
          : result.state.lastResult;
      await store.write(result.state.copyWith(lastResult: status));
      debugPrint(
        '[alerts] 桌面检查完成：提醒 $pushed 条，投递 $delivered 条',
      );
      return pushed;
    } catch (e) {
      debugPrint('[alerts] 桌面检查失败: $e');
      return 0;
    } finally {
      _busy = false;
    }
  }

  /// 取数口的统一容错：抛异常一律当「没取到」，只打日志。
  Future<T?> _guard<T>(Future<T?> Function() read) async {
    try {
      return await read();
    } catch (e) {
      debugPrint('[alerts] 取数失败: $e');
      return null;
    }
  }
}

/// 偏好 → 镜像 JSON（Android 那趟读的就是它）。
String _alertPrefsJson(AlertPrefs prefs) => encodeAlertPrefs(prefs);
