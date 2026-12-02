import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';

class ChaoxingCourseStudyView extends ConsumerWidget {
  const ChaoxingCourseStudyView({super.key, required this.course});
  final ChaoxingCourse course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final study = ref.watch(chaoxingCourseStudyProvider(course.courseId));
    return study.when(
      loading: () => chaoxingDetailLoading(context, '正在读取课程统计…（5个统计请求）'),
      error: (e, _) => chaoxingDetailError(
        context,
        '学习记录没取到',
        e,
        () => ref.invalidate(chaoxingCourseStudyProvider(course.courseId)),
      ),
      data: (data) => _studyView(context, data),
    );
  }

  Widget _studyView(BuildContext context, ChaoxingCourseStudy data) {
    final p = fluent(context);
    if (!data.hasData) {
      return chaoxingDetailPlain(context, '学习记录页里没有可解析的统计卡。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.remindText.isNotEmpty) ...[
          FluentCard(
            padding: const EdgeInsets.all(FluentSpacing.lg),
            child: FluentInfoBar(
              severity: FluentInfoSeverity.informational,
              title: '智能提醒',
              message: data.remindText,
            ),
          ),
          const SizedBox(height: FluentSpacing.md),
        ],
        for (var i = 0; i < data.cards.length; i++) ...[
          if (i > 0) const SizedBox(height: FluentSpacing.md),
          _studyCard(context, data.cards[i]),
        ],
        if (data.unavailableCards.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.md),
          FluentInfoBar(
            severity: FluentInfoSeverity.warning,
            title: '部分统计没取到',
            message: data.unavailableCards.map((card) => card.title).join('、'),
          ),
        ],
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '统计已从学习通读取，页面上的空占位不作为数据。'
          '${data.headerText.isEmpty ? '' : ' ${data.headerText}。'}'
          '没有活动的指标可能为 0；未读取到的数据会单独说明。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  /// 近 N 天的小柱状图（`weekPv` 那种序列）。零值也画一条 2px 底线，免得看起来像缺数据。
  Widget _sparkBars(BuildContext context, ChaoxingStudyCard card) {
    final p = fluent(context);
    final maxV = card.series.fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < card.series.length; i++) ...[
                if (i > 0) const SizedBox(width: FluentSpacing.xs),
                Expanded(
                  child: Tooltip(
                    message:
                        '${i < card.seriesLabels.length ? card.seriesLabels[i] : '第 ${i + 1} 天'}：'
                        '${card.series[i]} 次',
                    child: Container(
                      height: card.series[i] <= 0
                          ? 2
                          : (44 * card.series[i] / maxV).clamp(4, 44),
                      decoration: BoxDecoration(
                        color: card.series[i] <= 0 ? p.controlSecondary : p.accent,
                        borderRadius: FluentRadius.controlAll,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.xs),
        Text(
          card.seriesLabels.isEmpty
              ? '近 ${card.series.length} 天'
              : '${card.seriesLabels.first} → ${card.seriesLabels.last}',
          style: FluentType.caption.copyWith(color: p.textTertiary),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('查看每日数据', style: FluentType.body.copyWith(color: p.textPrimary)),
          children: [
            for (var i = 0; i < card.series.length; i++)
              Padding(padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
                child: Text('${i < card.seriesLabels.length ? card.seriesLabels[i] : '第 ${i + 1} 天'}：'
                  '${card.series[i]} 次', style: FluentType.body.copyWith(color: p.textSecondary))),
          ],
        ),
      ],
    );
  }

  Widget _studyCard(BuildContext context, ChaoxingStudyCard card) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: FluentSpacing.md,
            runSpacing: FluentSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(card.title,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
              if (card.detailText.isNotEmpty)
                Text(card.detailText,
                  style: FluentType.caption.copyWith(color: p.textTertiary)),
            ],
          ),
          if (card.chartValue.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Wrap(
              spacing: FluentSpacing.sm,
              runSpacing: FluentSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(
                  card.chartValue,
                  style: FluentType.title.copyWith(color: p.accent),
                ),
                if (card.chartLabel.isNotEmpty) ...[
                  const SizedBox(width: FluentSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      card.chartLabel,
                      style: FluentType.caption.copyWith(color: p.textTertiary),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (card.series.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            _sparkBars(context, card),
          ],
          if (card.metrics.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            // ⚠ 用户 2026-10-17：「我希望全都显示」—— 指标一个不筛，全平铺；
            // 中文标签表里没有的字段用**原始键名**显示，并标「原始」以示区别。
            Wrap(
              spacing: FluentSpacing.lg,
              runSpacing: FluentSpacing.md,
              children: [
                for (final m in card.metrics)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 84),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.display,
                          style: FluentType.bodyStrong.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: FluentSpacing.xs),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                m.label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: FluentType.caption.copyWith(
                                  color: p.textTertiary,
                                ),
                              ),
                            ),
                            if (m.raw) ...[
                              const SizedBox(width: FluentSpacing.xs),
                              Text(
                                '原始',
                                style: FluentType.caption.copyWith(
                                  color: p.textTertiary,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (card.rankText.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Text(
              card.rankText,
              style: FluentType.caption.copyWith(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

}
