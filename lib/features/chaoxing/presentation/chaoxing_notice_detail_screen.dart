/// 通知独立阅读页：已有收件箱数据渲染，不追加已读写入或详情请求。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_links.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_attachment_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_notice_content.dart';

/// 全模块唯一的通知详情入口。
Future<void> openChaoxingNoticeDetail(BuildContext context, ChaoxingNotice notice, {
  String? courseName,
}) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
  ChaoxingNoticeDetailScreen(notice: notice, courseName: courseName)));

class ChaoxingNoticeDetailScreen extends ConsumerWidget {
  const ChaoxingNoticeDetailScreen({super.key, required this.notice, this.courseName});
  final ChaoxingNotice notice;
  final String? courseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = fluent(context);
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull ??
        ChaoxingSnapshot.empty;
    final now = DateTime.now();
    final course = (courseName ?? '').trim().isNotEmpty
        ? courseName!.trim() : chaoxingCourseNameOf(snapshot, notice.courseId);
    final recipients = chaoxingNoticeRecipientText(notice);
    final related = notice.attachments.isEmpty
        ? chaoxingNoticeRelatedWorks(snapshot, notice) : const [];
    return Scaffold(
      appBar: AppBar(title: const Text('通知详情'), centerTitle: false),
      body: SafeArea(top: false, child: FluentPageBackground(maxContentWidth: 800,
        child: ListView(padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.xl, FluentSpacing.lg, 48), children: [
          ChaoxingDetailHeader(title: notice.title.isEmpty ? '（无标题）' : notice.title,
            tags: [
              if (notice.top) FluentTag(text: '置顶', tone: p.accent,
                background: p.accentSubtle),
              if (!notice.read) FluentTag(text: '未读', tone: p.critical,
                background: p.criticalBg),
            ]),
          const SizedBox(height: FluentSpacing.xl),
          ChaoxingDetailSection(title: '通知信息', child: ChaoxingDetailMetadata(rows: [
            ('发件人', notice.sender.trim().isEmpty ? '学习通' : notice.sender),
            ('时间', chaoxingMomentText(notice.sentAt)),
            if (course.isNotEmpty) ('所属课程', course),
            if (recipients.isNotEmpty) ('收件范围', recipients),
          ])),
          const SizedBox(height: FluentSpacing.xl),
          ChaoxingDetailSection(title: '正文', child: ChaoxingNoticeBody(
            blocks: chaoxingNoticeBlocks(notice.rtfContent),
            paragraphs: chaoxingNoticeParagraphs(notice.content))),
          if (notice.attachments.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.xl),
            ChaoxingDetailSection(title: '附件与关联（${notice.attachments.length}）',
              child: Column(children: [
                for (final attachment in notice.attachments)
                  _attachment(context, ref, snapshot, attachment),
              ])),
          ],
          if (related.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.xl),
            ChaoxingDetailSection(title: '这条通知提到的作业', child: Column(children: [
              for (final work in related) ChaoxingWorkRow(work: work,
                now: now, showCourse: false,
                onTap: () => openChaoxingWorkDetail(context, work, now: now,
                  courseName: course.isEmpty ? null : course)),
            ])),
          ],
          const SizedBox(height: FluentSpacing.xl),
          Text('在这里阅读不会把这条通知标为已读。作业关联可直接查看；允许下载的文件附件可在此预览或保存。'
            '不支持的类型仍可回学习通打开。',
            style: FluentType.caption.copyWith(height: 1.5, color: p.textTertiary)),
        ]))),
    );
  }

  Widget _attachment(BuildContext context, WidgetRef ref, ChaoxingSnapshot snapshot,
      ChaoxingNoticeAttachment attachment) {
    final work = chaoxingNoticeAttachmentWork(snapshot, attachment, notice);
    return ChaoxingNoticeAttachmentRow(
      att: attachment,
      onTap: work != null
          ? () => openChaoxingWorkDetail(context, work, now: DateTime.now(),
              courseName: work.courseName)
          : attachment.canDownloadFile
              ? () => openChaoxingAttachment(context,
                  title: attachment.title,
                  load: () async => (await ref.read(chaoxingRepositoryProvider.future))
                      .downloadNoticeAttachment(notice, attachment))
              : null,
    );
  }
}
