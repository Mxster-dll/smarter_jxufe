/// 选课页的**毕业学分缺口**视图件 —— A 卡（顶部缺口卡）+ B 标签（逐门课）。
///
/// 口径全部来自 `graduation_requirements/domain/credit_gap.dart`（两页共用的唯一实现）
/// 与 `credit_progress.dart` 的 [CreditCourseTarget]，本文件**只做渲染**，
/// 页面里不再重算任何数字（仓库纪律：同一件事只允许一个实现）。
///
/// 三条红线（用户 2026-10-11 拍板，见 `docs/待办细化-2026-10-11.md` ①）：
/// - **A 卡**：「本次选完还差 X 学分」+ 缺口明细（必修 / 各选修项含四个通识模块 /
///   实践环节）。算不出来时整块换成 [AppErrorState]（说明 + 重试）——
///   **不许把「没取到」显示成「没有缺口」**。
/// - **C 区块**（= A 卡里点名的部分）：只列**还没修的必修课**（培养方案直接得出，
///   不会骗人）；选修**只报方向与缺口分值**，[CreditGapLine] 压根不带课程清单，
///   所以这里翻不出任何选修课名。
/// - **B 标签**：贴在 `title` 与 `subtitle` **之间**的一行 11~12px 小字（不占独立行、
///   也不并进 `subtitle` 那条 ` · ` 串 —— 那条已经是六段拼串，再塞会双重截断）。
///   颜色取 `StatusPalette` 家族、深浅由 `AppColors.tone/statusFill` 兜（§22），
///   **不新造色值**（页面里不许出现 `Color(0x…)`）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// A 卡（顶部固定卡）：毕业学分缺口。**网上选课与选课结果两个 Tab 都在**。
///
/// ⚠ 它是 `Column` 里的一张固定卡（不在滚动区里），所以内容必须**有界**：
/// 明细胶囊最多 [kSelectionGapChipLimit] 枚、必修课名最多 [kSelectionGapNameLimit] 门，
/// 超出的折成「还有 N 项 / 等 N 门」，完整清单走底部弹层（[showPendingCompulsorySheet]）。
class SelectionCreditGapCard extends StatelessWidget {
  const SelectionCreditGapCard({
    super.key,
    required this.gap,
    this.loading = false,
    this.updatedAt,
    this.onRetry,
  });

  /// 缺口（`GraduationCreditReport.gap`；**两页同一份实现**）。
  final CreditGap gap;

  /// 正在重取（「刷新必须看得见」，§3）。
  final bool loading;

  /// 上一次取数完成的时刻（显示「更新于 HH:mm:ss」）。
  final DateTime? updatedAt;

  /// 重试（算不出来时的唯一出口）。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      elevation: 0,
      shape: geCardShape(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: gap.ready
            ? _ready(context, scheme)
            : _unavailable(context, scheme),
      ),
    );
  }

  // ---------------------------------------------------------------- 算得出来

  Widget _ready(BuildContext context, ColorScheme scheme) {
    final accent = fp(context).cardAccent;
    final gapLines = gap.gapLines;
    final chips = gapLines.take(kSelectionGapChipLimit).toList();
    final hidden = gapLines.length - chips.length;
    final pending = gap.pendingCompulsory;
    final names = pending.take(kSelectionGapNameLimit).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        geCardTitle(
          context,
          text: '毕业学分缺口',
          accent: accent,
          trailing: _updatedPill(context, scheme),
        ),
        const SizedBox(height: 8),
        // 主句：与毕业学分页顶部合计**同一个函数**产出（逐字相等的那条守卫就盯这里）。
        Text(
          gap.headlineText,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: gap.satisfied ? AppColors.success(context) : accent,
          ),
        ),
        if (gap.satisfied)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '必修、选修各项、实践环节都已修满',
              style: TextStyle(fontSize: 12, color: scheme.outline),
            ),
          ),
        if (gap.lines.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final line in chips) _gapChip(context, line),
              TextButton(
                onPressed: () => showCreditGapDetailSheet(context, gap),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 26),
                ),
                child: Text(
                  hidden > 0 ? '还有 $hidden 项要求未修满' : '明细',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
        if (gap.satisfiedLines.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _note(
              context,
              '已修满：${gap.satisfiedLines.map((l) => l.label).join('、')}'
              '（选了是溢出，不抵扣别项）',
            ),
          ),
        // ── C：只列还没修的必修课（唯一允许点名课程名的地方）
        if (pending.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '还没修的必修课（${pending.length} 门 · '
                            '${creditTextOf(gap.pendingCompulsoryCredits)} 学分）：',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text: names.map(_pendingLabel).join('、'),
                        style: TextStyle(fontSize: 12.5, color: scheme.outline),
                      ),
                      if (pending.length > names.length)
                        TextSpan(
                          text: ' 等 ${pending.length} 门',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.outline,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (pending.length > names.length)
                TextButton(
                  onPressed: () => showPendingCompulsorySheet(context, gap),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('全部'),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        _note(
          context,
          '缺口口径与「毕业学分」页同一份实现（必修 + 选修各项 + 实践环节，'
          '各项溢出互不抵扣）。选修只报方向与分值 —— '
          '具体哪门选修课今年开不开、会不会撞课表，App 不知道，所以不点名。',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 算不出来

  Widget _unavailable(BuildContext context, ColorScheme scheme) {
    // 硬约束：拿不到学籍 / 培养方案（或教务要求表 / 实践环节表）时，整块换成
    // 「说明 + 重试」，**不许把「没取到」显示成「没有缺口」**。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        geCardTitle(
          context,
          text: '毕业学分缺口',
          accent: fp(context).cardAccent,
          trailing: _updatedPill(context, scheme),
        ),
        AppErrorState(
          error: gap.missingText,
          title: '缺口暂时算不出来',
          onRetry: onRetry,
          compact: true,
          retryKey: const Key('selectionGapRetry'),
          padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 小件

  Widget _updatedPill(BuildContext context, ColorScheme scheme) {
    if (loading) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 11,
            height: 11,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 6),
          Text('正在更新…', style: TextStyle(fontSize: 11, color: scheme.outline)),
        ],
      );
    }
    final at = updatedAt;
    if (at == null) return const SizedBox.shrink();
    String two(int v) => v.toString().padLeft(2, '0');
    return Text(
      '更新于 ${two(at.hour)}:${two(at.minute)}:${two(at.second)}',
      style: TextStyle(fontSize: 11, color: scheme.outline),
    );
  }

  /// 一枚缺口胶囊：`必修课 还差 3.5 学分`（只给方向与分值，不给课程名）。
  Widget _gapChip(BuildContext context, CreditGapLine line) {
    final fg = creditTagColor(
      context,
      recognized: line.recognized,
      satisfied: false,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.statusFill(context, fg),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.38), width: 0.8),
      ),
      child: Text(
        '${line.label} ${line.remainingText}',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 11,
      height: 1.45,
      color: AppColors.textMuted(context),
    ),
  );

  String _pendingLabel(CompulsoryCourseState c) =>
      '${c.name} ${creditTextOf(c.credit)}'
      '${c.inProgress ? '（在修）' : c.failed ? '（挂科）' : ''}';
}

