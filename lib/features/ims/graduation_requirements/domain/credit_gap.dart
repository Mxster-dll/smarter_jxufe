/// 毕业学分的**缺口口径** —— 选课页与毕业学分页的**唯一实现**。
///
/// 由来（用户 2026-10-11 拍板，见 `docs/待办细化-2026-10-11.md` ①）：
/// 选课页要在顶部出「本次选完还差 X 学分」+ 缺口明细，而毕业学分页早就在逐项算缺口，
/// 可两页之间**一根线都没有**。仓库纪律是「同一件事只允许一个实现」，于是把「缺口」
/// 从页面里提出来：算法仍是 `credit_progress.dart` 的
/// [buildGraduationCreditProgress]（页面里不再重算任何数字），本文件只负责
/// **它上屏的那一层**（合计、明细行、文案），两个页面都只认 [buildCreditGap]。
///
/// 四条硬口径：
/// - **文本唯一出处 = [creditGapText]**：`还差 11 学分` 这句只允许在这里拼一次，
///   两页显示的同一个数字因此**逐字相等**（守卫 `test/selection_credit_gap_test.dart`）。
/// - **算不出就说算不出**：三路依据（培养方案 / 教务要求表 / 实践环节表）任缺一路，
///   [CreditGap.ready] 即为 false，界面必须显示 [CreditGap.missing] 的说明 + 重试，
///   **不许把「没取到」显示成「没有缺口」**（[CreditGap.totalText] /
///   [CreditGap.headlineText] 会自动换成说明，调用方拿不到残缺的数字）。
/// - **选修只报方向与分值**：明细行只装「要求项 + 学分」，[CreditGapLine] 刻意
///   **不带课程清单** —— 可选课程列表里点名「建议选《XX》」是骗人（App 不知道它
///   今年开不开、会不会与已有课表冲突）。唯一允许点名的是**必修课**：它由培养方案
///   直接得出，不会骗人（见 [CreditGap.pendingCompulsory]）。
/// - **不新造色值**：本文件不出颜色，界面取 `StatusPalette` 家族（见选课页的缺口卡）。
library;

import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';

/// 浮点比较容差（学分是 .5 的倍数，1e-6 足够，与 `credit_progress.dart` 同口径）。
const double _eps = 1e-6;

/// 缺口数值 → 上屏文本（**唯一出处**）。
///
/// 两页显示的「还差 X 学分」必须逐字相等，所以这句话只允许在这里拼一次 ——
/// 毕业学分页（`credit_progress_widgets.dart`）与选课页顶部卡都调它。
String creditGapText(double remaining) => '还差 ${creditTextOf(remaining)} 学分';

/// 某一项已修满时的统一说法（缺口明细行与 B 标签共用）。
const String kCreditGapSatisfiedText = '已修满';

/// GUI 和 CLI 共用的逐门课归类说明；认不出的课程不猜测抵扣项。
String selectionCourseCreditTagText(CreditCourseTarget target) {
  switch (target.kind) {
    case CreditTargetKind.unknown:
      return '认不出（既不在本专业培养方案、也不在通识课程库）';
    case CreditTargetKind.noRequirementItem:
      return '认不出顶哪一项要求（${target.reason}）';
    case CreditTargetKind.compulsory:
    case CreditTargetKind.practice:
    case CreditTargetKind.requirementItem:
      final item = '「${target.itemLabel}」';
      if (target.itemSatisfied) {
        return '$item$kCreditGapSatisfiedText，选了不抵扣别项';
      }
      return '顶$item· 该项${creditGapText(target.itemRemaining)}';
  }
}

/// 缺口明细里的一行：必修课 / 教务要求表的某一项选修 / 实践环节。
///
/// ⚠ **刻意不装课程清单**：选修只报「方向 + 缺口分值」（用户 2026-10-11 红线）。
class CreditGapLine {
  /// 要求项原文（必修行 = `必修课`，实践行 = `实践环节`，其余 = 教务表的项目名）。
  final String title;

