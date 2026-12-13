/// 学习通任务工作台的紧凑快捷入口；任务内容优先于统计。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_today_links.dart';

class ChaoxingOverviewLinks extends StatelessWidget {
  const ChaoxingOverviewLinks({
    super.key,
    required this.today,
    required this.onSelected,
  });

  final ChaoxingToday today;
  final ValueChanged<ChaoxingTodayDestination> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    (IconData, String) style(ChaoxingTodayMetric metric) => switch (metric) {
      ChaoxingTodayMetric.todo => (Icons.assignment_outlined, 'chaoxingTodoCount'),
      ChaoxingTodayMetric.unread => (Icons.notifications_none, 'chaoxingUnreadCount'),
      ChaoxingTodayMetric.ongoing => (Icons.how_to_reg_outlined, 'chaoxingSignCount'),
      ChaoxingTodayMetric.courses => (Icons.menu_book_outlined, 'chaoxingCourseCount'),
    };
    const entries = ChaoxingTodayMetric.values;

    return LayoutBuilder(builder: (context, constraints) {
      // 手机始终两列紧凑显示，不能把四张大统计卡纵排在行动项之前。
      final columns = constraints.maxWidth >= Breakpoints.wide ? 4 : 2;
      final width = (constraints.maxWidth - FluentSpacing.sm * (columns - 1)) / columns;
      return Wrap(
        spacing: FluentSpacing.sm,
        runSpacing: FluentSpacing.sm,
        children: [
          for (final entry in entries)
            SizedBox(
              width: width,
              child: FluentCard(
                key: Key(style(entry).$2),
                padding: EdgeInsets.zero,
                child: FluentTappableRow(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: FluentSpacing.md,
                    vertical: FluentSpacing.sm,
                  ),
                  minHeight: 80,
                  onTap: () => onSelected(entry.destination),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Icon(style(entry).$1, size: 20, color: p.accent),
                      const SizedBox(width: FluentSpacing.sm),
                      Expanded(child: Text(entry.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: FluentType.bodyStrong.copyWith(color: p.textPrimary))),
                      const SizedBox(width: FluentSpacing.xs),
                      Text(entry.count(today)?.toString() ?? '—',
                        key: entry == ChaoxingTodayMetric.ongoing ? const Key('chaoxingOpenSignCount') : null,
                        style: FluentType.subtitle.copyWith(color: p.textPrimary)),
                      const SizedBox(width: FluentSpacing.xs),
                      Icon(Icons.chevron_right, size: 16, color: p.textTertiary),
                    ]),
                    if (entry == ChaoxingTodayMetric.ongoing) Padding(
                      padding: const EdgeInsets.only(top: FluentSpacing.xs),
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('共 ${today.signCount} 条 · 到课程查看',
                              style: FluentType.caption.copyWith(color: p.textSecondary)),
                            Text('已确认未签 ${today.absentSignCount}',
                              key: const Key('chaoxingAbsentSignCount'),
                              style: FluentType.caption.copyWith(color: p.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
        ],
      );
    });
  }
}
