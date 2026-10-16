/// 一次「通知与预警」检查的**纯编排**（不碰网络、不碰存储、不碰平台）。
///
/// 两个平台共用这一份：
/// - Android：后台小组件那趟（`WidgetRefreshJobService`，16 分钟周期）里取好数
///   （电费余额 / 网费账号 / 成绩课程集合）后调它；
/// - Windows 桌面：主 isolate 的定时器（`AlertsDesktopRuntime`）取好数后调它。
///
/// 输出 = ① 新的账本；② 要投递的通知清单；③ 三类各一条状态行（设置页显示）。
/// 投递与持久化都由调用方做（Android 走原生 SharedPreferences + 原生通知，
/// 桌面走 Hive + 托盘气泡）—— **领域口径只有这一份**。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';

/// 要投递的一条通知（id 相同 = 原地更新）。
class AlertNotification {
  const AlertNotification({
    required this.id,
    required this.title,
    required this.body,
  });

  final int id;
  final String title;
  final String body;

  @override
  String toString() => 'AlertNotification($id, $title)';
}

/// 一次检查的结果。
class AlertCheckResult {
  const AlertCheckResult({
    required this.state,
    required this.notifications,
    required this.electricityStatus,
    required this.netFeeStatus,
    required this.gradeStatus,
  });

  /// 更新后的账本（调用方负责落盘）。
  final AlertState state;

  /// 本次要投递的通知（顺序 = 电费 → 网费 → 成绩）。
  final List<AlertNotification> notifications;

  /// 电费那一行的状态文案（**如实说**：未绑定 / 数据不足 / 已提醒…）。
  final String electricityStatus;

  /// 网费那一行的状态文案。
  final String netFeeStatus;

  /// 成绩那一行的状态文案。
  final String gradeStatus;

  /// 状态行的一句话汇总（落进账本的 `lastResult`）。
  String get summary {
    if (notifications.isEmpty) return '检查完成，本次没有需要提醒的';
    return '本次推送 ${notifications.length} 条提醒';
  }
}

