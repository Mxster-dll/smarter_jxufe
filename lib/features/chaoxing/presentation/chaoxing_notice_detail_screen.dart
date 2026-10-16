/// 学习通 · 通知详情页（2026-10-11 立 · 由弹窗改成独立页 + Fluent 重做）。
///
/// 用户原话：「我希望点击作业/通知后不要显示浮窗，而是显示一个独立页面」。
///
/// 版面（Fluent · 口径见 `docs/agents/13` §13.10）：`FluentPageBackground(800)` +
/// ListView —— ① 头部（置顶/未读标签 + 28/600 标题 + 发件人 · 绝对时刻 · 所属课程）
/// ② 正文卡（`SelectableText`，**保留段落只 `trim()`** —— 用 `chaoxingCleanText`
/// 收拢空白会把整篇压成一行，读不了）③ **相关作业**（能匹配上才出现：同课程 + 通知标题
/// 里含该作业标题 —— 与 `chaoxingNoticeWorkHints` 同一套包含关系口径）→ 点进作业详情页
/// ④ 只读脚注。
///
/// ⚠ 不提供「在学习通里打开」：`ChaoxingNotice.detailPath` 依赖学习通会话 Cookie，
/// 外链打开只会落到登录页（见 `domain/chaoxing_notice.dart` 的口径）。
/// ⚠ 不做「标记已读」——本模块是只读接入，脚注里如实写。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';

/// 打开通知详情页（**全模块唯一入口**：主页「通知消息」区块、「通知里的作业提醒」卡
/// 与「全部通知」页都用它，别再自己 `Navigator.push`）。
Future<void> openChaoxingNoticeDetail(
  BuildContext context,
  ChaoxingNotice notice, {
  String? courseName,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChaoxingNoticeDetailScreen(
        notice: notice,
        courseName: courseName,
      ),
    ),
  );
}

/// 通知详情页。
class ChaoxingNoticeDetailScreen extends ConsumerWidget {
  const ChaoxingNoticeDetailScreen({
    super.key,
    required this.notice,
    this.courseName,
  });

  final ChaoxingNotice notice;

  /// 调用方手上有更准的课程名就传进来（否则本页从快照里查）。
  final String? courseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = fluent(context);
    final snapshot =
        ref.watch(chaoxingControllerProvider).valueOrNull ??
        ChaoxingSnapshot.empty;
    final now = DateTime.now();
    final sender = notice.sender.trim().isEmpty ? '学习通' : notice.sender;
    final course = (courseName ?? '').trim().isNotEmpty
        ? courseName!.trim()
        : chaoxingCourseNameOf(snapshot, notice.courseId);
    final body = notice.content.trim();
    final paragraphs = chaoxingNoticeParagraphs(body);
    final related = _relatedWorks(snapshot, notice);

    return Scaffold(
      appBar: AppBar(title: const Text('通知详情'), centerTitle: false),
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
            // ── ① 头部 ──
            if (notice.top || !notice.read)
              Padding(
                padding: const EdgeInsets.only(bottom: FluentSpacing.md),
                child: Wrap(
                  spacing: FluentSpacing.sm,
                  children: [
                    if (notice.top)
                      FluentTag(text: '置顶', tone: p.accent, background: p.accentSubtle),
                    if (!notice.read)
                      FluentTag(
                        text: '未读',
                        tone: p.critical,
                        background: p.criticalBg,
                      ),
                  ],
                ),
              ),
            Text(
              notice.title.isEmpty ? '（无标题）' : notice.title,
              style: FluentType.title.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: FluentSpacing.md),
            // 元信息用**行式 label/value**（与作业详情页同一套语法）：比一排图标+文字
            // 更好扫，也保住了「所属课程」这个标签（守卫与用户都认这个说法）。
            FluentCard(
              padding: const EdgeInsets.all(FluentSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _metaRow(context, '发件人', sender),
                  _metaRow(context, '时间', chaoxingMomentText(notice.sentAt)),
                  if (course.isNotEmpty) _metaRow(context, '所属课程', course),
                ],
              ),
            ),
            const SizedBox(height: FluentSpacing.xl),

            // ── ② 正文：**逐段渲染**（段间距 16）──
            // ⚠ 超星正文用**单个 `\r`** 分段（实测：`\r\n` / `\n` 各 0 个），而 Flutter 只把
            // `\r` 当一次普通换行 → 段落之间只隔一行，整篇糊成一片（用户 2026-10-16：
            // 「通知分段不明显，阅读困难，我希望增大段间距」）。所以按 `chaoxingNoticeParagraphs`
            // 拆段后**每段一个 Text**，段间给固定的 `FluentSpacing.lg`(16)；
            // 外层 `SelectionArea` 保住「整篇可选中复制」（比原来单块 `SelectableText` 覆盖面更大）。
            FluentCard(
              padding: const EdgeInsets.all(FluentSpacing.lg),
              child: paragraphs.isEmpty
                  ? Text(
                      '这条通知没有正文。',
                      style: FluentType.body.copyWith(color: p.textTertiary),
                    )
                  : SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < paragraphs.length; i++) ...[
                            if (i > 0) const SizedBox(height: FluentSpacing.lg),
                            Text(
                              paragraphs[i],
                              style: FluentType.body.copyWith(
                                height: 1.6,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),

            // ── ③ 相关作业（匹配得上才画）──
            if (related.isNotEmpty) ...[
              const SizedBox(height: FluentSpacing.xl),
              Text(
                '这条通知提到的作业',
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: FluentSpacing.sm),
              FluentCard(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Column(
                  children: [
                    for (final work in related)
                      ChaoxingWorkRow(
                        work: work,
                        now: now,
                        // 课程名已在头部与元信息里出现，行内不再重复。
                        showCourse: false,
                        onTap: () => openChaoxingWorkDetail(
                          context,
                          work,
                          now: now,
                          courseName: course.isEmpty ? null : course,
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: FluentSpacing.xl),

            // ── ④ 脚注 ──
            Text(
              '只读接入：正文来自学习通收件箱接口，**本页不会把这条通知标为已读**，'
              '也不提供「在学习通里打开」（那需要学习通会话 Cookie，外链只会落到登录页）。',
              style: FluentType.caption.copyWith(
                height: 1.4,
                color: p.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 「这条通知提到的作业」：**同课程** + 通知标题里含该作业标题。
  ///
  /// 口径与 `chaoxingNoticeWorkHints`（主页「通知里的作业提醒」）一致 —— 老师发布作业时
  /// 平台自动发的通知标题形如 `作业:《课程名》作业标题`，所以「标题包含」就是那条线索。
  /// ⚠ 课程 id 认不出时**不猜**（跨课程的同名标题会误配）。
  List<ChaoxingWork> _relatedWorks(ChaoxingSnapshot snapshot, ChaoxingNotice notice) {
    if (notice.courseId.isEmpty) return const [];
    final title = chaoxingCleanText(notice.title);
    if (title.isEmpty) return const [];
    return [
      for (final work in snapshot.works)
        if (work.courseId == notice.courseId &&
            work.title.trim().isNotEmpty &&
            title.contains(work.title.trim()))
          work,
    ];
  }
}

/// 详情页的元信息行（label 固定宽度 + 值可换行）。
Widget _metaRow(BuildContext context, String label, String value) {
  final p = fluent(context);
  return Padding(
    padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: FluentType.caption.copyWith(color: p.textTertiary),
          ),
        ),
        Expanded(
          child: Text(value, style: FluentType.body.copyWith(color: p.textPrimary)),
        ),
      ],
    ),
  );
}
