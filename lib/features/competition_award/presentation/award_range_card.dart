/// 竞赛奖励 · 「统计时间范围」卡（页面第一张）。
///
/// 这是本功能的**主控**：用户 2026-09-17 口径「时间范围不是按学年，而是手动选择
/// 时间范围」→ 起止日期手选、按日筛选获奖记录再合计（口径实现只在
/// `award_calc.dart`，本卡不自己算钱）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';

import '../domain/award_calc.dart';
import '../domain/award_range.dart';
import 'award_common.dart';

String _presetLabel(AwardRangePreset preset) => switch (preset) {
  AwardRangePreset.currentTerm => '本学期',
  AwardRangePreset.currentYear => '本学年',
  AwardRangePreset.recentYear => '近一年',
  AwardRangePreset.all => '全部',
};

class AwardRangeCard extends StatelessWidget {
  const AwardRangeCard({
    super.key,
    required this.range,
    required this.outcome,
    required this.now,
    required this.terms,
    required this.onChanged,
    required this.onDivideTeamSizeChanged,
  });

  /// 当前区间；null = 不筛日期（全部计入）。
  final AwardDateRange? range;

  final CompetitionAwardOutcome outcome;

  /// 注入「今天」（预设区间与日期选择器的起点；测试也用它固定结果）。
  final DateTime now;

  /// 校历学期快照 —— 「本学期」预设取它的真实起止。
  final List<WxSemesterArrangement> terms;

  final ValueChanged<AwardDateRange?> onChanged;

  /// 团体赛的除法开关（用户 2026-10-11 拍板：默认按人均）。
  ///
  /// ⚠ 它**只改展示与合计** —— 第十条 / 第九条注的「取最高」一律在团队总额上比
  /// （口径在 `award_calc.dart`，本卡只把选择传下去）。
  final ValueChanged<bool> onDivideTeamSizeChanged;

  Future<void> _pick(BuildContext context, {required bool isStart}) async {
    final current = range;
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? (current?.start ?? now) : (current?.end ?? now),
      // 获奖日期可能很老（往届赛事回填），起点给到 2000；末端只留未来一年
      // （竞赛奖励是「已获奖」的登记，不需要选到很久以后）。
      firstDate: DateTime(2000),
      lastDate: now.add(const Duration(days: 365)),
      helpText: isStart ? '选择起始日期' : '选择结束日期',
    );
    if (picked == null) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    if (isStart) {
      // 起点晚于已有终点时，把终点一起带过去（不静默丢弃用户刚选的日期）。
      final end = current?.end;
      onChanged(
        AwardDateRange(day, end != null && end.isBefore(day) ? day : end ?? day),
      );
      return;
    }
    final start = current?.start;
    onChanged(
      AwardDateRange(start != null && start.isAfter(day) ? day : start ?? day, day),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = fp(context).competitionAward;
    final current = range;
    // 每帧重算：`now` / `terms` 变化时预设区间随之变化。
    final presetRanges = <AwardRangePreset, AwardDateRange?>{
      for (final preset in AwardRangePreset.values)
        preset: awardRangeOfPreset(preset, now: now, terms: terms),
    };
    final matchingPresets = {
      for (final preset in AwardRangePreset.values)
        if (presetRanges[preset]?.label == current?.label) preset,
    };
    final selectedPreset = matchingPresets.firstOrNull;

    return KeyedSubtree(
      key: const Key('awardRangeCard'),
      child: awardCard(
        context,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            geCardTitle(
              context,
              text: '统计时间范围',
              accent: accent,
              trailing: TextButton(
                key: const Key('awardClearRange'),
                onPressed: current == null ? null : () => onChanged(null),
                child: const Text('清除'),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _dayField(
                    context,
                    key: const Key('awardRangeStart'),
                    label: '起始日期',
                    day: current?.start,
                    onTap: () => _pick(context, isStart: true),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '至',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted(context),
                    ),
                  ),
                ),
                Expanded(
                  child: _dayField(
                    context,
                    key: const Key('awardRangeEnd'),
                    label: '结束日期',
                    day: current?.end,
                    onTap: () => _pick(context, isStart: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AppSegmentedControl<AwardRangePreset>(
                segments: [
                  for (final preset in AwardRangePreset.values)
                    ButtonSegment(
                      value: preset,
                      label: Text(
                        _presetLabel(preset),
                        key: Key('awardRangePreset-${preset.name}'),
                      ),
                    ),
                ],
                selected: {if (selectedPreset != null) selectedPreset},
                axis: AwardRangePreset.values.length > 6
                    ? Axis.vertical
                    : Axis.horizontal,
                onSelectionChanged: (selection) =>
                    onChanged(presetRanges[selection.single]),
              ),
            const SizedBox(height: 10),
            Text(
              current == null
                  ? '未设时间范围：全部获奖记录都计入合计（含未填日期的记录）。'
                  : '只合计获奖日期落在 ${current.label} 内的记录；'
                        '缺获奖日期或落在区间外的记录会在下方标注原因。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textMuted(context),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              fmtAwardAmount(outcome.total),
              key: const Key('awardTotal'),
              style: TextStyle(
                fontSize: 30,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '计入 ${outcome.countedCount} 条 · 未计入 ${outcome.excludedItems.length} 条',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted(context),
              ),
            ),
            // 团体赛（用户 2026-10-11）：**两个数都摆出来**，外加「按人均 / 按团队
            // 全额」的开关（默认按人均）。只显示个人到手会让人以为奖金缩水，
            // 只显示团队总额则是假数字。
            // 只有真出现团体赛（≥ 2 人）时才画这一段 —— 个人赛不出现这些噪音。
            if (outcome.hasTeamRecords) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: AppColors.hairline(context)),
              const SizedBox(height: 8),
              AppSegmentedControl<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    label: Text(
                      '按人均（你个人到手）',
                      key: Key('awardTeamBasis-perPerson'),
                    ),
                  ),
                  ButtonSegment(
                    value: false,
                    label: Text('按团队全额', key: Key('awardTeamBasis-teamTotal')),
                  ),
                ],
                selected: {outcome.divideTeamSize},
                onSelectionChanged: (selection) =>
                    onDivideTeamSizeChanged(selection.single),
              ),
              const SizedBox(height: 6),
              Text(
                '团队总额共 '
                '${fmtAwardAmountLike(outcome.teamTotalSum, outcome.teamTotalSum)} · '
                '你个人到手共 '
                '${fmtAwardAmountLike(outcome.personalTotalSum, outcome.teamTotalSum)}',
                key: const Key('awardTeamTotalNote'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textBase(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '第十条「同年同赛事取最高」与第九条注「Ⅱ/Ⅲ类只奖最高 1 项」'
                '一律按团队总额比较，÷ 人数只发生在最后一步 —— '
                '先除再比会让 3 人团队 6000（人均 2000）输给 1 人 5000。',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AppColors.textMuted(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dayField(
    BuildContext context, {
    required Key key,
    required String label,
    required DateTime? day,
    required VoidCallback onTap,
  }) {
    final accent = fp(context).competitionAward;
    final set = day != null;
    return OutlinedButton(
      key: key,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        alignment: Alignment.centerLeft,
        foregroundColor: set ? AppColors.textBase(context) : AppColors.textMuted(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.textMuted(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            awardDayText(day),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: set ? accent : AppColors.textMuted(context),
            ),
          ),
        ],
      ),
    );
  }
}
