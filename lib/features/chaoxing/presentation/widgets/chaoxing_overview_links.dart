/// 学习通任务工作台的紧凑快捷入口；任务内容优先于统计。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';

class ChaoxingOverviewLinks extends StatelessWidget {
  const ChaoxingOverviewLinks({
    super.key,
    required this.snapshot,
    required this.now,
    required this.onSelected,
  });

  final ChaoxingSnapshot snapshot;
  final DateTime now;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final openSigns = snapshot.openSignsAt(now).length;
    final entries = [
      (
        label: '待做',
        value: '${snapshot.todoCount}',
        icon: Icons.assignment_outlined,
        key: 'chaoxingTodoCount',
        tab: 1,
      ),
      (
        label: '未读',
        value: snapshot.noticesAvailable ? '${snapshot.unreadNoticeCount}' : '—',
        icon: Icons.notifications_none,
        key: 'chaoxingUnreadCount',
        tab: 2,
      ),
      (
        label: '进行中',
        value: '$openSigns',
        icon: Icons.how_to_reg_outlined,
        key: 'chaoxingSignCount',
        tab: 3,
      ),
      (
        label: '课程',
        value: '${snapshot.courses.length}',
        icon: Icons.menu_book_outlined,
        key: 'chaoxingCourseCount',
        tab: 4,
      ),
    ];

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
                key: Key(entry.key),
                padding: EdgeInsets.zero,
                child: FluentTappableRow(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: FluentSpacing.md,
                    vertical: FluentSpacing.sm,
                  ),
                  minHeight: 80,
                  onTap: () => onSelected(entry.tab),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Icon(entry.icon, size: 20, color: p.accent),
                      const SizedBox(width: FluentSpacing.sm),
                      Expanded(child: Text(entry.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: FluentType.bodyStrong.copyWith(color: p.textPrimary))),
                      const SizedBox(width: FluentSpacing.xs),
                      Text(entry.value,
                        key: entry.tab == 3 ? const Key('chaoxingOpenSignCount') : null,
                        style: FluentType.subtitle.copyWith(color: p.textPrimary)),
                      const SizedBox(width: FluentSpacing.xs),
                      Icon(Icons.chevron_right, size: 16, color: p.textTertiary),
                    ]),
                    if (entry.tab == 3) Padding(
                      padding: const EdgeInsets.only(top: FluentSpacing.xs),
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('共 ${snapshot.signs.length} 条 · 到课程查看',
                              style: FluentType.caption.copyWith(color: p.textSecondary)),
                            Text('已确认未签 ${snapshot.absentSignCount}',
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