/// 明细胶囊最多显示几枚（固定卡要瘦）；多出来的折成「还有 N 项要求未修满」，
/// 完整清单走 [showCreditGapDetailSheet]。
const int kSelectionGapChipLimit = 8;

/// 「还没修的必修课」最多点名几门（完整清单走 [showPendingCompulsorySheet]）。
const int kSelectionGapNameLimit = 6;

/// A 卡胶囊与 B 标签的**三态配色**（唯一出处）。
///
/// - **还差** → 校红强调（`fp(context).cardAccent`，与毕业学分页的 `p.accent` 同义）；
/// - **已修满** → `StatusPalette.success`；
/// - **认不出** → `TiceTone.unknown`（未识别灰）。
///
/// ⚠ 全是既有语义色 + 主题自身的强调色，**不新造色值**（页面里不许出现
/// `Color(0x…)`，守卫 `test/core_conventions_test.dart`）；深浅由 `fp(context)` /
/// `AppColors.tone` 兜住（§22 深色口径）。
Color creditTagColor(
  BuildContext context, {
  required bool recognized,
  required bool satisfied,
}) {
  if (!recognized) return AppColors.tone(context, TiceTone.unknown);
  if (satisfied) return AppColors.tone(context, StatusPalette.success);
  return fp(context).cardAccent;
}

