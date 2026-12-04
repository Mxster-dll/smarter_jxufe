/// 分数估计 · 通用小件：数字格式、删除确认、计分模型说明。
library;

import 'package:flutter/material.dart';

import '../../../design/app_card.dart';
import '../../../design/app_theme.dart';
import '../../../design/feature_palette.dart';
import '../domain/ge_delete_impact.dart';
import '../domain/ge_model_guide.dart';
import '../domain/ge_models.dart';
import 'package:smarter_jxufe/design/section_title.dart';

export '../domain/ge_format.dart' show geFmt;

Future<bool> geConfirmDeleteImpact(BuildContext context, GeDeleteImpact impact) =>
    geConfirmDelete(context, title: impact.title, message: impact.message);

/// 通用删除确认框；返回是否确认。
Future<bool> geConfirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 计分模型说明正文（详情页折叠卡与帮助弹层复用）。
///
/// 取 [BuildContext] 而非静态色：条目配色随亮度解析（深色下自动提亮档）。
Widget geModelHintBody(BuildContext context) {
  final f = fp(context);
  Widget row(IconData icon, Color color, String title, String desc) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.tint(context, color, 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: AppColors.textMuted(context),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final section in GeModelSection.values)
        row(
          switch (section) {
            GeModelSection.weights => Icons.percent,
            GeModelSection.dailyParts => Icons.hub_outlined,
            GeModelSection.up => Icons.trending_up,
            GeModelSection.down => Icons.trending_down,
            GeModelSection.score => Icons.edit_note,
            GeModelSection.goal => Icons.flag_outlined,
          },
          switch (section) {
            GeModelSection.weights => f.scoreEstimate,
            GeModelSection.dailyParts => f.campus,
            GeModelSection.up => AppColors.success(context),
            GeModelSection.down => AppColors.critical(context),
            GeModelSection.score => f.netFee,
            GeModelSection.goal => AppColors.caution(context),
          },
          section.title,
          section.description,
        ),
    ],
  );
}

/// 模型说明弹层（AppBar 帮助）。
void geShowModelSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: SingleChildScrollView(child: geModelHintBody(context)),
    ),
  );
}

/// 计分方式配色：up = 绿、down = 红、score = 蓝（唯一出处，徽章与芯片共用）。
Color geModeColor(BuildContext context, GePartMode mode) => switch (mode) {
  GePartMode.up => AppColors.success(context),
  GePartMode.down => AppColors.critical(context),
  GePartMode.score => fp(context).netFee,
};

/// 计分方式图标。
IconData geModeIcon(GePartMode mode) => switch (mode) {
  GePartMode.up => Icons.arrow_upward,
  GePartMode.down => Icons.arrow_downward,
  GePartMode.score => Icons.edit_note,
};

/// 计分方式徽章（分项行首）。
class GeModeBadge extends StatelessWidget {
  final GePartMode mode;
  final double size;

  const GeModeBadge({super.key, required this.mode, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final color = geModeColor(context, mode);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.12),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      alignment: Alignment.center,
      child: Icon(geModeIcon(mode), size: size * 0.52, color: color),
    );
  }
}

/// 计分方式芯片（模式语义小标签）。
class GeModeChip extends StatelessWidget {
  final GePartMode mode;

  const GeModeChip({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    final color = geModeColor(context, mode);
    final label = switch (mode) {
      GePartMode.up => '向上计数 +',
      GePartMode.down => '向下计数 −',
      GePartMode.score => '直接分数',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.9)),
      ),
    );
  }
}

/// 「学习通同步」来源芯片（分项由学习通作业成绩自动同步时挂在名字后面）。
///
/// 用户 2026-09-22 口径：进课程详情页即用学习通作业均分刷新该分项；芯片让「这个
/// 数字不是手填的」看得见，[hint] 用来说明数据来自哪一刻的缓存（本模块不发请求）。
class GeChaoxingChip extends StatelessWidget {
  /// 悬浮说明（为空则不挂 Tooltip）。
  final String hint;

  const GeChaoxingChip({super.key, this.hint = ''});

  @override
  Widget build(BuildContext context) {
    final color = fp(context).chaoxing;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.tint(context, color, 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_sync_outlined, size: 11, color: color),
          const SizedBox(width: 3),
          Text('学习通同步', style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
    );
    if (hint.isEmpty) return chip;
    return Tooltip(message: hint, child: chip);
  }
}

/// 「学习通有作业成绩、但没接进来」的说明行（可带「接入」按钮）。
///
/// 两个真实场景（口径见 `domain/ge_chaoxing_sync.dart`）：① 本课还没配「作业」分项
/// → 占比未知，不接；② 「作业」分项是计数型 → 改写成直接分数是结构性变更，要用户点。
class GeChaoxingNotice extends StatelessWidget {
  final String text;

  /// 非空才画「接入」按钮（[GeChaoxingNotice] 只负责显示，写库由调用方做）。
  final VoidCallback? onBind;

  const GeChaoxingNotice({super.key, required this.text, this.onBind});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sync_problem_outlined, size: 16, color: fp(context).chaoxing),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AppColors.textMuted(context),
              ),
            ),
          ),
          if (onBind != null)
            TextButton(onPressed: onBind, child: const Text('接入')),
        ],
      ),
    );
  }
}

// ---- 与 App 统一的卡片语言 ----

/// 卡片外形：**统一口径已迁到 `lib/design/app_card.dart`**（圆角 12 + `outlineVariant` 60%
/// 淡边框 + 纯白，无阴影 —— 用户 2026-09-15 裁定全应用统一为「综测评测结果卡」形态）。
/// 这里只做兼容转发，历史 48 处调用点无需改动；新代码直接 `appCardShape(context)`。
RoundedRectangleBorder geCardShape(BuildContext context) =>
    appCardShape(context);

/// 卡内区块标题：3px 竖条 + 标题（仿首页「全部服务」节标题）。
///
/// [accent] 默认 `colorScheme.primary`（校红；用户裁定「单一的其他颜色」的卡片强调色一律改红）；
/// [trailing] 非空时靠右显示。
Widget geCardTitle(
  BuildContext context, {
  required String text,
  Widget? trailing,
  Color? accent,
}) =>
    appSectionTitle(
      context,
      text: text,
      trailing: trailing,
      accent: accent ?? appCardAccent(context),
    );