/// 跑一趟检查。
///
/// [electricity] / [netFee] / [gradeNames] 为 `null` 表示**这一类没取到数**
/// （未配置 / 网络失败 / 未登录）—— 那种情况下**不许假装「没问题」**，
/// 状态行照实说，账本也照实记（样本不追加、账本不播种）。
AlertCheckResult runAlertCheck({
  required AlertPrefs prefs,
  required AlertState state,
  required ElectricityReading? electricity,
  required NetFeeReading? netFee,
  required List<String>? gradeNames,
  required DateTime now,
}) {
  final notifications = <AlertNotification>[];
  var next = state;

  // ---------- 电费 ----------
  var electricityStatus = '未开启';
  final electricityReading = electricity;
  if (!prefs.electricityEnabled) {
    electricityStatus = '未开启电费预警';
  } else if (electricityReading == null) {
    // 没取到数（网络失败 / 未登录）—— **不许假装「没问题」**，样本也不追加。
    electricityStatus = '本次没取到电费（网络失败或未登录），下一趟再试';
  } else {
    final verdict = evaluateElectricityAlert(
      reading: electricityReading,
      prefs: prefs,
      samples: state.electricitySamples,
      now: now,
      alerted: state.electricityAlerted,
    );
    electricityStatus = verdict.statusText;

    // 样本只在**真读到数字**时追加（读不到就记 0 会把日均彻底带偏）。
    final samples = _appendSample(
      state.electricitySamples,
      electricityReading.balance,
      now,
    );
    var alerted = state.electricityAlerted;
    if (alerted && verdict.rearm) {
      alerted = false;
    } else if (!alerted && verdict.shouldAlert) {
      final text = electricityAlertText(
        verdict: verdict,
        prefs: prefs,
        unit: electricityReading.unit,
      );
      notifications.add(
        AlertNotification(
          id: alertElectricityNotifyId,
          title: text.title,
          body: text.body,
        ),
      );
      alerted = true;
    }
    next = next.copyWith(
      electricitySamples: samples,
      electricityAlerted: alerted,
    );
  }

  // ---------- 网费 ----------
  var netFeeStatus = '未开启';
  if (!prefs.netFeeEnabled) {
    netFeeStatus = '未开启网费预警';
  } else {
    final verdict = evaluateNetFeeAlert(
      reading: netFee,
      prefs: prefs,
      now: now,
      alertedFor: state.netFeeAlertedFor,
    );
    netFeeStatus = verdict.statusText;
    if (verdict.shouldAlert) {
      final text = netFeeAlertText(verdict: verdict, prefs: prefs);
      notifications.add(
        AlertNotification(
          id: alertNetFeeNotifyId,
          title: text.title,
          body: text.body,
        ),
      );
      next = next.copyWith(
        netFeeAlertedFor: alertDateKey(verdict.expiry.expireAt),
      );
    }
  }

  // ---------- 出成绩了 ----------
  var gradeStatus = '未开启';
  if (!prefs.gradeEnabled) {
    gradeStatus = '未开启成绩通知';
  } else if (gradeNames == null) {
    gradeStatus = '本次没取到成绩（会话过期或网络失败），下一趟再试';
  } else {
    final plan = gradeAlertPlan(currentNames: gradeNames, state: state);
    next = gradeAlertApplyPlan(next, plan);
    if (plan.firstRun) {
      gradeStatus = '首次检查只记账（不补推历史成绩）· 已记 ${plan.names.length} 门';
    } else if (plan.total == 0) {
      gradeStatus = '本次没有新增 / 撤回';
    } else {
      final parts = <String>[
        if (plan.added.isNotEmpty) '新增 ${plan.added.length} 门',
        if (plan.removed.isNotEmpty) '撤回 ${plan.removed.length} 门',
      ];
      gradeStatus = parts.join(' · ');
      for (final n in gradeAlertNotifications(plan)) {
        notifications.add(
          AlertNotification(id: n.id, title: n.title, body: n.body),
        );
      }
    }
  }

  final summary = notifications.isEmpty
      ? '检查完成，本次没有需要提醒的'
      : '本次推送 ${notifications.length} 条提醒';
  return AlertCheckResult(
    state: next.copyWith(
      lastCheckAt: now,
      lastResult: summary,
      electricityStatus: electricityStatus,
      netFeeStatus: netFeeStatus,
      gradeStatus: gradeStatus,
    ),
    notifications: notifications,
    electricityStatus: electricityStatus,
    netFeeStatus: netFeeStatus,
    gradeStatus: gradeStatus,
  );
}

/// 这一趟该不该真的检查（防抖）。
///
/// 留 20% 余量（与 §46 同口径）：定时器与「立即检查一次」可能挨得很近，
/// 不该因此连跑两趟。
bool alertsDue({
  required AlertState state,
  required DateTime now,
  required Duration interval,
}) {
  final last = state.lastCheckAt;
  if (last == null) return true;
  return now.difference(last) >= interval * 0.8;
}

/// 追加一个余量样本（**只在读到数字时**）、按时间排序、修剪旧样本并截断到上限。
List<ElectricitySample> _appendSample(
  List<ElectricitySample> samples,
  double? balance,
  DateTime now,
) {
  if (balance == null || !balance.isFinite) return samples;
  final list = [...samples, ElectricitySample(at: now, balance: balance)]
    ..sort((a, b) => a.at.compareTo(b.at));
  final cutoff = now.subtract(alertElectricityRetention);
  final kept = [
    for (final s in list)
      if (!s.at.isBefore(cutoff)) s,
  ];
  return kept.length > alertElectricityMaxSamples
      ? kept.sublist(kept.length - alertElectricityMaxSamples)
      : kept;
}
