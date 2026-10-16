/// 学习通 · 全部课程（二级页）。
///
/// 每门课一行，点开看这门课的作业（已按截止时间排好）。顶部可以按学期前缀筛
/// （`261学期` / `252学期` / 无前缀课程）。
///
/// 2026-10-11 起整页 Fluent（§13）：学期筛用 `FluentSelectorBar`（不用 `ChoiceChip`），
/// 展开件沿用 `ExpansionTile`（Flutter 没有 WinUI `Expander` 的等价物）但换成
/// Fluent 字号 / 配色 / 内边距 —— 行为（展开、无障碍、动画）不动。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_course_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';

/// 全部课程页。
class ChaoxingCoursesScreen extends ConsumerStatefulWidget {
  const ChaoxingCoursesScreen({super.key});

  @override
  ConsumerState<ChaoxingCoursesScreen> createState() => _ChaoxingCoursesScreenState();
}

class _ChaoxingCoursesScreenState extends ConsumerState<ChaoxingCoursesScreen> {
  /// null = 全部学期。
  String? _term;

  @override
  Widget build(BuildContext context) {
    final snapshot =
        ref.watch(chaoxingControllerProvider).valueOrNull ?? ChaoxingSnapshot.empty;
    final now = DateTime.now();
    final terms = <String>{
      for (final c in snapshot.courses)
        if (c.termLabel.isNotEmpty) c.termLabel,
    }.toList()..sort((a, b) => b.compareTo(a));
    final courses = [
      for (final c in snapshot.courses)
        if (_term == null || c.termLabel == _term) c,
    ];
    final byCourse = chaoxingWorksByCourse(snapshot);

    return Scaffold(
      appBar: AppBar(title: const Text('全部课程'), centerTitle: true),
      body: FluentPageBackground(
        maxContentWidth: 1000,
        child: Column(
          children: [
            if (terms.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  FluentSpacing.lg,
                  FluentSpacing.sm,
                  FluentSpacing.lg,
                  0,
                ),
                child: FluentSelectorBar(
                  items: [
                    '全部（${snapshot.courses.length}）',
                    ...terms,
                  ],
                  selectedIndex: _term == null ? 0 : terms.indexOf(_term!) + 1,
                  onChanged: (i) =>
                      setState(() => _term = i == 0 ? null : terms[i - 1]),
                ),
              ),
            Expanded(
              child: courses.isEmpty
                  ? const Center(
                      child: ChaoxingEmptyHint(
                        text: '没有读到课程',
                        icon: Icons.school_outlined,
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                        FluentSpacing.lg,
                        FluentSpacing.sm,
                        FluentSpacing.lg,
                        32,
                      ),
                      children: [
                        for (final course in courses)
                          _courseTile(
                            course,
                            byCourse[course.key] ?? const [],
                            now,
                            chaoxingCourseScanNote(snapshot, course.key),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _courseTile(
    ChaoxingCourse course,
    List<ChaoxingWork> works,
    DateTime now,
    String note,
  ) {
    final p = fluent(context);
    final todo = works.where((w) => w.status.isOpen).length;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
        childrenPadding: const EdgeInsets.only(
          left: FluentSpacing.md,
          bottom: FluentSpacing.sm,
        ),
        iconColor: p.textSecondary,
        collapsedIconColor: p.textTertiary,
        title: Text(
          course.displayName,
          style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              works.isEmpty
                  ? '无作业记录'
                  : '作业 ${works.length} 条${todo > 0 ? ' · 待做 $todo 条' : ''}',
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
            // 「本轮未扫到 / 扫描失败」照实说 —— 不然用户会以为这门课真没作业。
            if (note.isNotEmpty)
              Text(
                note,
                style: FluentType.caption.copyWith(color: p.textTertiary),
              ),
          ],
        ),
        children: [
          // ── 课程页入口（2026-10-17）：章节与任务点进度 + 这门课的作业 / 签到 / 通知 ──
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
              child: FluentButton(
                key: const Key('chaoxingOpenCoursePage'),
                label: '课程页（章节与任务点）',
                icon: Icons.menu_book_outlined,
                dense: true,
                onPressed: () => openChaoxingCourseDetail(context, course),
              ),
            ),
          ),
          if (works.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
              child: Text(
                note.isEmpty ? '这门课没有作业记录' : note,
                style: FluentType.caption.copyWith(color: p.textTertiary),
              ),
            )
          else
            for (final work in works)
              ChaoxingWorkRow(
                work: work,
                now: now,
                showCourse: false,
                onTap: () => openChaoxingWorkDetail(
                  context,
                  work,
                  now: now,
                  courseName: course.name,
                ),
              ),
        ],
      ),
    );
  }
}
