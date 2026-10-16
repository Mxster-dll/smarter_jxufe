/// 学习通 · **课程页**（用户 2026-10-17：「每个课程都有一个这个页面，我希望你针对这个页面做可视化」）。
///
/// ## 这一页画什么、数据从哪来
/// 用户给的是 mooc2 课程页壳
/// （`mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu?courseid=…&clazzid=…&cpi=…&enc=…&pageHeader=…`）——
/// 它是个 **100 KB 的壳**（`pageHeader` 只决定 JS 高亮哪个 tab，服务端 HTML 完全一样），
/// 页内用 `data-url` 登记了 10 个 tab 的数据地址。本页把它们**合成一张可视化**：
///
/// | 区块 | 数据来源 | 成本 |
/// |---|---|---|
/// | 头部：课程名 / 学期 / **任务点总进度环** | 章节页的章汇总 | 0 |
/// | **章节与任务点**：章进度条 + 每节「N 个待完成任务点」 | `/mooc2-ans/mycourse/studentcourse`（HTML） | **1 请求**（进页面自动取） |
/// | 作业：待做 / 已完成 + 点进作业详情 | 已取到的快照按 courseId 过滤 | 0 |
/// | 签到：最近几条 + 状态 | 同上 | 0 |
/// | 通知：这门课的通知 | 同上 | 0 |
///
/// ⚠ **两条如实口径**（都写在页面上，别让人误会）：
/// ① 学习通那一页**一次只返回一章** —— 所以「章节与任务点」是**本次拿到的那一章**；
/// ② 「任务点没做完」正是作业被学习通拦下的原因（`/work/isExpire` 回「章节任务点未完成 N%」），
/// 所以这一页同时是**门控的解释**。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';

/// 打开课程页（**全模块唯一入口**：课程列表的「课程页」按钮走它）。
Future<void> openChaoxingCourseDetail(
  BuildContext context,
  ChaoxingCourse course,
) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChaoxingCourseDetailScreen(course: course),
    ),
  );
}

/// 课程页：章节/任务点进度 + 这门课的作业 / 签到 / 通知。
class ChaoxingCourseDetailScreen extends ConsumerWidget {
  const ChaoxingCourseDetailScreen({super.key, required this.course});

