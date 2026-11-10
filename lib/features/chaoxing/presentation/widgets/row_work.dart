import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

/// 作业状态标签（待做 / 已过期 / 待批阅 / 已完成 N 分）。
///
/// 语义（Fluent 语义色，不是装饰色）：
/// 已过期 → critical；**待做 → accent（要你动手）**；待批阅 → 中性（等老师，不用你管）；
/// 已完成 / 未知 → 中性。
class ChaoxingWorkStatusChip extends StatelessWidget {
  const ChaoxingWorkStatusChip({super.key, required this.work, required this.now});

  final ChaoxingWork work;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final overdue = work.isOverdueAt(now);
    final Color fg;
    final Color bg;
    if (overdue) {
      fg = p.critical;
      bg = p.criticalBg;
    } else {
      switch (work.status) {
        case ChaoxingWorkStatus.todo:
          fg = p.accent;
          bg = p.accentSubtle;
        case ChaoxingWorkStatus.pendingReview:
          fg = p.textSecondary;
          bg = p.neutralBg;
        case ChaoxingWorkStatus.done:
        case ChaoxingWorkStatus.unknown:
          fg = p.textTertiary;
          bg = p.neutralBg;
      }
    }
    final label = overdue ? '已过期' : chaoxingWorkStatusText(work);
    return FluentTag(text: label, tone: fg, background: bg);
  }
}

/// 一条作业（主页面与「全部作业」页共用）。
///
/// [onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 作业**详情页**
/// （`openChaoxingWorkDetail`，独立页；2026-10-11 前是弹窗）。
class ChaoxingWorkRow extends StatelessWidget {
  const ChaoxingWorkRow({
    super.key,
    required this.work,
    required this.now,
    this.showCourse = true,
    this.showStatusChip = true,
    this.onTap,
  });

  final ChaoxingWork work;
  final DateTime now;

  /// 是否在第二行显示课程名（按课分组时关掉，避免每行重复）。
  final bool showCourse;

  /// 已完成/待批阅在「待做」列表里也会出现时，用不到胶囊就关掉。
  final bool showStatusChip;

  /// 点击看详情（主页两个区块 / 全部作业页 / 课程页展开的作业行都传）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final overdue = work.isOverdueAt(now);
    final meta = <String>[
      if (showCourse) work.courseName,
      '截止 ${chaoxingDueText(work.dueAt)}',
    ].join(' · ');
    return FluentTappableRow(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _body(context, overdue, meta)),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: fluent(context).textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(BuildContext context, bool overdue, String meta) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                work.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
            ),
            if (showStatusChip) ...[
              const SizedBox(width: FluentSpacing.sm),
              ChaoxingWorkStatusChip(work: work, now: now),
            ],
          ],
        ),
        const SizedBox(height: FluentSpacing.xs),
        LayoutBuilder(builder: (context, constraints) {
          final metadata = Text(
            meta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: FluentType.caption.copyWith(color: p.textTertiary),
          );
          final countdown = work.status.isOpen ? Text(
            chaoxingCountdownText(work.dueAt, now),
            style: FluentType.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: overdue ? p.critical : p.accent,
            ),
          ) : null;
          final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
          if (constraints.maxWidth < Breakpoints.tight * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                metadata,
                if (countdown != null) ...[
                  const SizedBox(height: FluentSpacing.xs),
                  countdown,
                ],
              ],
            );
          }
          return Row(children: [
            Expanded(child: metadata),
            if (countdown != null) ...[
              const SizedBox(width: FluentSpacing.sm),
              countdown,
            ],
          ]);
        }),
      ],
    );
  }
}
