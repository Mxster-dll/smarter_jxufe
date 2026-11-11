/// 课程详情只负责导航与已有快照；各远端分类自己按需取数。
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
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_chapters.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_materials.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_course_study.dart';

Future<void> openChaoxingCourseDetail(BuildContext context, ChaoxingCourse course) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      ChaoxingCourseDetailScreen(course: course)));

enum ChaoxingCourseTab {
  overview('概览'), chapters('章节'), works('作业'), material('资料'),
  study('学习记录'), discuss('讨论');
  const ChaoxingCourseTab(this.label);
  final String label;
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
    final works = snapshot.works.where((w) => w.courseId == course.courseId).toList();
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('课程页'), centerTitle: false),
      body: SafeArea(top: false, child: FluentPageBackground(maxContentWidth: 1000,
        child: ListView(padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.xl, FluentSpacing.lg, 48), children: [
          ChaoxingDetailHeader(title: course.displayName,
            subtitle: [if (course.termLabel.isNotEmpty) course.termLabel,
              '作业 ${works.length} 条'].join(' · ')),
          const SizedBox(height: FluentSpacing.lg),
          FluentSelectorBar(items: [for (final tab in ChaoxingCourseTab.values) tab.label],
            selectedIndex: _tab.index,
            onChanged: (i) => setState(() => _tab = ChaoxingCourseTab.values[i])),
          const SizedBox(height: FluentSpacing.xl),
          switch (_tab) {
            ChaoxingCourseTab.overview => _overview(snapshot, works, now),
            ChaoxingCourseTab.chapters => ChaoxingCourseChapters(course: course),
            ChaoxingCourseTab.works => _works(snapshot, works, now),
            ChaoxingCourseTab.material => ChaoxingCourseMaterials(course: course),
            ChaoxingCourseTab.study => ChaoxingCourseStudyView(course: course),
            ChaoxingCourseTab.discuss => const FluentInfoBar(
              severity: FluentInfoSeverity.warning, title: '讨论话题暂不可读取',
              message: '讨论列表接口返回「你没有权限操作」，且需要独立的 Discuss.circle 会话参数；目前不能确认本课程是否有话题。'
                  '请到学习通查看和参与讨论。'),
          },
        ]))),
    );
  }

  Widget _overview(ChaoxingSnapshot snapshot, List<ChaoxingWork> works, DateTime now) {
    final signs = snapshot.signs.where((s) => s.courseId == course.courseId).toList();
    final notices = snapshot.notices.where((n) => n.courseId == course.courseId).toList();
    final note = chaoxingCourseScanNote(snapshot, course.key);
    final signFailed = snapshot.failedSignCourseKeys.contains(course.key);
    final signCoverage = signFailed ? '本轮没取到，显示上次记录'
        : note.isNotEmpty ? '本轮扫描不完整，记录可能有遗漏' : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ChaoxingDetailSection(
        title: '课程学习工具',
        description: '章节、统计和资料只在你打开时读取；讨论区目前受学习通权限限制。',
        child: Column(children: [
          FluentListRow(
            key: const Key('chaoxingCourseOpenChapters'),
            title: '章节与任务点',
            description: '查看本次可读取章节、完成进度和待完成任务点 · 1 个请求',
            leading: const Icon(Icons.account_tree_outlined),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _tab = ChaoxingCourseTab.chapters),
          ),
          FluentListRow(
            key: const Key('chaoxingCourseOpenStudy'),
            title: '学习记录',
            description: '章节任务、在线学习、课程积分与签到统计 · 按需读取',
            leading: const Icon(Icons.insights_outlined),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _tab = ChaoxingCourseTab.study),
          ),
          FluentListRow(
            key: const Key('chaoxingCourseOpenMaterials'),
            title: '课程资料',
            description: '查看教师上传的课件和资料 · 1 个请求',
            leading: const Icon(Icons.folder_open_outlined),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _tab = ChaoxingCourseTab.material),
          ),
          FluentListRow(
            key: const Key('chaoxingCourseOpenDiscuss'),
            title: '讨论区',
            description: '讨论页面需要独立权限；目前无法读取话题内容',
            leading: const Icon(Icons.forum_outlined),
            trailing: const Icon(Icons.info_outline),
            onTap: () => setState(() => _tab = ChaoxingCourseTab.discuss),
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
          description: '${works.length} 条 · 待做 ${works.where((w) => w.status.isOpen).length} 条',
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _tab = ChaoxingCourseTab.works)),
        ExpansionTile(title: const Text('签到'),
          subtitle: Text('${signs.length} 次${signCoverage.isEmpty ? '' : ' · $signCoverage'}'),
          tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
          children: [
            if (signs.isEmpty) Padding(padding: const EdgeInsets.all(FluentSpacing.lg),
              child: Text(signCoverage.isEmpty ? '这门课没有签到记录' : signCoverage)),
            for (final sign in signs) ChaoxingSignRow(sign: sign, now: now,
              showCourse: false, onTap: () => showChaoxingSignDetail(context, sign,
                now: now, onRefresh: () async {
                  await ref.read(chaoxingControllerProvider.notifier).loadSignDetail(sign);
                }, queryOnOpen: true)),
          ]),
        ExpansionTile(title: const Text('通知'),
          subtitle: Text(snapshot.noticesAvailable ? '${notices.length} 条' : '本轮通知没取到'),
          tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
          children: [
            if (notices.isEmpty) Padding(padding: const EdgeInsets.all(FluentSpacing.lg),
              child: Text(snapshot.noticesAvailable ? '当前收件箱没有这门课的通知' : '通知暂不可用')),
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

  Widget _works(ChaoxingSnapshot snapshot, List<ChaoxingWork> works, DateTime now) {
    final note = chaoxingCourseScanNote(snapshot, course.key);
    if (works.isEmpty) {
      return chaoxingDetailPlain(context, note.isEmpty ? '这门课没有作业记录。' : note);
    }
    final sorted = [...works]..sort((a, b) {
      if (a.status.isOpen != b.status.isOpen) return a.status.isOpen ? -1 : 1;
      return (a.dueAt ?? DateTime(9999)).compareTo(b.dueAt ?? DateTime(9999));
    });
    return ChaoxingDetailSection(title: '课程作业', description: note.isEmpty
        ? '点开作业查看题目、编辑与提交' : note,
      child: Column(children: [
        for (final work in sorted) ChaoxingWorkRow(work: work, now: now,
          showCourse: false, onTap: () => openChaoxingWorkDetail(context, work,
            now: now, courseName: course.displayName)),
      ]));
  }
}
