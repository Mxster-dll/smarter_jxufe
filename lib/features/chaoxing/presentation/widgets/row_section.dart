import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';

/// 区块卡：Fluent 标题行 + 内容，外面套 `FluentCard`。
class ChaoxingSectionCard extends StatelessWidget {
  const ChaoxingSectionCard({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.onSeeAll,
    this.seeAllLabel = '查看全部',
  });

  final String title;
  final List<Widget> children;

  /// 标题行右侧的小字/标签（如「12 条」）。
  final Widget? trailing;

  /// 非空时在卡片底部出一行「查看全部（N）」。
  final VoidCallback? onSeeAll;
  final String seeAllLabel;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.fromLTRB(
        FluentSpacing.md,
        FluentSpacing.lg,
        FluentSpacing.md,
        FluentSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // 3px 校红竖条（与全应用节标题同一语法，但字号按卡片档收小）。
              Container(width: 3, height: 14, color: p.accent),
              const SizedBox(width: FluentSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: FluentSpacing.sm),
          ...children,
          if (onSeeAll != null)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: FluentSpacing.xs),
                child: FluentButton(
                  label: seeAllLabel,
                  dense: true,
                  onPressed: onSeeAll,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
