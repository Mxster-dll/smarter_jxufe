/// 选课模块的三个附加页：查询课表 / 申请扩容 / 被取消课程。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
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
        error: (error, _) => AppErrorState(error: error),
        data: (data) => _DataTableList(
          rows: data.rows,
          emptyText: SelectionExtraPage.timetable.emptyMessage,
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
        error: (error, _) => AppErrorState(error: error),
        data: (data) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text(
                SelectionExtraPage.expansionApplicationMessage,
                style: TextStyle(fontSize: 12, color: scheme.outline),
              ),
            ),
            Expanded(
              child: _DataTableList(
                rows: data.rows,
                emptyText: SelectionExtraPage.expansion.emptyMessage,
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
        error: (error, _) => AppErrorState(error: error),
        data: (courses) => courses.isEmpty
            ? Center(
                child: Text(
                  SelectionExtraPage.cancelled.emptyMessage,
                  style: TextStyle(fontSize: 13, color: scheme.outline),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
                itemCount: courses.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final display = SelectionExtraDisplay.cancelled(courses[index]);
                  return AppCard(
                    elevation: 0,
                    shape: geCardShape(context),
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      title: Text(
                        display.title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        display.subtitle,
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
  });

  final List<SelectionExtraRow> rows;
  final String emptyText;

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
        final display = rows[index].display;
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
                        display.title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      display.trailing,
                      style: TextStyle(fontSize: 11.5, color: scheme.outline),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  display.subtitle,
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
                if (display.details.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final entry in display.details)
                        Text(
                          '${entry.label}：${entry.value}',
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
