/// 一次「通知与预警」检查的**纯编排**（不碰网络、不碰存储、不碰平台）。
///
/// 两个平台共用这一份：
/// - Android：后台小组件那趟（`WidgetRefreshJobService`，16 分钟周期）里取好数
///   （电费余额 / 网费账号 / 成绩课程 + 分数 / 排名 / 体测 / 志愿时长）后调它；
/// - Windows 桌面：主 isolate 的定时器（`AlertsDesktopRuntime`）取好数后调它。
///
/// 输出 = ① 新的账本；② 要投递的通知清单；③ 每类各一条状态行（设置页显示）。
/// 投递与持久化都由调用方做（Android 走原生 SharedPreferences + 原生通知，
/// 桌面走 Hive + 托盘气泡）—— **领域口径只有这一份**。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/volunteer_alert.dart';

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

  /// 点它跳到哪一页（**唯一实现** = [alertRouteOf]，别在这里另判一套）。
  String get route => alertRouteOf(id);

  @override
  String toString() => 'AlertNotification($id, $title)';
}

/// 设置页的预警分项；名称也是 CLI 状态字段的键。
enum AlertCheckKind { electricity, netFee, grade, gradeScore, rank, tice, volunteer }

/// 一次检查的结果。
class AlertCheckResult {
  const AlertCheckResult({
    required this.state,
    required this.notifications,
    required this.unavailableReadings,
    required this.electricityStatus,
    required this.netFeeStatus,
    required this.gradeStatus,
    required this.gradeScoreStatus,
    required this.rankStatus,
    required this.ticeStatus,
    required this.volunteerStatus,
  });

  /// 更新后的账本（调用方负责落盘）。
  final AlertState state;

  /// 本次要投递的通知（顺序 = 电费 → 网费 → 成绩 → 分数 → 排名 → 体测 → 志愿）。
  final List<AlertNotification> notifications;

  /// 已启用但本轮没有取到判定所需读数的分项；不含明确的业务空态。
  final List<AlertCheckKind> unavailableReadings;

  /// 电费那一行的状态文案（**如实说**：未绑定 / 数据不足 / 已提醒…）。
  final String electricityStatus;

  /// 网费那一行的状态文案。
  final String netFeeStatus;

  /// 成绩（出成绩了）那一行的状态文案。
  final String gradeStatus;

  /// 成绩分数更新那一行的状态文案。
  final String gradeScoreStatus;

  /// 排名那一行的状态文案。
  final String rankStatus;

  /// 体测那一行的状态文案。
  final String ticeStatus;

  /// 志愿时长那一行的状态文案。
  final String volunteerStatus;

  /// 状态行的一句话汇总（落进账本的 `lastResult`）。
  String get summary {
    if (notifications.isEmpty) return '检查完成，本次没有需要提醒的';
    return '本次推送 ${notifications.length} 条提醒';
  }
}

