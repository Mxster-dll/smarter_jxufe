/// 「成绩**分数**更新」的纯领域口径 —— 与「出成绩了」（课程集合的差）互补。
///
/// 用户 2026-11-09 拍板（本次追加）：
/// - 现有的「出成绩了」判据是**课程名集合的差**，课程没变、分数变了（成绩更正 /
///   重修刷分转正 / 老师改分）是**不会响**的；
/// - 所以要另加一条：**已出成绩的课程分数变了也推**；
/// - 通知 id 仍按课程名算（[gradeAlertNotifyId]）→ 同一门课的「出成绩了」与
///   「分数变了」落在**同一条通知**上原地更新，不刷屏；
/// - 同样是**首轮只记账、不推历史**（与「出成绩了」同口径）。
///
/// ⚠ 判据边界（写清楚，免得下一个人改出双重提醒）：
/// - **账本里没有这门课** → 不在这里推（那是「出成绩了」的活）；
/// - 账本里有、且 `'' → 85`（此前未出分）→ **这里推**（课程早就列出来了，只是分没录）；
/// - 账本里有、`85 → ''`（分数被撤下）→ **这里也推**（与「课程被撤回」不同：
///   课程还在，只是分没了）。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/shared/domain/grade_change_text.dart'
    show gradeAlertNotifyId;

/// 一次成绩取数拿到的**两份**东西（同一次 HTML 解析，别为分数再拉一遍）。
class GradeSnapshot {
  const GradeSnapshot({required this.names, required this.scores});

  /// 当前课程名集合（「出成绩了」的判据）。
  final List<String> names;

  /// 课程名 → 分数文本（**含空串**：空 = 这门课还没录分）。
  final Map<String, String> scores;

  static const GradeSnapshot empty = GradeSnapshot(names: [], scores: {});
}

/// 一门课的分数变化。
class GradeScoreChange {
  const GradeScoreChange({
    required this.courseName,
    required this.from,
    required this.to,
  });

  final String courseName;

  /// 上一次看到的分数（`''` = 此前没录分）。
  final String from;

  /// 这一次的分数（`''` = 分数被撤下）。
  final String to;
}

/// 这一趟的比对结果。
class GradeScorePlan {
  const GradeScorePlan({
    required this.changes,
    required this.firstRun,
    required this.scores,
  });

  /// 分数变了的课程（**首轮恒为空**）。
  final List<GradeScoreChange> changes;

  /// 这一趟是不是首轮播种（账本此前没播种过）。
  final bool firstRun;

  /// 更新后的账本 = 当前「课程名 → 分数」。
  final Map<String, String> scores;

  int get total => changes.length;
}

/// 比对「当前分数表」与账本。
///
/// 账本语义 = **上一次看到的分数表**（不是并集）：课程被撤回就整条消失，
/// 它再出现时由「出成绩了」负责（那边按课程名判）。
GradeScorePlan gradeScoreAlertPlan({
  required Map<String, String> current,
  required AlertState state,
}) {
  final normalized = <String, String>{};
  for (final entry in current.entries) {
    final name = entry.key.trim();
    if (name.isEmpty) continue;
    // 空分数也记进账本（`'' → 85` 才是「分数出来了」的判据）。
    normalized[name] = entry.value.trim();
    if (normalized.length >= gradeAlertNamesMax) break;
  }

  if (!state.gradeScoreSeeded) {
    return GradeScorePlan(
      changes: const [],
      firstRun: true,
      scores: normalized,
    );
  }

  final previous = state.gradeScores;
  final changes = <GradeScoreChange>[];
  for (final entry in normalized.entries) {
    final name = entry.key;
    // 账本里没有它 → 新课程，「出成绩了」管，这里不重复推。
    if (!previous.containsKey(name)) continue;
    final from = previous[name]!.trim();
    final to = entry.value;
    if (from == to) continue;
    changes.add(GradeScoreChange(courseName: name, from: from, to: to));
  }
  changes.sort((a, b) => a.courseName.compareTo(b.courseName));
  return GradeScorePlan(
    changes: changes,
    firstRun: false,
    scores: normalized,
  );
}

/// 一条要投递的通知。
class GradeScoreNotification {
  const GradeScoreNotification({
    required this.id,
    required this.title,
    required this.body,
  });

  final int id;
  final String title;
  final String body;
}

/// 单条分数变化的文案（唯一实现：通知与（将来）页面都该用它）。
String gradeScoreChangeText(GradeScoreChange change) {
  final name = change.courseName;
  if (change.from.isEmpty) return '$name 出分了：${change.to}';
  if (change.to.isEmpty) return '$name 成绩被撤下（原 ${change.from}）';
  return '$name 成绩更新：${change.from} → ${change.to}';
}

/// 一次太多门时的汇总文案（照「出成绩了」的单发上限口径）。
({String title, String body}) gradeScoreOverflowText(int count) => (
  title: '成绩更新（还有 $count 门）',
  body: '还有 $count 门课程的成绩变了，打开成绩页看全部。',
);

/// 把比对结果翻成通知清单（首轮 / 无变化 → 空表）。
///
/// 单发上限 [gradeAlertMaxPerRun]：超出部分并成一条汇总
/// （[gradeScoreOverflowNotifyId]），免得一次铺满通知栏。
List<GradeScoreNotification> gradeScoreAlertNotifications(
  GradeScorePlan plan,
) {
  if (plan.total == 0) return const [];
  final head = plan.changes.take(gradeAlertMaxPerRun).toList();
  final out = <GradeScoreNotification>[
    for (final change in head)
      GradeScoreNotification(
        id: gradeAlertNotifyId(change.courseName),
        title: '成绩更新',
        body: gradeScoreChangeText(change),
      ),
  ];
  final overflow = plan.changes.length - head.length;
  if (overflow > 0) {
    final extra = gradeScoreOverflowText(overflow);
    out.add(
      GradeScoreNotification(
        id: gradeScoreOverflowNotifyId,
        title: extra.title,
        body: extra.body,
      ),
    );
  }
  return out;
}

/// 把比对结果写回账本。
AlertState gradeScoreAlertApplyPlan(AlertState state, GradeScorePlan plan) =>
    state.copyWith(gradeScores: plan.scores, gradeScoreSeeded: true);
