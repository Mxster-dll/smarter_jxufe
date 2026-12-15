/// 课程详情只负责导航与已有快照；各远端分类自己按需取数。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_signs_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_chapters.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_materials.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_study.dart';

Future<void> openChaoxingCourseDetail(BuildContext context, ChaoxingCourse course) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      ChaoxingCourseDetailScreen(course: course)));

enum ChaoxingCourseTab {
  overview('概览'), chapters('章节'), works('作业'), material('资料'),
  signs('签到'), study('学习记录'), discuss('讨论');
  const ChaoxingCourseTab(this.label);
  final String label;
}

extension on ChaoxingCourseLearningTool {
  ChaoxingCourseTab get tab => switch (this) {
    ChaoxingCourseLearningTool.progress => ChaoxingCourseTab.chapters,
    ChaoxingCourseLearningTool.study => ChaoxingCourseTab.study,
    ChaoxingCourseLearningTool.materials => ChaoxingCourseTab.material,
    ChaoxingCourseLearningTool.discussion => ChaoxingCourseTab.discuss,
  };

  IconData get icon => switch (this) {
    ChaoxingCourseLearningTool.progress => Icons.account_tree_outlined,
    ChaoxingCourseLearningTool.study => Icons.insights_outlined,
    ChaoxingCourseLearningTool.materials => Icons.folder_open_outlined,
    ChaoxingCourseLearningTool.discussion => Icons.forum_outlined,
  };

  Key get rowKey => switch (this) {
    ChaoxingCourseLearningTool.progress => const Key('chaoxingCourseOpenChapters'),
    ChaoxingCourseLearningTool.study => const Key('chaoxingCourseOpenStudy'),
    ChaoxingCourseLearningTool.materials => const Key('chaoxingCourseOpenMaterials'),
    ChaoxingCourseLearningTool.discussion => const Key('chaoxingCourseOpenDiscuss'),
  };
}

class ChaoxingCourseDetailScreen extends ConsumerStatefulWidget {
  const ChaoxingCourseDetailScreen({super.key, required this.course});
  final ChaoxingCourse course;
  @override
  ConsumerState<ChaoxingCourseDetailScreen> createState() =>
      _ChaoxingCourseDetailScreenState();
}

class _ChaoxingCourseDetailScreenState extends ConsumerState<ChaoxingCourseDetailScreen> {
  ChaoxingCourseTab _tab = ChaoxingCourseTab.overview;
  ChaoxingCourse get course => widget.course;

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull ??
        ChaoxingSnapshot.empty;
    final overview = chaoxingCourseOverview(snapshot, course);
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('课程页'), centerTitle: false),
      body: SafeArea(top: false, child: FluentPageBackground(maxContentWidth: 1000,
        child: ListView(padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.xl, FluentSpacing.lg, 48), children: [
          ChaoxingDetailHeader(title: course.displayName,
            subtitle: [if (course.termLabel.isNotEmpty) course.termLabel,
              '作业 ${overview.works.length} 条'].join(' · ')),
          const SizedBox(height: FluentSpacing.lg),
          FluentSelectorBar(items: [for (final tab in ChaoxingCourseTab.values) tab.label],
            selectedIndex: _tab.index,
            onChanged: (i) => setState(() => _tab = ChaoxingCourseTab.values[i])),
          const SizedBox(height: FluentSpacing.xl),
          switch (_tab) {
            ChaoxingCourseTab.overview => _overview(overview, now),
            ChaoxingCourseTab.chapters => ChaoxingCourseChapters(course: course),
            ChaoxingCourseTab.works => _works(overview, now),
            ChaoxingCourseTab.material => ChaoxingCourseMaterials(course: course),
            ChaoxingCourseTab.signs => ChaoxingSignsScreen(
              key: ValueKey('courseSigns:${course.key}'), course: course, embedded: true),
            ChaoxingCourseTab.study => ChaoxingCourseStudyView(course: course),
            ChaoxingCourseTab.discuss => FluentInfoBar(
              severity: FluentInfoSeverity.warning,
              title: ChaoxingCourseLearningTool.discussion.noticeTitle,
              message: ChaoxingCourseLearningTool.discussion.notice!,
            ),
          },
        ]))),
    );
  }

  Widget _overview(ChaoxingCourseOverview overview, DateTime now) {
    final signs = overview.signs;
    final notices = overview.notices;
    final note = overview.scanNote;
    final signCoverage = overview.signCoverage;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ChaoxingDetailSection(
        title: '课程学习工具',
        description: '章节、统计和资料只在你打开时读取；讨论区目前受学习通权限限制。',
        child: Column(children: [
          for (final tool in ChaoxingCourseLearningTool.values)
            FluentListRow(
              key: tool.rowKey,
              title: tool.title,
              description: tool.description,
              leading: Icon(tool.icon),
              trailing: Icon(tool.canRequest ? Icons.chevron_right : Icons.info_outline),
              onTap: () => setState(() => _tab = tool.tab),
            ),
        ]),
      ),
      const SizedBox(height: FluentSpacing.lg),
      if (note.isNotEmpty) ...[

        FluentInfoBar(severity: FluentInfoSeverity.warning, message: note),
        const SizedBox(height: FluentSpacing.md),
      ],
      ChaoxingDetailSection(title: '这门课', child: Column(children: [
        FluentListRow(title: '作业',
          description: overview.workSummary,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _tab = ChaoxingCourseTab.works)),
        FluentListRow(
          key: const Key('chaoxingCourseOpenSigns'),
          title: '签到记录',
          description: '${signs.length} 次${signCoverage.isEmpty ? '' : ' · $signCoverage'}',
          leading: const Icon(Icons.how_to_reg_outlined),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _tab = ChaoxingCourseTab.signs),
        ),
        ExpansionTile(title: const Text('通知'),
          subtitle: Text(overview.noticeSummary),
          tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
          children: [
            if (overview.noticeEmptyMessage case final message?)
              Padding(padding: const EdgeInsets.all(FluentSpacing.lg), child: Text(message)),
            for (final notice in notices) ChaoxingNoticeRow(notice: notice, now: now,
              onTap: () => openChaoxingNoticeDetail(context, notice,
                courseName: course.displayName)),
          ]),
      ])),
      const SizedBox(height: FluentSpacing.lg),
      const FluentInfoBar(title: '按需读取课程内容',
        message: '作业、签到和通知来自已有记录。章节、资料和学习记录只在你打开对应分类时读取。'),
    ]);
  }

  Widget _works(ChaoxingCourseOverview overview, DateTime now) {
    final works = overview.works;
    if (overview.workEmptyMessage case final message?) {
      return chaoxingDetailPlain(context, message);
    }
    return ChaoxingDetailSection(title: '课程作业', description: overview.workListDescription,
      child: Column(children: [
        for (final work in works) ChaoxingWorkRow(work: work, now: now,
          showCourse: false, onTap: () => openChaoxingWorkDetail(context, work,
            now: now, courseName: course.displayName)),
      ]));
  }
}
