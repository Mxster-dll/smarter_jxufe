import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';

/// 段落与富文本保持原顺序，纯文本回落也保留段间距。
class ChaoxingNoticeBody extends StatelessWidget {
  const ChaoxingNoticeBody({super.key, required this.blocks, required this.paragraphs});
  final List<ChaoxingNoticeBlock> blocks;
  final List<String> paragraphs;
  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    if (blocks.isEmpty) {
      return SelectionArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: paragraphs.isEmpty ? [const Text('这条通知没有正文。')] : [
          for (var i = 0; i < paragraphs.length; i++) ...[
            if (i > 0) const SizedBox(height: FluentSpacing.lg),
            Text(paragraphs[i], style: FluentType.body.copyWith(height: 1.6, color: p.textPrimary)),
          ],
        ]));
    }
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
                cacheWidth: (MediaQuery.sizeOf(context).width *
                    MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 2400),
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

}

class ChaoxingNoticeAttachmentRow extends StatelessWidget {
  const ChaoxingNoticeAttachmentRow({super.key, required this.att, this.onTap});
  final ChaoxingNoticeAttachment att;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final title = att.title.isEmpty ? (att.isWorkLike ? '（未命名作业）' : '（未命名附件）') : att.title;
    final sub = [
      if (att.kind.isNotEmpty) att.kind,
      if (att.summary.isNotEmpty) att.summary,
      if (att.cloudDownloadForbidden) '发件人禁止下载'
       else if (onTap != null && att.isWorkLike) '点开看作业详情'
       else if (att.canDownloadFile && onTap != null) '点开预览或下载'
       else if (onTap == null) '当前附件类型暂不支持下载',
    ].join(' · ');
    return FluentTappableRow(
      onTap: onTap,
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
          if (onTap != null)
            Icon(Icons.chevron_right, size: 18, color: p.textTertiary),
        ],
      ),
    );
  }

}

  /// 收件范围人话（原页面把它放在「收件人」那一栏）。
  String chaoxingNoticeRecipientText(ChaoxingNotice notice) {
    final parts = <String>[
      if (notice.recipientNames.isNotEmpty) notice.recipientNames.join('、'),
      if (notice.recipientClasses.isNotEmpty) notice.recipientClasses.join('、'),
      if (notice.receiverCount > 0)
        '已读 ${notice.readCount}/${notice.receiverCount}',
    ];
    return parts.join(' · ');
  }
