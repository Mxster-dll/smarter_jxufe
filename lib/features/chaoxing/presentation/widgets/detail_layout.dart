import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/design/app_states.dart';

Widget chaoxingDetailLoading(BuildContext context, String message) =>
    FluentCard(child: AppLoadingState(message: message, compact: true));

Widget chaoxingDetailError(BuildContext context, String title, Object error,
    VoidCallback onRetry) => FluentCard(child: AppErrorState(
      error: error, title: title, onRetry: onRetry, compact: true));

Widget chaoxingDetailPlain(BuildContext context, String message) =>
    FluentCard(child: AppEmptyState(message: message, compact: true));

/// 三个详情页共用的阅读头部，标签与副标题在窄面板自然换行。
class ChaoxingDetailHeader extends StatelessWidget {
  const ChaoxingDetailHeader({super.key, required this.title,
    this.subtitle = '', this.tags = const []});

  final String title;
  final String subtitle;
  final List<Widget> tags;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (tags.isNotEmpty) ...[
        Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm,
          children: tags),
        const SizedBox(height: FluentSpacing.md),
      ],
      Semantics(header: true, child: Text(title,
        style: FluentType.title.copyWith(color: p.textPrimary))),
      if (subtitle.isNotEmpty) ...[
        const SizedBox(height: FluentSpacing.sm),
        Text(subtitle, style: FluentType.body.copyWith(color: p.textSecondary)),
      ],
    ]);
  }
}

/// 标题位于卡片外，让连续阅读与辅助信息具有清晰层次。
class ChaoxingDetailSection extends StatelessWidget {
  const ChaoxingDetailSection({super.key, required this.title,
    required this.child, this.description, this.action});

  final String title;
  final String? description;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm, children: [
        Semantics(header: true, child: Text(title,
          style: FluentType.bodyStrong.copyWith(color: p.textPrimary))),
        ?action,
      ]),
      if (description != null) ...[
        const SizedBox(height: FluentSpacing.xs),
        Text(description!, style: FluentType.caption.copyWith(color: p.textSecondary)),
      ],
      const SizedBox(height: FluentSpacing.sm),
      FluentCard(padding: const EdgeInsets.all(FluentSpacing.lg), child: child),
    ]);
  }
}

/// 元信息在窄面板纵排，在宽面板使用可换行的标签/值两列。
class ChaoxingDetailMetadata extends StatelessWidget {
  const ChaoxingDetailMetadata({super.key, required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return LayoutBuilder(builder: (context, constraints) {
      final stacked = constraints.maxWidth < Breakpoints.tight;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: FluentSpacing.md),
          if (stacked)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(rows[i].$1, style: FluentType.caption.copyWith(color: p.textTertiary)),
              const SizedBox(height: FluentSpacing.xs),
              Text(rows[i].$2, style: FluentType.body.copyWith(color: p.textPrimary)),
            ])
          else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 88, child: Text(rows[i].$1,
                style: FluentType.caption.copyWith(color: p.textTertiary))),
              Expanded(child: Text(rows[i].$2,
                style: FluentType.body.copyWith(color: p.textPrimary))),
            ]),
        ],
      ]);
    });
  }
}
