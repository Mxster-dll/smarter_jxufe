/// 成绩变更的**呈现契约**（文案 + 通知 id）—— 全仓唯一实现。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑦ 的 7.3）：
/// 从前 `NotificationService.showGradeChanges` 是**四处定义、零调用**的死代码，
/// 而成绩页自己拼了第二份（`_showChangesSnackBar`）—— 现在**接上线并收口**，
/// 文案与通知 id 都只有这一处。
///
/// ⚠ **为什么住在 `lib/shared/` 而不是某个 feature**：用它的有三类互不相干的人 ——
/// ① `lib/shared/services/*_notification_service.dart`（App 内系统通知）；
/// ② `features/ims/grades`（成绩页的即时反馈）；③ `features/alerts`（后台预警）。
/// 文案若住 `alerts`，成绩页就要反过来 import `alerts`，而 `alerts` 又要 import
/// `ims` 的会话与成绩数据源 —— 一条 feature 双向依赖环（`test/core_conventions_test.dart`
/// 的棘轮钉着）。住 `shared/domain` 则三方都只往下依赖。
library;

/// 逐条成绩变更（课程名是**稳定键**：通知 id 由它算，同 id 原地更新）。
class GradeChangeLine {
  const GradeChangeLine({
    required this.courseName,
    required this.text,
    required this.removed,
  });

  final String courseName;

  /// 「`<课程名>` 出成绩了」/「`<课程名>` 成绩已撤回」。
  final String text;

  /// 是不是撤回（false = 新出成绩）。
  final bool removed;
}

/// 成绩变更的文案（标题 + 逐条）。
class GradeChangeText {
  const GradeChangeText({required this.title, required this.entries});

  /// 通知标题（SnackBar 不用它）。
  final String title;

  /// 逐条文案（带**课程名**：通知 id 就按它算，同一门课永远同一个 id）。
  final List<GradeChangeLine> entries;

  /// 逐条文案的纯文本（SnackBar 与汇总通知用）。
  List<String> get lines => [for (final e in entries) e.text];

  bool get isEmpty => entries.isEmpty;

  /// 合并成一句（SnackBar / 汇总通知正文）。
  String get summary => lines.join('；');

  @override
  String toString() => 'GradeChangeText($title / $summary)';
}

/// **唯一**的成绩变更文案实现。
///
/// 空白课程名直接丢掉（否则会弹一条「 出成绩了」）。
GradeChangeText gradeChangeText({
  required List<String> addedNames,
  required List<String> removedNames,
}) {
  return GradeChangeText(
    title: '成绩更新',
    entries: [
      for (final name in addedNames)
        if (name.trim().isNotEmpty)
          GradeChangeLine(
            courseName: name.trim(),
            text: '${name.trim()} 出成绩了',
            removed: false,
          ),
      for (final name in removedNames)
        if (name.trim().isNotEmpty)
          GradeChangeLine(
            courseName: name.trim(),
            text: '${name.trim()} 成绩已撤回',
            removed: true,
          ),
    ],
  );
}

/// 成绩变更通知 id 的区间起点（**全仓台账见 `docs/agents/51-四类通知与预警.md` §51.8**）。
///
/// 已占用：`8801` 实况窗 / `8802`·`8803` 小组件刷新 job / `8810`·`8811` 学习通轮询 job /
/// `920000+` 截止提醒 / `940000+` 课前提醒 / `960000..999999` 学习通消息推送 /
/// `970000`·`970001`·`970002` 电费·网费·测试通知。本段用 `972000..975999`。
const int gradeAlertNotifyIdBase = 972000;

/// 单门通知 id 的取值个数。
const int gradeAlertNotifyIdSpan = 4000;

/// 汇总通知的固定 id（区间之后一格）。
const int gradeAlertOverflowNotifyId =
    gradeAlertNotifyIdBase + gradeAlertNotifyIdSpan;

/// 单门课程的通知 id。
///
/// 用自己实现的 FNV-1a 而不是 `String.hashCode`：后者只保证**同一次运行内**一致，
/// 跨进程 / 跨版本可能变 —— 而通知 id 要用来「同一门课重复提醒时原地更新」。
/// （与 §46 的 `chaoxingNoticePushNotifyId` 同一算法、不同区间。）
int gradeAlertNotifyId(String courseName) {
  const int offset = 0x811c9dc5;
  const int prime = 0x01000193;
  var hash = offset;
  for (final unit in courseName.codeUnits) {
    hash = (hash ^ unit) * prime & 0xFFFFFFFF;
  }
  return gradeAlertNotifyIdBase + (hash % gradeAlertNotifyIdSpan);
}
