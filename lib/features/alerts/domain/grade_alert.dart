/// 「出成绩了」的**纯领域口径**：逐门比对 + 通知清单。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑦ 的 7.3）：
/// - **首轮只播种、不推**（同 §46 口径）：一装 App 就把历史几十门成绩全推一遍
///   是最糟的体验；
/// - 之后**只推新增**；**撤回也推**，但同一个通知 id **原地更新**、不刷屏；
/// - 判据必须是**课程集合的差**（`newCourseNames` 就是干这个的），不是分数差
///   —— 加权分变化可能是重修刷分 / 成绩更正 / 撤回，不一定是「新出了一门」；
/// - 换账号重置账本（`alertStateForAccount`）。
///
/// ⚠ **文案与通知 id 的唯一实现在 `lib/shared/domain/grade_change_text.dart`**
/// （成绩页与 `NotificationService` 也用它）—— 本文件只做「比哪几门、发几条」。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/shared/domain/grade_change_text.dart';

/// 转发别名：文案 / 通知 id 的真身在 `shared/domain/grade_change_text.dart`
/// （住在那里是为了不造出 feature 双向依赖环，见那个文件的注释）。
export 'package:smarter_jxufe/shared/domain/grade_change_text.dart';

/// 这一趟要推哪几门（拿当前课程集合与账本比）。
class GradeAlertPlan {
  const GradeAlertPlan({
    required this.added,
    required this.removed,
    required this.firstRun,
    required this.names,
  });

  /// 新出成绩的课程名（**首轮恒为空**）。
  final List<String> added;

  /// 被撤回的课程名（**首轮恒为空**）。
  final List<String> removed;

  /// 这一趟是不是「首轮播种」（账本此前没有播种过）。
  final bool firstRun;

  /// 更新后的账本 = 当前课程集合。
  final List<String> names;

  int get total => added.length + removed.length;
}

/// 逐门比对。
///
/// 账本语义 = **上一次看到的课程集合**（不是并集）：撤回一门课就把它从账本里去掉，
/// 它**再出现**时才算「新出成绩」（并集会让重修刷分那次静默吞掉）。
GradeAlertPlan gradeAlertPlan({
  required Iterable<String> currentNames,
  required AlertState state,
}) {
  final current = <String>[
    for (final name in currentNames)
      if (name.trim().isNotEmpty) name.trim(),
  ];
  // 去重且保持稳定顺序（同一门课重复出现不该算两门）。
  final ordered = <String>[];
  for (final name in current) {
    if (!ordered.contains(name)) ordered.add(name);
  }
  final capped = ordered.length > gradeAlertNamesMax
      ? ordered.sublist(0, gradeAlertNamesMax)
      : ordered;

  if (!state.gradeSeeded) {
    return GradeAlertPlan(
      added: const [],
      removed: const [],
      firstRun: true,
      names: capped,
    );
  }

  final previous = state.gradeNames.toSet();
  final now = capped.toSet();
  return GradeAlertPlan(
    added: [
      for (final name in capped)
        if (!previous.contains(name)) name,
    ]..sort(),
    removed: [
      for (final name in state.gradeNames)
        if (!now.contains(name)) name,
    ]..sort(),
    firstRun: false,
    names: capped,
  );
}

/// 一次成绩检查要发的通知（调用方负责投递）。
class GradeAlertNotification {
  const GradeAlertNotification({
    required this.id,
    required this.title,
    required this.body,
  });

  final int id;
  final String title;
  final String body;
}

/// 成绩汇总文案（一次新增过多门时并成一条，照 §46 的单发上限口径）。
({String title, String body}) gradeAlertOverflowText(int count) => (
  title: '成绩更新（还有 $count 门）',
  body: '还有 $count 门课程的成绩变了，打开成绩页看全部。',
);

/// 把一次比对结果翻成通知清单（首轮 / 无变更 → 空表）。
///
/// - **通知 id 按「课程名」算**（[gradeAlertNotifyId]）：同一门课不管是「出成绩了」
///   还是「成绩已撤回」，都落在**同一条通知**上原地更新 —— 这就是 ⑦ 说的
///   「撤回也推但不刷屏」（id 按整条文案算的话，新增与撤回会变成两条）。
/// - 单发上限 [gradeAlertMaxPerRun]：超出部分并成一条汇总
///   （[gradeAlertOverflowNotifyId]），免得一次铺满通知栏。
List<GradeAlertNotification> gradeAlertNotifications(GradeAlertPlan plan) {
  if (plan.total == 0) return const [];
  final text = gradeChangeText(
    addedNames: plan.added,
    removedNames: plan.removed,
  );
  final head = text.entries.take(gradeAlertMaxPerRun).toList();
  final out = <GradeAlertNotification>[
    for (final entry in head)
      GradeAlertNotification(
        id: gradeAlertNotifyId(entry.courseName),
        title: text.title,
        body: entry.text,
      ),
  ];
  final overflow = text.entries.length - head.length;
  if (overflow > 0) {
    final extra = gradeAlertOverflowText(overflow);
    out.add(
      GradeAlertNotification(
        id: gradeAlertOverflowNotifyId,
        title: extra.title,
        body: extra.body,
      ),
    );
  }
  return out;
}

/// 把 [GradeAlertPlan] 写回账本。
///
/// ⚠ 成绩通知**不需要额外的冷却 / 已推记录**：账本本身就是课程集合，
/// 同一门课不会重复进 [GradeAlertPlan.added]；撤回那门课会从账本里去掉，
/// 它再出现时才算新出成绩（这正是我们要的行为）。
AlertState gradeAlertApplyPlan(AlertState state, GradeAlertPlan plan) =>
    state.copyWith(gradeNames: plan.names, gradeSeeded: true);