  /// 教务要求的学分。
  final double required;

  /// 已修到的学分（不截顶）。
  final double earned;

  /// 已选未考（本学期在修）的学分 —— **不冲抵缺口**。
  final double inProgress;

  /// 本项口径有没有被识别（false = 教务要求表里的一项，口径认不出）。
  final bool recognized;

  /// 本项的判定口径说明（一句话，详情弹层用；必修行 / 实践环节行为空）。
  final String rule;

  /// 培养方案里能顶这一项的课程门数 / 学分（通识模块与认不出的项为 0）。
  final int poolCount;
  final double poolCredits;

  const CreditGapLine({
    required this.title,
    required this.required,
    required this.earned,
    this.inProgress = 0,
    this.recognized = true,
    this.rule = '',
    this.poolCount = 0,
    this.poolCredits = 0,
  });

  /// 上屏短名（与可选课程的 B 标签**同一口径**：`2024美育选修2学分` → `美育`）。
  String get label => creditItemLabel(title);

  /// 还差多少学分（已满足为 0）。
  double get remaining {
    final gap = required - earned;
    return gap > _eps ? gap : 0;
  }

  /// 超出要求、且**不能**抵扣其它项的学分。
  double get overflow {
    final over = earned - required;
    return over > _eps ? over : 0;
  }

  bool get satisfied => remaining <= _eps;

  /// 「还差 X 学分」（走唯一出处）。
  String get remainingText => creditGapText(remaining);

  /// 选课缺口明细的解释；未识别时不把占位值展示为已修分数。
  String get detailText => [
    if (rule.isNotEmpty) rule,
    if (poolCount > 0) '可选 $poolCount 门 · 共 ${creditTextOf(poolCredits)} 学分',
    '要求 ${creditTextOf(required)}',
    if (recognized) '已修 ${creditTextOf(earned)}',
    if (recognized && inProgress > 0)
      '另有 ${creditTextOf(inProgress)} 学分已选未考',
  ].join(' · ');

  String get detailStatusText => !recognized
      ? '未识别该项口径'
      : satisfied ? kCreditGapSatisfiedText : remainingText;
}

/// 选课「还没修的必修课」清单的逐课说明。重修时可同时显示在修和挂科。
String selectionPendingCompulsoryDetailText(CompulsoryCourseState course) => [
  if (course.category.isNotEmpty) course.category,
  if (course.code.isNotEmpty) course.code,
  if (course.inProgress) '在修',
  if (course.failed) '挂科${course.score == null ? '' : ' ${course.scoreText} 分'}',
].join(' · ');

/// 整份缺口（**两页共用**）。
class CreditGap {
  /// 必修 + 选修各项 + 实践环节 的「还差」合计（= `grandRemaining`）。
  final double remaining;

  /// 明细行：必修 → 教务要求表各项（按教务原顺序）→ 实践环节。
  final List<CreditGapLine> lines;

  /// 还没修的必修课（含在修 / 挂科）—— **唯一允许点名课程名的清单**。
  final List<CompulsoryCourseState> pendingCompulsory;

  /// 三路依据到了没有。
  final bool curriculumReady;
  final bool requirementsReady;
  final bool practiceReady;

  const CreditGap({
    required this.remaining,
    required this.lines,
    required this.pendingCompulsory,
    required this.curriculumReady,
    required this.requirementsReady,
    required this.practiceReady,
  });

  /// 什么依据都没有（拿不到学籍 / 培养方案 / 要求表时的兜底）。
  static const CreditGap empty = CreditGap(
    remaining: 0,
    lines: [],
    pendingCompulsory: [],
    curriculumReady: false,
    requirementsReady: false,
    practiceReady: false,
  );

