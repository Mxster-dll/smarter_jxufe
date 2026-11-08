/// 「加权成绩排名」更新的纯领域口径（班级 / 专业 / 年级三档名次）。
///
/// 用户 2026-11-09 拍板（本次追加）：
/// - 取的是**教务的加权成绩排名**（`weighted` / 首页成绩卡右上角那三个数字）；
///   **不是**综测那套「五育班级排名」（那是用户手填的，没有自动源，做不了）；
/// - ⚠ **与自己的分数解耦**：用户的分数可以一个字都没变，但**别人的成绩变了**
///   排名就会动 —— 所以判据只能是「上一次看到的三个名次 vs 这一次」，
///   不能挂在「出成绩了 / 分数变了」的触发条件下面；
/// - 同样是**首轮只记账、不推**（一装 App 就把三个名次推一遍没意义）。
///
/// `0` = 教务没给该维度的名次（`gradeRankText` 也把 ≤ 0 写成 `—`）：
/// 「0 → 3」按「上榜了」说，「3 → 0」按「退出榜单」说，**不当成数字变小**。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';

/// 三档排名的读数（`0` = 该维度没上榜）。
class WeightedRankReading {
  const WeightedRankReading({
    required this.classRank,
    required this.majorRank,
    required this.gradeRank,
  });

  final int classRank;
  final int majorRank;
  final int gradeRank;

  /// 三档全 0 = 教务一条都没给（大概率是成绩还没出）。
  bool get isEmpty => classRank <= 0 && majorRank <= 0 && gradeRank <= 0;

  @override
  String toString() =>
      'WeightedRankReading(班级=$classRank, 专业=$majorRank, 年级=$gradeRank)';
}

/// 一档名次的变化。
class RankChange {
  const RankChange({
    required this.label,
    required this.from,
    required this.to,
  });

  /// 「班级」/「专业」/「年级」。
  final String label;

  /// 上一次的名次（≤ 0 = 未上榜）。
  final int from;

  /// 这一次的名次（≤ 0 = 未上榜）。
  final int to;
}

/// 这一趟的比对结果。
class RankAlertPlan {
  const RankAlertPlan({
    required this.changes,
    required this.firstRun,
    required this.reading,
  });

  /// 变了的维度（**首轮恒为空**）。
  final List<RankChange> changes;

  final bool firstRun;

  /// 更新后的账本读数。
  final WeightedRankReading reading;

  int get total => changes.length;
}

/// 比对三档名次与账本。
RankAlertPlan rankAlertPlan({
  required WeightedRankReading current,
  required AlertState state,
}) {
  if (!state.rankSeeded) {
    return RankAlertPlan(changes: const [], firstRun: true, reading: current);
  }
  final changes = <RankChange>[
    for (final (label, from, to) in [
      ('班级', state.rankClass, current.classRank),
      ('专业', state.rankMajor, current.majorRank),
      ('年级', state.rankGrade, current.gradeRank),
    ])
      if (from != to) RankChange(label: label, from: from, to: to),
  ];
  return RankAlertPlan(
    changes: changes,
    firstRun: false,
    reading: current,
  );
}

/// 单档名次变化的文案。
String rankChangeText(RankChange change) {
  final label = change.label;
  if (change.from <= 0 && change.to > 0) return '$label 第 ${change.to} 名（此前未上榜）';
  if (change.to <= 0) return '$label 退出榜单（原第 ${change.from} 名）';
  return '$label ${change.from} → ${change.to} 名';
}

/// 通知标题 / 正文（正文把三档变化并成一句）。
({String title, String body}) rankAlertText(RankAlertPlan plan) => (
  title: '排名更新',
  body: plan.changes.map(rankChangeText).join(' · '),
);

/// 把比对结果写回账本。
AlertState rankAlertApplyPlan(AlertState state, RankAlertPlan plan) =>
    state.copyWith(
      rankClass: plan.reading.classRank,
      rankMajor: plan.reading.majorRank,
      rankGrade: plan.reading.gradeRank,
      rankSeeded: true,
    );
