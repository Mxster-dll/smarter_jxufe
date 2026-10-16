/// 学习通 · 通知详情页（2026-10-11 由弹窗改成独立页；**2026-10-17 照原页面重做**）。
///
/// ## 为什么这一版信息变多了
/// 抓了一次**原页面**（`notice.chaoxing.com/pc/notice/<id>/detail`，198 KB）才发现：
/// 那是个 **SPA 壳**，正文靠 XHR 渲染；而它要的数据 —— 收件箱接口 `getNoticeList`
/// **本来就给了**（`rtf_content` 富文本正文、`attachment` 附件/关联卡片、
/// `toNames`/`toclazzs`/`count_all` 收件范围）。以前我们只解析了
/// title/content/sender/time，所以自己的详情页「比原页面少东西」。
/// 现在按原页面的分区来画：**元信息（含收件范围）→ 正文（富文本块）→ 附件与关联**。
///
/// ## 版面（Fluent · 口径见 `docs/agents/13` §13.10.1）
/// `FluentPageBackground(800)` + ListView：
/// ① 置顶/未读标签 + 28/600 标题；② 元信息卡（发件人 / 时间 / 收件范围）；
/// ③ 正文卡（`chaoxingNoticeBlocks` 拆块：段落 / 图片 / 内嵌页提示；
/// 没有富文本的通知回落 `chaoxingNoticeParagraphs` 的纯文本分段）；
/// ④ 附件与关联（作业/考试类可**跳我们自己的作业详情页**，其余如实说要去学习通看）；
/// ⑤ 「这条通知提到的作业」（只在**没有附件**时兜底：同课程 + 标题包含）；
/// ⑥ 只读脚注。
///
/// ⚠ 附件里的 `url` 指向学习通域内、要会话才能开 —— **不提供直接打开**，
/// 但作业/考试类如果能与我们已扫到的作业对上号，就跳**我们自己的**作业详情页。
/// ⚠ 不做「标记已读」——本模块是只读接入，脚注里如实写。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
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
    final blocks = chaoxingNoticeBlocks(notice.rtfContent);
    final paragraphs = chaoxingNoticeParagraphs(notice.content);
    final recipients = _recipientText(notice);
    // 附件里对得上号的作业（能跳我们自己的作业页）
    final attachmentWorks = <int, ChaoxingWork>{};
    for (var i = 0; i < notice.attachments.length; i++) {
      final w = _matchWork(snapshot, notice.attachments[i], notice);
      if (w != null) attachmentWorks[i] = w;
    }
    // 没有附件时才用「按标题包含」兜底找相关作业（避免两处重复）
    final related = notice.attachments.isEmpty
        ? _relatedWorks(snapshot, notice)
        : const <ChaoxingWork>[];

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
            // ── ① 标签 + 标题 ──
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

            // ── ② 元信息（原页面也把发件人/时间/收件范围放在标题下面）──
            FluentCard(
              padding: const EdgeInsets.all(FluentSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _metaRow(context, '发件人', sender),
                  _metaRow(context, '时间', chaoxingMomentText(notice.sentAt)),
                  if (course.isNotEmpty) _metaRow(context, '所属课程', course),
                  if (recipients.isNotEmpty) _metaRow(context, '收件范围', recipients),
                ],
              ),
            ),
            const SizedBox(height: FluentSpacing.xl),

            // ── ③ 正文 ──
            FluentCard(
              padding: const EdgeInsets.all(FluentSpacing.lg),
              child: blocks.isNotEmpty
                  ? _richBody(context, blocks)
                  : (paragraphs.isEmpty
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
                          )),
            ),

            // ── ④ 附件与关联（原页面右侧那一栏 `attachItem`）──
            if (notice.attachments.isNotEmpty) ...[
              const SizedBox(height: FluentSpacing.xl),
              Text(
                '附件与关联（${notice.attachments.length}）',
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: FluentSpacing.sm),
              FluentCard(
                padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
                child: Column(
                  children: [
                    for (var i = 0; i < notice.attachments.length; i++)
                      _attachmentRow(
                        context,
                        notice.attachments[i],
                        attachmentWorks[i],
                      ),
                  ],
                ),
              ),
            ],

            // ── ⑤ 相关作业（没有附件时的兜底：同课程 + 标题包含）──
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

            // ── ⑥ 脚注 ──
            Text(
              '只读接入：正文与附件来自学习通收件箱接口，**本页不会把这条通知标为已读**。'
              '附件地址在学习通域内、要会话才能打开，所以这里只列清单。',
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

  /// 富文本正文：段落（16 间距）/ 图片 / 内嵌页提示。
  Widget _richBody(BuildContext context, List<ChaoxingNoticeBlock> blocks) {
    final p = fluent(context);
    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      if (i > 0) children.add(const SizedBox(height: FluentSpacing.lg));
      final b = blocks[i];
      switch (b) {
        case ChaoxingNoticeText(:final text):
          children.add(
            Text(
              text,
              style: FluentType.body.copyWith(height: 1.6, color: p.textPrimary),
            ),
          );
        case ChaoxingNoticeImage(:final url):
          children.add(
            ClipRRect(
              borderRadius: FluentRadius.controlAll,
              child: Image.network(
                url,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Text(
                  '（一张图片没能加载 —— 学习通图片有时要会话，回学习通看原图）',
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : const SizedBox(
                        height: 120,
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
              ),
            ),
          );
        case ChaoxingNoticeEmbed():
          children.add(
            Row(
              children: [
                Icon(Icons.web_asset_outlined, size: 16, color: p.textTertiary),
                const SizedBox(width: FluentSpacing.sm),
                Expanded(
                  child: Text(
                    '这条通知里嵌了一个页面（要学习通会话），App 里打不开。',
                    style: FluentType.caption.copyWith(color: p.textTertiary),
                  ),
                ),
              ],
            ),
          );
      }
    }
    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  /// 一行附件 / 关联卡片。
  Widget _attachmentRow(
    BuildContext context,
    ChaoxingNoticeAttachment att,
    ChaoxingWork? work,
  ) {
    final p = fluent(context);
    final title = att.title.isEmpty ? (att.isWorkLike ? '（未命名作业）' : '（未命名附件）') : att.title;
    final sub = [
      if (att.kind.isNotEmpty) att.kind,
      if (att.summary.isNotEmpty) att.summary,
      if (work == null) '要回学习通里打开' else '点开看作业详情',
    ].join(' · ');
    return FluentTappableRow(
      onTap: work == null
          ? null
          : () => openChaoxingWorkDetail(
              context,
              work,
              now: DateTime.now(),
              courseName: work.courseName,
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            att.isWorkLike ? Icons.assignment_outlined : Icons.attach_file,
            size: 18,
            color: att.isWorkLike ? p.accent : p.textTertiary,
          ),
          const SizedBox(width: FluentSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(sub, style: FluentType.caption.copyWith(color: p.textTertiary)),
              ],
            ),
          ),
          if (work != null)
            Icon(Icons.chevron_right, size: 18, color: p.textTertiary),
        ],
      ),
    );
  }

  /// 收件范围人话（原页面把它放在「收件人」那一栏）。
  String _recipientText(ChaoxingNotice notice) {
    final parts = <String>[
      if (notice.recipientNames.isNotEmpty) notice.recipientNames.join('、'),
      if (notice.recipientClasses.isNotEmpty) notice.recipientClasses.join('、'),
      if (notice.receiverCount > 0)
        '已读 ${notice.readCount}/${notice.receiverCount}',
    ];
    return parts.join(' · ');
  }

  /// 附件里的「作业 / 考试」能不能对上我们已扫到的作业（标题相等或包含 + 同课程）。
  ChaoxingWork? _matchWork(
    ChaoxingSnapshot snapshot,
    ChaoxingNoticeAttachment att,
    ChaoxingNotice notice,
  ) {
    if (!att.isWorkLike || att.title.trim().isEmpty) return null;
    final title = chaoxingCleanText(att.title);
    final courseId = att.courseId.isNotEmpty ? att.courseId : notice.courseId;
    for (final w in snapshot.works) {
      if (courseId.isNotEmpty && w.courseId != courseId) continue;
      final wt = chaoxingCleanText(w.title);
      if (wt.isNotEmpty && (title.contains(wt) || wt.contains(title))) return w;
    }
    return null;
  }

  /// 「这条通知提到的作业」（没有附件时的兜底）：**同课程** + 通知标题里含该作业标题。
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