/// 缺口**完整明细**（A 卡的「明细 / 还有 N 项」入口）。
///
/// ⚠ 这里逐行只有「要求项 + 学分」—— 选修**不列课程名**（用户 2026-10-11 红线：
/// App 不知道某门选修课今年开不开、会不会撞课表）。
Future<void> showCreditGapDetailSheet(BuildContext context, CreditGap gap) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: geCardTitle(context, text: '缺口明细'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '与「毕业学分」页同一份算法 · ${gap.totalText}'
                  '（必修 + 选修各项 + 实践环节，各项溢出互不抵扣）',
                  style: TextStyle(fontSize: 11.5, color: scheme.outline),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: gap.lines.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final line = gap.lines[i];
                    final detail = [
                      if (line.rule.isNotEmpty) line.rule,
                      if (line.poolCount > 0)
                        '可选 ${line.poolCount} 门 · 共 '
                            '${creditTextOf(line.poolCredits)} 学分',
                      '要求 ${creditTextOf(line.required)} · '
                          '已修 ${creditTextOf(line.earned)}',
                      if (line.inProgress > 0)
                        '另有 ${creditTextOf(line.inProgress)} 学分已选未考',
                    ].join(' · ');
                    return ListTile(
                      dense: true,
                      title: Text(
                        line.label,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                      subtitle: Text(
                        detail,
                        style: TextStyle(fontSize: 11.5, color: scheme.outline),
                      ),
                      trailing: Text(
                        line.satisfied
                            ? kCreditGapSatisfiedText
                            : line.remainingText,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: creditTagColor(
                            context,
                            recognized: line.recognized,
                            satisfied: line.satisfied,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 还没修的必修课完整清单（A 卡的「全部」入口）。
///
/// 这里**只可能有必修课**（培养方案直接得出）—— 选修课名一律不出现（用户红线）。
Future<void> showPendingCompulsorySheet(BuildContext context, CreditGap gap) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      final pending = gap.pendingCompulsory;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: geCardTitle(
                  context,
                  text: '还没修的必修课（${pending.length} 门）',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '共 ${creditTextOf(gap.pendingCompulsoryCredits)} 学分 · '
                  '按培养方案逐门列出（选修课不点名：App 不知道它今年开不开、'
                  '会不会撞课表）',
                  style: TextStyle(fontSize: 11.5, color: scheme.outline),
                ),
              ),
              // ⚠ 这里用 `ListView` 是安全的：底部弹层不在 `AlertDialog` 里
              // （§3.1 那条 intrinsic 尺寸的坑只针对 `AlertDialog`）。
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: pending.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final c = pending[i];
                    return ListTile(
                      dense: true,
                      title: Text(
                        c.name,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                      subtitle: Text(
                        [
                          if (c.category.isNotEmpty) c.category,
                          if (c.code.isNotEmpty) c.code,
                          if (c.inProgress) '在修',
                          if (c.failed)
                            '挂科${c.score == null ? '' : ' ${c.scoreText} 分'}',
                        ].join(' · '),
                        style: TextStyle(fontSize: 11.5, color: scheme.outline),
                      ),
                      trailing: Text(
                        '${creditTextOf(c.credit)} 学分',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// B 标签：一门可选课程「顶哪一项要求」的一行小字（`title` 与 `subtitle` 之间）。
///
/// ⚠ 不并进 `subtitle` 那条 ` · ` 串（那条已经是「课程代码 · 学分 · 学时 · 属性 ·
/// 类别 · 选课方式」六段，再塞会双重截断），也不占独立 `ListTile` 行。
class CourseCreditTagLine extends StatelessWidget {
  const CourseCreditTagLine({super.key, required this.target});

  /// 判定结果；null = 这次没有依据（调用方应改用 [SelectionCreditTagsUnavailable]）。
  final CreditCourseTarget? target;

  @override
  Widget build(BuildContext context) {
    final t = target;
    if (t == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: _CourseCreditTag(text: selectionCourseCreditTagText(t), target: t),
    );
  }
}

/// B 标签的**唯一文案出处**（三态：顶哪一项 / 该项已修满 / 认不出）。
///
/// 判据 = [CreditCourseTarget]（由 `credit_progress.dart` 的分类算法产出，与毕业
/// 学分页的缺口同源）。⚠ 「认不出」**不许猜** —— 教务可选课程池里有跨年级 / 外专业
/// 的课，它们既不在本专业培养方案、也不在通识课程库，只如实标「认不出」。
String selectionCourseCreditTagText(CreditCourseTarget t) {
  switch (t.kind) {
    case CreditTargetKind.unknown:
      return '认不出（既不在本专业培养方案、也不在通识课程库）';
    case CreditTargetKind.noRequirementItem:
      return '认不出顶哪一项要求（${t.reason}）';
    case CreditTargetKind.compulsory:
    case CreditTargetKind.practice:
    case CreditTargetKind.requirementItem:
      if (t.itemSatisfied) {
        return '「${t.itemLabel}」已修满，选了不抵扣别项';
      }
      return '顶「${t.itemLabel}」· 该项${creditGapText(t.itemRemaining)}';
  }
}

class _CourseCreditTag extends StatelessWidget {
  const _CourseCreditTag({required this.text, required this.target});

  final String text;
  final CreditCourseTarget target;

  @override
  Widget build(BuildContext context) {
    // 三态三色，唯一定义在 [creditTagColor]（不新造色值）。
    final color = creditTagColor(
      context,
      recognized: target.recognized,
      satisfied: target.itemSatisfied,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.statusFill(context, color),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.38), width: 0.8),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// B 区块的降级件：拿不到学籍 / 培养方案（或教务要求表）时**整块**换成
/// 说明 + 重试，而不是给每门课贴一个空标签（硬约束 ⑤）。
///
/// 形态走三态组件的唯一实现（`AppErrorState`）—— 重试按钮不许页面自己拼
/// （守卫 `test/core_conventions_test.dart` 的棘轮盯着 `Text('重试')`）。
class SelectionCreditTagsUnavailable extends StatelessWidget {
  const SelectionCreditTagsUnavailable({
    super.key,
    required this.reason,
    this.onRetry,
  });

  /// **为什么**贴不了（缺哪一路数据 / 正在读取 / 取数失败的那句话）。
  final String reason;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return AppErrorState(
      // `friendlyErrorText` 对 String 原样返回（见 `app_exception.dart`）。
      error: '暂时无法判断每门课顶哪一项要求（不猜）：$reason',
      icon: Icons.info_outline,
      onRetry: onRetry,
      retryKey: const Key('selectionTagsRetry'),
      compact: true,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    );
  }
}
