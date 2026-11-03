import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';

import '../../domain/wiki_block.dart';

/// 百科图片的解码宽度上限（逻辑像素 × 2，见 `wiki_article_view` 里 `cacheWidth` 的注释）。
///
/// 正文列宽上限 = 880，取 2× 覆盖高分屏；同时把解码后的常驻内存压到 imageCache
/// 装得下的量级。
const int kWikiImageCacheWidth = 1760;

/// 百科正文渲染器：把 [WikiBlock] 列表画成阅读视图。
///
/// 与「规章制度」的阅读器刻意**不共用**渲染零件（那边是红头 / 文号 / 条号那套模板），
/// 但**共用设计口径**：卡片形状走 `appCardShape`、着色值走 `AppColors.tint`、
/// 断点走 `Breakpoints`。
class WikiArticleView extends StatelessWidget {
  final List<WikiBlock> blocks;

  /// 正文字号（页面上的字号按钮调它）。
  final double fontSize;

  const WikiArticleView({
    super.key,
    required this.blocks,
    this.fontSize = 15.5,
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final b in blocks) {
      switch (b.kind) {
        case WikiBlockKind.heading:
          children.add(_heading(context, b));
        case WikiBlockKind.para:
          children.add(_para(context, b));
        case WikiBlockKind.bullet:
          children.add(_bullet(context, b));
        case WikiBlockKind.table:
          children.add(_table(context, b));
        case WikiBlockKind.image:
          children.add(_image(context, b));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _heading(BuildContext context, WikiBlock b) {
    final scheme = Theme.of(context).colorScheme;
    // 抓来的正文里标题层级从 4 级起（`####`），换算成「一级 / 二级 / 三级」观感。
    final level = (b.level - 3).clamp(1, 4);
    final size = switch (level) {
      1 => fontSize + 3.5,
      2 => fontSize + 2,
      3 => fontSize + 0.5,
      _ => fontSize,
    };
    return Padding(
      padding: EdgeInsets.only(top: level == 1 ? 18 : 13, bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: size + 4,
            margin: EdgeInsets.only(top: 2, right: 8),
            decoration: BoxDecoration(
              color: level <= 2
                  ? scheme.primary
                  : AppColors.tint(context, scheme.primary, 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Text(
              b.text,
              style: TextStyle(
                fontSize: size,
                fontWeight: level <= 2 ? FontWeight.w700 : FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _para(BuildContext context, WikiBlock b) {
    final indent = RegExp(r'^[\u3400-\u9fff“（]').hasMatch(b.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        indent ? '\u3000\u3000${b.text}' : b.text,
        textAlign: TextAlign.justify,
        style: TextStyle(fontSize: fontSize, height: 1.7),
      ),
    );
  }

  Widget _bullet(BuildContext context, WikiBlock b) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(top: 9, right: 9),
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text(
              b.text,
              style: TextStyle(fontSize: fontSize, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(BuildContext context, WikiBlock b) {
    final data = b.table;
    if (data == null || data.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final ncol = data.headers.length;
    if (ncol == 0) return const SizedBox.shrink();
    final border = BorderSide(color: scheme.outlineVariant, width: 0.6);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Material(
        color: appCardColor(context),
        borderOnForeground: false,
        shape: appCardShape(context),
        clipBehavior: Clip.antiAlias,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(horizontalInside: border, verticalInside: border),
          children: [
            TableRow(
              decoration: BoxDecoration(
                color: AppColors.tint(context, scheme.primary, 0.07),
              ),
              children: [
                for (final h in data.headers)
                  _cell(context, h, bold: true, align: TextAlign.center),
              ],
            ),
            for (final r in data.rows)
              TableRow(
                children: [for (final c in r) _cell(context, c)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    String text, {
    bool bold = false,
    TextAlign align = TextAlign.start,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      child: Text(
        text,
        textAlign: align,
        style: TextStyle(
          fontSize: fontSize - 1.5,
          height: 1.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
    );
  }

  Widget _image(BuildContext context, WikiBlock b) {
    if (b.imageAsset.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(kAppCardRadius - 4),
        child: Image.asset(
          b.imageAsset,
          fit: BoxFit.contain,
          // ⚠ 必须钉死解码宽度（2026-10-11 实测踩过）：资产里长截图很多
          // （最长 1100×6804），全篇解码后总像素约 283MP ≈ **1.1GB RGBA**，
          // 单「吃在江财」一页就 ≈166MB —— 远超 Flutter 默认 100MB 的 imageCache，
          // 滚过去再滚回来旧图被逐出、重新解码，表现就是「图片时有时无/消失」。
          // 正文列宽上限 880（见页面里的 `ConstrainedBox`），`cacheWidth` 给 2× 足够清晰。
          cacheWidth: kWikiImageCacheWidth,
          errorBuilder: (context, error, stack) => _imageFallback(context, b),
        ),
      ),
    );
  }

  Widget _imageFallback(BuildContext context, WikiBlock b) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(kAppCardRadius - 4),
      ),
      child: Row(
        children: [
          Icon(
            Icons.image_not_supported_outlined,
            size: 17,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '图片未随包收录：${b.caption.isEmpty ? b.imageAsset : b.caption}',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
