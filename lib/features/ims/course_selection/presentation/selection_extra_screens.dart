/// 选课模块的三个附加页：查询课表 / 申请扩容 / 被取消课程。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// 查询课表（`tableId=5327042`）：本学期开出的课程 + 教学班。
class SelectionTimetableScreen extends ConsumerWidget {
  const SelectionTimetableScreen({super.key, required this.channel});

  final SelectionChannel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(selectionTimetableProvider(channel));
    return Scaffold(
      appBar: AppBar(title: const Text('查询课表')),
      body: async.when(
        loading: () => const AppLoadingState(),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('加载失败：$error'),
          ),
        ),
        data: (data) => _DataTableList(
          rows: data.rows,
          emptyText: '没有检索到课程',
          trailingOf: (row) => [
            if (row.creditsText case final String text when text.isNotEmpty)
              '$text 学分',
            if (row.enrolledText case final String text when text.isNotEmpty)
              '已选 $text',
            if (row.availableText case final String text when text.isNotEmpty)
              '可选 $text',
          ].join(' · '),
          extraOf: (row) => [
            if (row.category case final String text when text.isNotEmpty)
              ('课程类别', text),
            if (row.department case final String text when text.isNotEmpty)
              ('承担单位', text),
            if (row.campus case final String text when text.isNotEmpty)
              ('开课校区', text),
            if (row.weeks case final String text when text.isNotEmpty)
              ('周次', text),
            if (row.totalHours case final String text when text.isNotEmpty)
              ('总学时', text),
          ],
        ),
      ),
    );
  }
}

/// 申请扩容（`tableId=5929098`）。
class SelectionExpandScreen extends ConsumerWidget {
  const SelectionExpandScreen({super.key, required this.channel});

  final SelectionChannel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(selectionExpandProvider(channel));
    return Scaffold(
      appBar: AppBar(title: const Text('申请扩容')),
      body: async.when(
        loading: () => const AppLoadingState(),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('加载失败：$error'),
          ),
        ),
        data: (data) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text(
                '这里列出可申请扩容的教学班；结果栏显示教务的审核状态与意见。'
                '提交申请请在教务系统「申请扩容」页操作。',
                style: TextStyle(fontSize: 12, color: scheme.outline),
              ),
            ),
            Expanded(
              child: _DataTableList(
                rows: data.rows,
                emptyText: '没有可申请扩容的教学班',
                trailingOf: (row) => [
                  if (row.limitText case final String text when text.isNotEmpty)
                    '限选 $text',
                  if (row.enrolledText case final String text when text.isNotEmpty)
                    '已选 $text',
                ].join(' · '),
                extraOf: (row) => [
                  if (row.reviewStatus case final String text when text.isNotEmpty)
                    ('审核状态', text),
                  if (row.reviewOpinion case final String text when text.isNotEmpty)
                    ('审核意见', text),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 被取消课程（`student/wsxk.qxbxkc.jsp`）。
class SelectionCancelledScreen extends ConsumerWidget {
  const SelectionCancelledScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(cancelledCoursesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('被取消课程')),
      body: async.when(
        loading: () => const AppLoadingState(),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('加载失败：$error'),
          ),
        ),
        data: (courses) => courses.isEmpty
            ? Center(
                child: Text(
                  '没有被取消的选课',
                  style: TextStyle(fontSize: 13, color: scheme.outline),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
                itemCount: courses.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final course = courses[index];
                  return AppCard(
                    elevation: 0,
                    shape: geCardShape(context),
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      title: Text(
                        course.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (course.courseCode.isNotEmpty) course.courseCode,
                          if (course.credits != null)
                            '${geFmt(course.credits!)} 学分',
                          if (course.teacher.isNotEmpty) course.teacher,
                          if (course.classCode.isNotEmpty) course.classCode,
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: scheme.outline),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// 查询课表和扩容页共用的行布局。
class _DataTableList extends StatelessWidget {
  const _DataTableList({
    required this.rows,
    required this.emptyText,
    required this.trailingOf,
    required this.extraOf,
  });

  final List<SelectionExtraRow> rows;
  final String emptyText;
  final String Function(SelectionExtraRow row) trailingOf;
  final List<(String, String)> Function(SelectionExtraRow row) extraOf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (rows.isEmpty) {
      return Center(
        child: Text(
          emptyText,
          style: TextStyle(fontSize: 13, color: scheme.outline),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
      itemCount: rows.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final row = rows[index];
        final extras = extraOf(row);
        return AppCard(
          elevation: 0,
          shape: geCardShape(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.course.name.isEmpty ? '课程' : row.course.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      trailingOf(row),
                      style: TextStyle(fontSize: 11.5, color: scheme.outline),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    for (final text in [row.classCode, row.teacher, row.time, row.place])
                      if (text != null && text.isNotEmpty) text,
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
                if (extras.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final entry in extras)
                        Text(
                          '${entry.$1}：${entry.$2}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.outline,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