/// 跑一趟检查。
///
/// [electricity] / [netFee] / [gradeNames] / [gradeScores] / [rank] / [tice] /
/// [volunteerHours] 为 `null` 表示**这一类没取到数**（未配置 / 网络失败 / 未登录）
/// —— 那种情况下**不许假装「没问题」**：状态行照实说，账本也照实记
/// （样本不追加、账本不播种）。
AlertCheckResult runAlertCheck({
  required AlertPrefs prefs,
  required AlertState state,
  required ElectricityReading? electricity,
  required NetFeeReading? netFee,
  required List<String>? gradeNames,
  Map<String, String>? gradeScores,
  WeightedRankReading? rank,
  TiceReading? tice,
  double? volunteerHours,
  required DateTime now,
}) {
  final notifications = <AlertNotification>[];
  final unavailableReadings = <AlertCheckKind>[];
  var next = state;

  // ---------- 电费 ----------
  var electricityStatus = '未开启';
  final electricityReading = electricity;
  if (!prefs.electricityEnabled) {
    electricityStatus = '未开启电费预警';
  } else if (electricityReading == null) {
    // 没取到数（网络失败 / 未登录）—— **不许假装「没问题」**，样本也不追加。
    unavailableReadings.add(AlertCheckKind.electricity);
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
    if (!verdict.hasExpiry && !verdict.stopped) {
      unavailableReadings.add(AlertCheckKind.netFee);
    }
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
    unavailableReadings.add(AlertCheckKind.grade);
    gradeStatus = '本次没取到成绩（会话过期或网络失败），下一趟再试';
  } else {
    final plan = gradeAlertPlan(currentNames: gradeNames, state: next);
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

  // ---------- 成绩分数更新（已出成绩的课，分数变了） ----------
  var gradeScoreStatus = '未开启';
  if (!prefs.gradeScoreEnabled) {
    gradeScoreStatus = '未开启成绩分数更新';
  } else if (gradeScores == null) {
    unavailableReadings.add(AlertCheckKind.gradeScore);
    gradeScoreStatus = '本次没取到成绩（会话过期或网络失败），下一趟再试';
  } else {
    final plan = gradeScoreAlertPlan(current: gradeScores, state: next);
    next = gradeScoreAlertApplyPlan(next, plan);
    if (plan.firstRun) {
      gradeScoreStatus =
          '首次检查只记账（不补推历史分数）· 已记 ${plan.scores.length} 门';
    } else if (plan.total == 0) {
      gradeScoreStatus = '本次没有课程分数变化';
    } else {
      gradeScoreStatus = '${plan.total} 门课程分数变了';
      for (final n in gradeScoreAlertNotifications(plan)) {
        notifications.add(
          AlertNotification(id: n.id, title: n.title, body: n.body),
        );
      }
    }
  }

  // ---------- 排名更新（加权成绩的班级 / 专业 / 年级） ----------
  var rankStatus = '未开启';
  final rankReading = rank;
  if (!prefs.rankEnabled) {
    rankStatus = '未开启排名更新';
  } else if (rankReading == null) {
    unavailableReadings.add(AlertCheckKind.rank);
    rankStatus = '本次没取到排名（会话过期或网络失败），下一趟再试';
  } else if (rankReading.isEmpty) {
    // 三档都是 0：教务还没给（通常成绩还没出）—— 照实说，不当成「名次变了」。
    rankStatus = '教务还没给出排名（成绩未出），本次只记账';
    next = next.copyWith(rankSeeded: true);
  } else {
    final plan = rankAlertPlan(current: rankReading, state: next);
    next = rankAlertApplyPlan(next, plan);
    if (plan.firstRun) {
      rankStatus =
          '首次检查只记账（班级 ${rankReading.classRank} / 专业 '
          '${rankReading.majorRank} / 年级 ${rankReading.gradeRank}）';
    } else if (plan.total == 0) {
      rankStatus =
          '本次名次没变（班级 ${rankReading.classRank} / 专业 '
          '${rankReading.majorRank} / 年级 ${rankReading.gradeRank}）';
    } else {
      rankStatus = plan.changes.map(rankChangeText).join(' · ');
      final text = rankAlertText(plan);
      notifications.add(
        AlertNotification(
          id: alertRankNotifyId,
          title: text.title,
          body: text.body,
        ),
      );
    }
  }

  // ---------- 体测成绩更新（学年总评） ----------
  var ticeStatus = '未开启';
  final ticeReading = tice;
  if (!prefs.ticeEnabled) {
    ticeStatus = '未开启体测成绩更新';
  } else if (ticeReading == null) {
    unavailableReadings.add(AlertCheckKind.tice);
    ticeStatus = '本次没取到体测成绩（网络失败），下一趟再试';
  } else if (ticeReading.isNotice) {
    // 服务端只在查询时段提供成绩（用户 2026-11-09 拍板为 9:00–21:00）：
    // 时段外**只写状态行，账本一个字节都不动** —— 把「没查到」当成「没变化」是错的。
    unavailableReadings.add(AlertCheckKind.tice);
    ticeStatus = '体测服务本次不提供查询：${ticeReading.message}（本次不判定）';
  } else if (ticeReading.kind == TiceReadingKind.noRecord) {
    final why = ticeReading.message.trim();
    ticeStatus = why.isEmpty ? '体测暂无成绩记录' : '体测：$why';
  } else {
    final plan = ticeAlertPlan(years: ticeReading.years, state: next);
    next = ticeAlertApplyPlan(next, plan);
    final scored = ticeReading.scoredYears.length;
    if (plan.firstRun) {
      ticeStatus = '首次检查只记账（不补推历史体测成绩）· 已记 $scored 个学年';
    } else if (plan.total == 0) {
      ticeStatus = '本次没有体测成绩变化（$scored 个学年）';
    } else {
      ticeStatus = plan.changes.map(ticeChangeText).join(' · ');
      final text = ticeAlertText(plan);
      notifications.add(
        AlertNotification(
          id: alertTiceNotifyId,
          title: text.title,
          body: text.body,
        ),
      );
    }
  }

  // ---------- 志愿时长更新（累计认定） ----------
  var volunteerStatus = '未开启';
  final volunteerReading = volunteerHours;
  if (!prefs.volunteerEnabled) {
    volunteerStatus = '未开启志愿时长更新';
  } else if (volunteerReading == null) {
    unavailableReadings.add(AlertCheckKind.volunteer);
    volunteerStatus = '本次没取到志愿时长（会话过期或网络失败），下一趟再试';
  } else {
    final plan = volunteerAlertPlan(
      currentHours: volunteerReading,
      state: next,
    );
    next = volunteerAlertApplyPlan(next, plan);
    final total = volunteerHoursText(plan.to);
    if (plan.firstRun) {
      volunteerStatus = '首次检查只记账（不补推历史变化）· 当前累计 $total 小时';
    } else if (!plan.changed) {
      volunteerStatus = '本次没有变化（累计 $total 小时）';
    } else {
      final text = volunteerAlertText(plan);
      volunteerStatus = text.body;
      notifications.add(
        AlertNotification(
          id: alertVolunteerNotifyId,
          title: text.title,
          body: text.body,
        ),
      );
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
      gradeScoreStatus: gradeScoreStatus,
      rankStatus: rankStatus,
      ticeStatus: ticeStatus,
      volunteerStatus: volunteerStatus,
    ),
    notifications: notifications,
    unavailableReadings: List.unmodifiable(unavailableReadings),
    electricityStatus: electricityStatus,
    netFeeStatus: netFeeStatus,
    gradeStatus: gradeStatus,
    gradeScoreStatus: gradeScoreStatus,
    rankStatus: rankStatus,
    ticeStatus: ticeStatus,
    volunteerStatus: volunteerStatus,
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
