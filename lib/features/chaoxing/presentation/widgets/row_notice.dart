import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

/// 一条通知。[onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 详情弹窗。
class ChaoxingNoticeRow extends StatelessWidget {
  const ChaoxingNoticeRow({
    super.key,
    required this.notice,
    required this.now,
    this.snippetLength = 80,
    this.onTap,
  });

  final ChaoxingNotice notice;
  final DateTime now;
  final int snippetLength;

  /// 点击看详情（主页区块与「全部通知」页都传）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final sender = notice.sender.trim().isEmpty ? '学习通' : notice.sender;
    final snippet = chaoxingNoticeSnippet(notice.content, max: snippetLength);
    return FluentTappableRow(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 未读圆点：Fluent 的 attention dot（读过的画成透明占位，保持左对齐不跳）。
          Padding(
            padding: const EdgeInsets.only(top: 6, right: FluentSpacing.sm),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: notice.read ? Colors.transparent : p.critical,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (notice.top) ...[
                      FluentTag(text: '置顶', tone: p.accent),
                      const SizedBox(width: FluentSpacing.sm),
                    ],
                    Expanded(
                      child: Text(
                        notice.title.isEmpty ? '（无标题）' : notice.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: (notice.read
                                ? FluentType.body
                                : FluentType.bodyStrong)
                            .copyWith(color: p.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(
                  '$sender · ${chaoxingTimeText(notice.sentAt, now)}',
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
                if (snippet.isNotEmpty) ...[
                  const SizedBox(height: FluentSpacing.xs),
                  Text(
                    snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FluentType.caption.copyWith(
                      height: 1.35,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: p.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