  /// 算不算得出来：三路依据齐了才是 true。
  ///
  /// ⚠ 选课页的 B（逐门贴标签）也**挂在这一个闸门上** —— 标签的判定依据正是
  /// 培养方案 + 通识课程库 + 教务要求表，缺一路就不许贴（宁可说「没取到」，
  /// 也不许猜，见 §15.6）。
  bool get ready => curriculumReady && requirementsReady && practiceReady;

  /// 算不出来的原因（逐条上屏；[ready] 为 true 时为空表）。
  List<String> get missing => [
    if (!curriculumReady)
      '本专业培养方案没取到（学籍 / 学院 / 专业任一环缺），必修课与三类专业选修无法统计',
    if (!requirementsReady) '教务「毕业学分要求」表没取到，选修各项无法统计',
    if (!practiceReady) '培养方案实践环节表没取到，军训 / 实习这类环节无法统计',
  ];

  /// 原因拼成一句话（喂 `AppErrorState.error` / `FluentInfoBar.message`）。
  String get missingText => missing.join('；');

  /// 「还差 X 学分」（走唯一出处）。
  String get remainingText => creditGapText(remaining);

  /// 各项都修满了（**只有算得出来时才敢这么说**）。
  bool get satisfied => ready && remaining <= _eps;

  /// 毕业学分页顶部那条合计：算不出就是**缺依据的说明**，绝不显示残缺的数字。
  String get totalText => !ready
      ? missingText
      : (satisfied ? '毕业要求已全部修满' : remainingText);

  /// 选课页 A 卡的主句（用户 2026-10-11 原话的措辞）。
  String get headlineText => !ready
      ? missingText
      : (satisfied ? '毕业要求已全部修满' : '本次选完$remainingText');

  /// 还有缺口的明细行（卡上先列这些）。
  List<CreditGapLine> get gapLines =>
      [for (final l in lines) if (!l.satisfied) l];

  /// 已修满的明细行（卡上折成一句话，不逐行占位）。
  List<CreditGapLine> get satisfiedLines =>
      [for (final l in lines) if (l.satisfied) l];

  /// 还没修的必修课学分之和。
  double get pendingCompulsoryCredits =>
      pendingCompulsory.fold(0.0, (s, c) => s + c.credit);
}

/// 把推算结果折成「缺口」（**唯一实现**：毕业学分页与选课页都调它）。
///
/// [requirementsError] = 教务「毕业学分要求」表这次有没有读失败
/// （来自共享报告的要求表读取状态）。
CreditGap buildCreditGap(
  GraduationCreditProgress progress, {
  bool requirementsError = false,
}) {
  // 三路依据的判据（与页面上的降级文案一一对应）：
  // - 必修课表非空 = 培养方案拿到了；
  // - 教务要求表有项目且这次没报错 = 选修各项算得出来；
  // - 实践环节表非空 = 军训 / 实习这类环节算得出来。
  final curriculumReady = progress.compulsory.available;
  final requirementsReady = !requirementsError && progress.hasElectives;
  final practiceReady = progress.practice.available;

  return CreditGap(
    remaining: progress.grandRemaining,
    lines: [
      CreditGapLine(
        title: '必修课',
        required: progress.compulsory.required,
        earned: progress.compulsory.earned,
        inProgress: progress.compulsory.inProgress,
      ),
      for (final e in progress.electives)
        CreditGapLine(
          title: e.title,
          required: e.required,
          earned: e.earned,
          inProgress: e.inProgress,
          recognized: e.recognized,
          rule: e.rule,
          poolCount: e.poolCount,
          poolCredits: e.poolCredits,
        ),
      CreditGapLine(
        title: '实践环节',
        required: progress.practice.required,
        earned: progress.practice.earned,
        inProgress: progress.practice.inProgress,
      ),
    ],
    pendingCompulsory: progress.compulsory.pendingCourses,
    curriculumReady: curriculumReady,
    requirementsReady: requirementsReady,
    practiceReady: practiceReady,
  );
}