  final ChaoxingCourse course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = fluent(context);
    final snapshot =
        ref.watch(chaoxingControllerProvider).valueOrNull ??
        ChaoxingSnapshot.empty;
    final works = [
      for (final w in snapshot.works)
        if (w.courseId == course.courseId) w,
    ];
    final signs = [
      for (final s in snapshot.signs)
        if (s.courseId == course.courseId) s,
    ];
    final notices = [
      for (final n in snapshot.notices)
        if (n.courseId == course.courseId) n,
    ];
    final todo = works.where((w) => w.status.isOpen).toList()
      ..sort((a, b) {
        final x = a.dueAt, y = b.dueAt;
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      });
    final progress = ref.watch(
      chaoxingCourseProgressProvider(course.courseId),
    );
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: const Text('课程页'), centerTitle: false),
      body: FluentPageBackground(
        maxContentWidth: 800,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            FluentSpacing.lg,
            FluentSpacing.xl,
            FluentSpacing.lg,
            48,
          ),
          children: [
            // ── ① 头部：课程名 + 学期 + 任务点总进度 ──
            Text(
              course.displayName,
              style: FluentType.title.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: FluentSpacing.sm),
            Text(
              [
                if (course.termLabel.isNotEmpty) course.termLabel,
                '作业 ${works.length} 条',
                if (todo.isNotEmpty) '待做 ${todo.length} 条',
                if (signs.isNotEmpty) '签到 ${signs.length} 次',
              ].join(' · '),
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
            const SizedBox(height: FluentSpacing.lg),

            // ── ② 章节与任务点（进页面自动取，1 请求）──
            progress.when(
              loading: () => FluentCard(
                padding: const EdgeInsets.all(FluentSpacing.lg),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: FluentSpacing.md),
                    Expanded(
                      child: Text(
                        '正在取章节与任务点进度…（1 个请求）',
                        style: FluentType.body.copyWith(color: p.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
              error: (e, _) => FluentCard(
                padding: const EdgeInsets.all(FluentSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FluentInfoBar(
                      severity: FluentInfoSeverity.warning,
                      title: '章节进度没取到',
                      message: friendlyErrorText(e),
                    ),
                    const SizedBox(height: FluentSpacing.md),
                    FluentButton(
                      label: '重试',
                      dense: true,
                      onPressed: () => ref.invalidate(
                        chaoxingCourseProgressProvider(course.courseId),
                      ),
                    ),
                  ],
                ),
              ),
              data: (data) => _progressView(context, ref, data),
            ),

            // ── ③ 作业 ──
            const SizedBox(height: FluentSpacing.md),
            _sectionTitle(context, '作业（${works.length}）'),
            const SizedBox(height: FluentSpacing.sm),
            if (works.isEmpty)
              FluentCard(
                padding: const EdgeInsets.all(FluentSpacing.lg),
                child: Text(
                  '这门课没有作业记录。',
                  style: FluentType.body.copyWith(color: p.textTertiary),
                ),
              )
            else
              FluentCard(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Column(
                  children: [
                    for (final w in [...todo, ...works.where((x) => !x.status.isOpen)])
                      ChaoxingWorkRow(
                        work: w,
                        now: now,
                        showCourse: false,
                        onTap: () => openChaoxingWorkDetail(
                          context,
                          w,
                          now: now,
                          courseName: course.displayName,
                        ),
                      ),
                  ],
                ),
              ),

            // ── ④ 签到 ──
            if (signs.isNotEmpty) ...[
              const SizedBox(height: FluentSpacing.lg),
              _sectionTitle(context, '签到（${signs.length}）'),
              const SizedBox(height: FluentSpacing.sm),
              FluentCard(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Column(
                  children: [
                    for (final s in signs.take(6))
                      ChaoxingSignRow(sign: s, now: now, showCourse: false),
                  ],
                ),
              ),
            ],

            // ── ⑤ 通知 ──
            if (notices.isNotEmpty) ...[
              const SizedBox(height: FluentSpacing.lg),
              _sectionTitle(context, '这门课的通知（${notices.length}）'),
              const SizedBox(height: FluentSpacing.sm),
              FluentCard(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Column(
                  children: [
                    for (final n in notices.take(5))
                      ChaoxingNoticeRow(
                        notice: n,
                        now: now,
                        onTap: () => openChaoxingNoticeDetail(
                          context,
                          n,
                          courseName: course.displayName,
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: FluentSpacing.xl),
            // ── ⑥ 脚注：只读 + 两条如实口径 ──
            Text(
              '只读接入：章节与任务点进度来自学习通课程页（进这一页取一次，1 个请求）。'
              '⚠ 学习通那一页一次只返回一章，所以上面是本次拿到的那一章；'
              '「待完成任务点」与作业能否打开直接相关 —— 任务点没做完，学习通会拦住对应作业。',
              style: FluentType.caption.copyWith(
                height: 1.45,
                color: p.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final p = fluent(context);
    return Text(text, style: FluentType.bodyStrong.copyWith(color: p.textPrimary));
  }

  /// 章节与任务点：总进度环 + 每章进度条 + 节列表。
  Widget _progressView(
    BuildContext context,
    WidgetRef ref,
    ChaoxingCourseProgress data,
  ) {
    final p = fluent(context);
    if (!data.hasData) {
      return FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: Text(
          '学习通这一页没有给出可解析的章节（可能是空的目录）。',
          style: FluentType.body.copyWith(color: p.textTertiary),
        ),
      );
    }
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 总进度环（这一章或这几章的任务点完成度）
              SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: CircularProgressIndicator(
                        value: data.percent / 100,
                        strokeWidth: 6,
                        backgroundColor: p.controlSecondary,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          data.percent >= 100 ? p.success : p.accent,
                        ),
                      ),
                    ),
                    Text(
                      '${data.percent}%',
                      style: FluentType.bodyStrong.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FluentSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '任务点进度',
                      style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                    ),
                    const SizedBox(height: FluentSpacing.xs),
                    Text(
                      '已完成 ${data.donePoints} / ${data.totalPoints}'
                      '${data.pendingSections.isEmpty ? ' · 都做完了' : ' · 还有 ${data.pendingSections.length} 节有未完成任务点'}',
                      style: FluentType.caption.copyWith(color: p.textTertiary),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('chaoxingRefreshCourseProgress'),
                tooltip: '重新取章节进度（1 个请求）',
                icon: Icon(Icons.refresh, size: 18, color: p.textTertiary),
                onPressed: () => ref.invalidate(
                  chaoxingCourseProgressProvider(course.courseId),
                ),
              ),
            ],
          ),
          const SizedBox(height: FluentSpacing.lg),
          for (var i = 0; i < data.chapters.length; i++) ...[
            if (i > 0) const SizedBox(height: FluentSpacing.lg),
            _chapterTile(context, data.chapters[i]),
          ],
        ],
      ),
    );
  }

  /// 一章：章名 + X/Y + 进度条 + 节列表。
  Widget _chapterTile(BuildContext context, ChaoxingChapter chapter) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                chapter.display,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
            ),
            const SizedBox(width: FluentSpacing.sm),
            FluentTag(
              text: chapter.complete
                  ? '已完成'
                  : '${chapter.donePoints}/${chapter.totalPoints}',
              tone: chapter.complete ? p.success : p.textSecondary,
              background: chapter.complete ? p.successBg : p.controlSecondary,
            ),
          ],
        ),
        const SizedBox(height: FluentSpacing.sm),
        // 进度条（4px 圆角，Fluent 口径；不用 Material 的 LinearProgressIndicator 以免两套观感）
        ClipRRect(
          borderRadius: FluentRadius.controlAll,
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                Expanded(
                  flex: chapter.percent <= 0 ? 0 : chapter.percent,
                  child: Container(color: chapter.complete ? p.success : p.accent),
                ),
                Expanded(
                  flex: 100 - chapter.percent <= 0 ? 0 : 100 - chapter.percent,
                  child: Container(color: p.controlSecondary),
                ),
              ],
            ),
          ),
        ),
        if (chapter.sections.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.sm),
          for (final s in chapter.sections)
            Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    s.cleared ? Icons.check_circle_outline : Icons.circle_outlined,
                    size: 16,
                    color: s.cleared ? p.success : p.cautionDeep,
                  ),
                  const SizedBox(width: FluentSpacing.sm),
                  Expanded(
                    child: Text(
                      s.display,
                      style: FluentType.body.copyWith(color: p.textPrimary),
                    ),
                  ),
                  if (!s.cleared)
                    Text(
                      '${s.pendingPoints} 个待完成',
                      style: FluentType.caption.copyWith(color: p.cautionDeep),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
