/// 课程完整列表：学期与关键词筛选只读快照，课程详情直接可达。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_course_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/chaoxing_list_toolbar.dart';

class ChaoxingCoursesScreen extends ConsumerStatefulWidget {
  const ChaoxingCoursesScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  ConsumerState<ChaoxingCoursesScreen> createState() => _ChaoxingCoursesScreenState();
}

class _ChaoxingCoursesScreenState extends ConsumerState<ChaoxingCoursesScreen> {
  String? _term;
  String _query = '';
  final Set<String> _expandedCourses = {};

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull ?? ChaoxingSnapshot.empty;
    final terms = <String>{for (final c in snapshot.courses)
      if (c.termLabel.isNotEmpty) c.termLabel}.toList()..sort((a, b) => b.compareTo(a));
    final selectedTerm = terms.contains(_term) ? _term : null;
    final courses = snapshot.courses.where((c) =>
      (selectedTerm == null || c.termLabel == selectedTerm) &&
      chaoxingMatchesQuery(_query, [c.displayName, c.termLabel])).toList();
    final byCourse = chaoxingWorksByCourse(snapshot);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
      ChaoxingListToolbar(
        hint: '搜索课程', query: _query,
        hasActiveFilters: selectedTerm != null,
        onChanged: (q) => setState(() => _query = q),
        onReset: () => setState(() { _query = ''; _term = null; }),
        summary: '显示 ${courses.length} / ${snapshot.courses.length} 门课程',
        filters: terms.isEmpty ? null : FluentSelectorBar(
          items: ['全部（${snapshot.courses.length}）', ...terms],
          selectedIndex: selectedTerm == null ? 0 : terms.indexOf(selectedTerm) + 1,
          onChanged: (i) => setState(() => _term = i == 0 ? null : terms[i - 1]),
        ),
      ),
      Expanded(child: courses.isEmpty
        ? Center(child: ChaoxingEmptyHint(text: _query.trim().isEmpty
          ? '没有读到课程' : '没有匹配的课程，试试其他关键词', icon: Icons.school_outlined))
        : ListView.separated(
            key: const PageStorageKey('chaoxingCoursesList'),
            padding: const EdgeInsets.fromLTRB(FluentSpacing.lg, 0, FluentSpacing.lg, 48),
            itemCount: courses.length,
            separatorBuilder: (_, _) => const SizedBox(height: FluentSpacing.md),
            itemBuilder: (context, i) => _courseTile(courses[i], byCourse[courses[i].key] ?? const [],
              DateTime.now(), chaoxingCourseScanNote(snapshot, courses[i].key)),
          )),
    ]);
    if (widget.embedded) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minWidth: double.infinity),
        child: body,
      );
    }
    return Scaffold(appBar: AppBar(title: const Text('全部课程'), centerTitle: false),
      body: FluentPageBackground(maxContentWidth: 1000, child: body));
  }

  Widget _courseTile(ChaoxingCourse course, List<ChaoxingWork> works, DateTime now, String note) {
    final p = fluent(context);
    final todo = works.where((w) => w.status.isOpen).length;
    final expanded = _expandedCourses.contains(course.key);
    return FluentCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          label: '打开课程工作区：${course.displayName}',
          child: FluentTappableRow(
            key: ValueKey('chaoxingCourseOpen:${course.key}'),
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(FluentSpacing.md),
            onTap: () => openChaoxingCourseDetail(context, course),
            child: Row(children: [
              Icon(Icons.menu_book_outlined, color: p.textSecondary),
              const SizedBox(width: FluentSpacing.md),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(course.displayName,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
                const SizedBox(height: FluentSpacing.xs),
                Text(works.isEmpty
                  ? note.isEmpty ? '无作业记录' : '暂无已获取的作业记录'
                  : todo > 0 ? '待做 $todo 条' : '章节、资料与学习记录',
                  style: FluentType.caption.copyWith(color: p.textSecondary)),
                if (note.isNotEmpty) Text(note,
                  style: FluentType.caption.copyWith(color: p.textTertiary)),
              ])),
              const SizedBox(width: FluentSpacing.xs),
              Icon(Icons.chevron_right, size: 18, color: p.textTertiary),
            ]),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: FluentSpacing.sm),
            child: Semantics(
              expanded: expanded,
              child: FluentKeyboardAction(
                key: ValueKey('chaoxingCourseWorksToggle:${course.key}'),
                label: '${expanded ? '收起' : '展开'}${course.displayName}的作业预览，${works.length} 条',
                onActivate: () => setState(() {
                  if (expanded) {
                    _expandedCourses.remove(course.key);
                  } else {
                    _expandedCourses.add(course.key);
                  }
                }),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.sm),
                  decoration: BoxDecoration(
                    color: expanded ? p.controlSecondary : Colors.transparent,
                    borderRadius: FluentRadius.controlAll,
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('作业 ${works.length} 条',
                      style: FluentType.caption.copyWith(color: p.textSecondary)),
                    const SizedBox(width: FluentSpacing.xs),
                    Icon(expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20, color: p.textSecondary),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (expanded) ...[
          const FluentDivider(),
          Padding(padding: const EdgeInsets.all(FluentSpacing.md),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (works.isEmpty) Padding(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Text(note.isEmpty ? '这门课没有作业记录' : note,
                  style: FluentType.caption.copyWith(color: p.textTertiary)))
              else for (final work in works) ChaoxingWorkRow(work: work,
                now: now, showCourse: false,
                onTap: () => openChaoxingWorkDetail(context, work,
                  now: now, courseName: course.name)),
            ])),
        ],
      ]),
    );
  }
}
