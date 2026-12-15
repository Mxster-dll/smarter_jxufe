import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_display.dart';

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
        children: paragraphs.isEmpty ? [const Text(chaoxingNoticeBodyEmptyMessage)] : [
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
                    chaoxingNoticeEmbedMessage,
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
  const ChaoxingNoticeAttachmentRow({super.key, required this.att, required this.display, this.onTap});
  final ChaoxingNoticeAttachment att;
  final ChaoxingNoticeAttachmentDisplay display;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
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
                  display.title,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(display.subtitle, style: FluentType.caption.copyWith(color: p.textTertiary)),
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
