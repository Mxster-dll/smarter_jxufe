/// 「志愿时长更新」的纯领域口径（累计认定时长）。
///
/// 用户 2026-11-09 拍板（本次追加）：
/// - 判据 = **累计认定时长的总量**变化（不依赖活动日期：日期要靠《认定登记表》
///   Word 原件补齐，取不到时「本学年」口径会变成「—」，拿它当判据会误报）；
/// - 取数 = 综合管理平台「学生活动时长统计」列表的 `recognizedHours` 求和
///   （与首页仪表盘「志愿时长」卡同一份口径，只是不做学年归集）；
/// - 仍是**首轮只记账、不推**。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';

/// 这一趟的比对结果。
class VolunteerAlertPlan {
  const VolunteerAlertPlan({
    required this.firstRun,
    required this.changed,
    required this.from,
    required this.to,
  });

  final bool firstRun;

  /// 总量是不是真的变了（首轮恒为 false）。
  final bool changed;

  /// 上一次的总量（首轮为 null）。
  final double? from;

  /// 这一次的总量。
  final double to;
}

/// 阈值：小于它就当没变（服务端偶尔给 `24` / `24.0` 这类同值不同写法）。
const double volunteerAlertEpsilon = 0.05;

/// 比对当前总量与账本。
VolunteerAlertPlan volunteerAlertPlan({
  required double currentHours,
  required AlertState state,
}) {
  if (!state.volunteerSeeded) {
    return VolunteerAlertPlan(
      firstRun: true,
      changed: false,
      from: null,
      to: currentHours,
    );
  }
  final previous = state.volunteerTotal;
  final changed =
      previous == null || (currentHours - previous).abs() >= volunteerAlertEpsilon;
  return VolunteerAlertPlan(
    firstRun: false,
    changed: changed,
    from: previous,
    to: currentHours,
  );
}

/// 通知标题 / 正文。
({String title, String body}) volunteerAlertText(VolunteerAlertPlan plan) {
  final to = volunteerHoursText(plan.to);
  final from = plan.from;
  if (from == null) return (title: '志愿时长更新', body: '累计认定 $to 小时');
  final delta = plan.to - from;
  final sign = delta >= 0 ? '+' : '-';
  return (
    title: '志愿时长更新',
    body:
        '累计认定 ${volunteerHoursText(from)} 小时 → $to 小时'
        '（$sign${volunteerHoursText(delta.abs())} 小时）',
  );
}

/// 小时显示：整数不带小数点（24 而不是 24.0），一位小数照旧（23.5）。
String volunteerHoursText(double hours) {
  if (!hours.isFinite) return '—';
  final rounded = double.parse(hours.toStringAsFixed(1));
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toStringAsFixed(1);
}

/// 把比对结果写回账本。
AlertState volunteerAlertApplyPlan(
  AlertState state,
  VolunteerAlertPlan plan,
) => state.copyWith(volunteerTotal: plan.to, volunteerSeeded: true);
