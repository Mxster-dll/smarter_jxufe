/// 团队人数输入 = **步进器 + 常用人数一键选项**（**唯一实现**）。
///
/// 用户 2026-10-11：「我希望设置人数时给出一些常见选项，2、3、10人」。
///
/// 三处设置人数的地方**共用本件**：材料库「添加 / 编辑材料」表单、竞赛奖励
/// 「添加 / 编辑获奖记录」弹层、推免「添加 / 编辑加分项」弹层 ——
/// 别再各拼一份 `Row(IconButton … Text … IconButton)`：那样「常用选项」必然
/// 加一处、漏两处（本仓「同一件事只允许一个实现」的口径）。
///
/// 口径：
/// - 常用档位 = [kCommonTeamSizes]（`lib/shared/domain/team_size.dart` 的唯一出处），
///   越界档位（< [minSize] 或 > [kMaxTeamSize]）不画；
/// - [minSize] 由调用方给：**材料库表单给 2**（1 人就是个人赛，不给选出来的机会）、
///   两个弹层给 [kMinTeamSize]（那边的「团体赛」开关与人数是分开的，1 人 = 等价个人）；
/// - Key = `<keyPrefix>Minus` / `<keyPrefix>Value` / `<keyPrefix>Plus` /
///   `<keyPrefix>Quick-<n>`（沿用各页既有前缀，守卫不用改）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';

class TeamSizePicker extends StatelessWidget {
  const TeamSizePicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.keyPrefix,
    this.minSize = kMinTeamSize,
    this.label = '团队人数',
  });

  /// 当前人数（调用方保证在 [minSize] ~ [kMaxTeamSize] 内）。
  final int value;

  final ValueChanged<int> onChanged;

  /// Key 前缀（各页既有前缀：`materialTeamSize` / `awardTeamSize` / `recTeamSize`）。
  final String keyPrefix;

  /// 下界（材料库表单 = 2；两个弹层 = 1）。
  final int minSize;

  final String label;

  Key get _minusKey => Key('${keyPrefix}Minus');
  Key get _valueKey => Key('${keyPrefix}Value');
  Key get _plusKey => Key('${keyPrefix}Plus');

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.textMuted(context);
    final quickSizes = [
      for (final n in kCommonTeamSizes)
        if (n >= minSize && n <= kMaxTeamSize) n,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textBase(context),
              ),
            ),
            const Spacer(),
            IconButton(
              key: _minusKey,
              tooltip: '减少人数',
              visualDensity: VisualDensity.compact,
              onPressed: value > minSize ? () => onChanged(value - 1) : null,
              icon: const Icon(Icons.remove_circle_outline, size: 20),
            ),
            Text(
              '$value 人',
              key: _valueKey,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            IconButton(
              key: _plusKey,
              tooltip: '增加人数',
              visualDensity: VisualDensity.compact,
              onPressed: value < kMaxTeamSize ? () => onChanged(value + 1) : null,
              icon: const Icon(Icons.add_circle_outline, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('常用人数', style: TextStyle(fontSize: 11.5, color: muted)),
            if (quickSizes.isNotEmpty)
              AppSegmentedControl<int>(
                segments: [
                  for (final n in quickSizes)
                    ButtonSegment(
                      value: n,
                      label: Text('$n', key: Key('${keyPrefix}Quick-$n')),
                    ),
                ],
                selected: {if (quickSizes.contains(value)) value},
                onSelectionChanged: (selection) => onChanged(selection.single),
              )
          ],
        ),
      ],
    );
  }
}
