/// 竞赛奖励页共用小件。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';

import '../domain/award_record.dart';
import '../domain/competition_catalog.dart';

/// 日期展示：一律 `YYYY-MM-DD`（`fmtAwardDate`），未设置给「未设置」。
String awardDayText(DateTime? d) => d == null ? '未设置' : fmtAwardDate(d);

/// 页面通用卡片 —— 形状/描边唯一口径 = `lib/design/app_card.dart`。
Widget awardCard(
  BuildContext context, {
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 14, 16, 12),
}) => AppCard(
  elevation: 0,
  margin: EdgeInsets.zero,
  shape: appCardShape(context),
  clipBehavior: Clip.antiAlias,
  child: Padding(padding: padding, child: child),
);

/// 类别胶囊：Ⅰ/Ⅱ/Ⅲ 类走功能强调色；Ⅳ类走警示色 —— 办法第九条注（1）明确
/// 「Ⅳ类学科竞赛只奖励指导教师（组），不奖励学生」，颜色先给出提示。
class AwardClassChip extends StatelessWidget {
  const AwardClassChip({super.key, required this.klass});

  final CompetitionClass klass;

  @override
  Widget build(BuildContext context) {
    final color = klass.rewardsStudents
        ? fp(context).competitionAward
        : AppColors.caution(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.10),
        border: Border.all(color: AppColors.tintBorder(context, color, 0.35)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        klass.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// 空态 / 未解析提示（可选一个重试按钮）。
class AwardEmptyHint extends StatelessWidget {
  const AwardEmptyHint({
    super.key,
    required this.icon,
    required this.text,
    this.hint,
    this.actionLabel,
    this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final String text;
  final String? hint;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.textMuted(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      hint!,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.textMuted(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (actionLabel != null)
            TextButton(
              key: actionKey,
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// 弹层里的字段标题（与 `ge_deadline_card.dart` 的 `_FieldLabel` 同一形态）。
class AwardFieldLabel extends StatelessWidget {
  const AwardFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.textMuted(context),
      ),
    ),
  );
}
