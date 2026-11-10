/// 学习通总览入口：紧凑可点击指标，选择分类只切换本地视图。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';

class ChaoxingOverviewLinks extends StatelessWidget {
  const ChaoxingOverviewLinks({super.key, required this.snapshot, required this.now,
    required this.onSelected});
  final ChaoxingSnapshot snapshot;
  final DateTime now;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final entries = [
      (label: '待做作业', value: '${snapshot.todoCount}', icon: Icons.assignment_outlined,
        key: 'chaoxingTodoCount', note: '共 ${snapshot.works.length} 条作业记录', tab: 1),
      (label: '未读通知', value: snapshot.noticesAvailable ? '${snapshot.unreadNoticeCount}' : '—',
        icon: Icons.notifications_none, key: 'chaoxingUnreadCount',
        note: snapshot.noticesAvailable ? '进入通知收件箱' : '通知这次没取到', tab: 2),
      (label: '签到次数', value: '${snapshot.signs.length}', icon: Icons.how_to_reg_outlined,
        key: 'chaoxingSignCount', note: '我的状态可按需查询', tab: 3),
      (label: '课程数', value: '${snapshot.courses.length}', icon: Icons.menu_book_outlined,
        key: 'chaoxingCourseCount', note: snapshot.skippedCourseKeys.isEmpty ? '查看所有课程'
          : '只扫当下学期（${snapshot.courses.length - snapshot.skippedCourseKeys.length}/${snapshot.courses.length} 门）', tab: 4),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final count = constraints.maxWidth >= Breakpoints.wide ? 4
        : constraints.maxWidth >= Breakpoints.tight ? 2 : 1;
      final width = (constraints.maxWidth - FluentSpacing.md * (count - 1)) / count;
      return Wrap(spacing: FluentSpacing.md, runSpacing: FluentSpacing.md, children: [
        for (final entry in entries) SizedBox(width: width, child: FluentCard(
          key: Key(entry.key), padding: EdgeInsets.zero,
          child: FluentTappableRow(margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(FluentSpacing.lg),
            onTap: () => onSelected(entry.tab),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Icon(entry.icon, size: 24, color: p.accent),
                const SizedBox(width: FluentSpacing.sm),
                Expanded(child: Text(entry.label, style: FluentType.bodyStrong.copyWith(color: p.textPrimary))),
                Icon(Icons.chevron_right, size: 16, color: p.textTertiary)]),
              const SizedBox(height: FluentSpacing.sm),
              Text(entry.value, style: FluentType.title.copyWith(color: p.textPrimary)),
              const SizedBox(height: FluentSpacing.xs),
              Text(entry.note, style: FluentType.caption.copyWith(color: p.textSecondary)),
              if (entry.tab == 3) ...[
                const SizedBox(height: FluentSpacing.xs),
                Text('进行中 ${snapshot.openSignsAt(now).length}',
                  key: const Key('chaoxingOpenSignCount'),
                  style: FluentType.caption.copyWith(color: p.textSecondary)),
                Text('已确认未签 ${snapshot.absentSignCount}',
                  key: const Key('chaoxingAbsentSignCount'),
                  style: FluentType.caption.copyWith(color: p.textSecondary)),
              ],
            ]),
          ),
        )),
      ]);
    });
  }
}
