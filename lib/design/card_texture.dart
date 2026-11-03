/// **卡片角标纹理的唯一出处**（2026-10-12 立 · 用户口径：参考图里「每张卡右上角
/// 一种不同的极淡纹理」，希望在**全应用**逐处考虑使用）。
///
/// ## 参考口径（从用户给的截图逐像素量的，不是拍脑袋）
/// 那张 4 张统计卡的截图（2068×301）里：
/// - 纹理**只在卡片右上角**（约占卡宽 40% / 卡高 60%），**朝左下淡出**，被卡片圆角裁掉；
/// - **四张卡四种纹理**：① 方格网 ② 同心弧 ③ 45° 菱形格 ④ 点阵；
/// - 纹理是**中性灰**（`#F6F6F6` 画在 `#FFFFFF` 上 ≈ **3.5% 黑**），**不跟卡片的语义色**
///   （红卡上的网格仍是灰的 —— 颜色只落在图标底与大数字两处）；
/// - 卡片本身**无阴影、无描边**，靠 `#F9FAFD` 的页面底 + 大圆角分界。
///
/// ## 本文件给的三样东西
/// 1. [CardTextureKind] —— 四种纹理 + `none`；
/// 2. [paintCardTexture] —— 往一块**已经裁好**的区域里画（`AppCardShape` 与
///    [CardTextureLayer] 都走它，别在别处再写一套画法）；
/// 3. [CardTextureLayer] —— 给「不是 `Card`」的自绘卡片（`appCard()` 之类的
///    `Container` + `BoxDecoration`）补同一层纹理。
///
/// ## 三条硬口径
/// - **不跟语义色**：纹理恒为中性色（浅色黑 / 深色白），否则五育色、等次色那些
///   「是意思不是装饰」的颜色会被它污染（§3 的红线）；
/// - **小卡不画**：`Card` 里有一大批是 40~60 高的行卡 / 标签卡，角落纹理在那种高度上
///   会跟文字抢地方 —— 判据在 [paintCardTexture] 里按**实际矩形**卡（宽 ≥ [kCardTextureMinCardWidth]、
///   高 ≥ [kCardTextureMinCardHeight]），调用方不用管；
/// - **恒定淡**：浅色 [kCardTextureAlphaLight] / 深色 [kCardTextureAlphaDark] 是上限，
///   正文（`onSurface`）压在纹理上时对比度变化 < 0.2，低于任何一档 AA 判据。
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 角标纹理的四种画法（+ 关闭）。
///
/// 名字对应参考图的四张卡：`grid` 方格 / `arcs` 同心弧 / `lattice` 菱形格 / `dots` 点阵。
enum CardTextureKind {
  /// 不画（设置里关掉、或调用方明确不要）。
  none,

  /// 方格网（参考图第 1 张，`可用模型`）。
  grid,

  /// 同心弧（参考图第 2 张，`即将过期`）。
  arcs,

  /// 45° 菱形格（参考图第 3 张，`余额偏低`）。
  lattice,

  /// 点阵（参考图第 4 张，`不可用`）。
  dots;

  /// 是否要画（`none` 以外都画）。
  bool get paints => this != CardTextureKind.none;
}

/// 默认纹理（全应用卡片走这一档）。
///
/// 选 `grid` 的理由：四种里它最"工程感"、最不像装饰，铺在设置页 / 表单页那种
/// 一屏七八张卡的地方也不会吵。
const CardTextureKind kCardTextureDefaultKind = CardTextureKind.grid;

/// 浅色档的纹理不透明度（3.5% 黑 ≈ 参考图实测的 `#F6F6F6`；这里抬到 4.2% 是因为
/// 我们的卡片带 1px 描边、纹理要压过"这张卡有边框"的观感，仍远低于任何可辨识阈值）。
const double kCardTextureAlphaLight = 0.042;

/// 深色档的纹理不透明度（深底吞淡色，与 `AppLadder.darkTintAlpha` 同一条教训：
/// 深色下 4% 白画在 `#1A1A1A` 上视觉强度只有浅色那档的一半，所以取 5.5%）。
const double kCardTextureAlphaDark = 0.055;

/// 纹理区块最大宽度（逻辑像素）—— 参考图是 496 宽的卡、纹理约 200 宽。
const double kCardTextureMaxWidth = 200;

/// 纹理区块最小宽度。
const double kCardTextureMinWidth = 64;

/// 纹理区块最大高度。
const double kCardTextureMaxHeight = 140;

/// 卡宽小于这个值**整条不画**（行卡 / 标签卡 / 图标卡）。
const double kCardTextureMinCardWidth = 160;

/// 卡高小于这个值**整条不画**（同上；参考图的卡高 267）。
const double kCardTextureMinCardHeight = 72;

/// 浅 / 深两档的纹理色（中性：浅色黑、深色白）。
Color cardTextureColor(Brightness brightness) => brightness == Brightness.dark
    ? Colors.white.withValues(alpha: kCardTextureAlphaDark)
    : Colors.black.withValues(alpha: kCardTextureAlphaLight);

/// 按顺序轮换纹理（给「一行并列的统计卡」用：第 0 张 grid、第 1 张 arcs…）。
///
/// 参考图的四张卡就是四种纹理；并列卡之间**换一种**比四张都铺网格更活泼，
/// 但**同一种纹理在一屏里出现两次是完全正常的** —— 它不是分类标签，只是角落的花纹。
CardTextureKind cardTextureAt(int index) {
  const order = <CardTextureKind>[
    CardTextureKind.grid,
    CardTextureKind.arcs,
    CardTextureKind.lattice,
    CardTextureKind.dots,
  ];
  return order[index.abs() % order.length];
}

/// 纹理的中文名（设置页 / 文档用）。
String cardTextureLabel(CardTextureKind kind) => switch (kind) {
  CardTextureKind.none => '关闭',
  CardTextureKind.grid => '方格',
  CardTextureKind.arcs => '同心弧',
  CardTextureKind.lattice => '菱形格',
  CardTextureKind.dots => '点阵',
};

/// 把纹理画到 [cardRect] 的右上角。
///
/// [clip] 必须是**卡片自己的外轮廓**（圆角路径）—— 调用方负责，这样纹理才被圆角裁掉
/// （参考图里纹理正好在圆角处断开）。
///
/// 前三条早退（`none` / 卡太小 / 纹理区太小）都是**零成本**的：`ShapeBorder.paint`
/// 每帧都会被调一次，判据全部在画之前算完。
void paintCardTexture(
  Canvas canvas,
  Rect cardRect, {
  required Path clip,
  CardTextureKind kind = kCardTextureDefaultKind,
  Brightness brightness = Brightness.light,
}) {
  if (!kind.paints) return;
  if (cardRect.width < kCardTextureMinCardWidth) return;
  if (cardRect.height < kCardTextureMinCardHeight) return;

  // 纹理区：贴右上角，向左 / 向下展开（比例取自参考图 40% × 60%）。
  final width = (cardRect.width * 0.42).clamp(
    kCardTextureMinWidth,
    kCardTextureMaxWidth,
  );
  final height = (cardRect.height * 0.62).clamp(
    48.0,
    kCardTextureMaxHeight,
  );
  final region = Rect.fromLTRB(
    cardRect.right - width,
    cardRect.top,
    cardRect.right,
    cardRect.top + height,
  );
  if (region.width < kCardTextureMinWidth * 0.5 || region.height < 24) return;

  final base = cardTextureColor(brightness);
  // 淡出：沿「右上 → 左下」的对角线，到左下角归零（参考图里纹理在左下是彻底没有的）。
  final fade = ui.Gradient.linear(
    region.topRight,
    region.bottomLeft,
    <Color>[base, base.withValues(alpha: 0)],
    const <double>[0, 0.92],
  );
  final paint = Paint()
    ..isAntiAlias = true
    ..strokeCap = StrokeCap.round
    ..shader = fade;

  canvas.save();
  // 先裁卡片外轮廓（圆角），再裁纹理区 —— 两层都是**装饰需要**，不影响布局与命中测试。
  canvas.clipPath(clip);
  canvas.clipRect(region);

  switch (kind) {
    case CardTextureKind.none:
      break;
    case CardTextureKind.grid:
      _paintGrid(canvas, cardRect, region, paint);
    case CardTextureKind.arcs:
      _paintArcs(canvas, cardRect, region, paint);
    case CardTextureKind.lattice:
      _paintLattice(canvas, region, paint);
    case CardTextureKind.dots:
      _paintDots(canvas, region, paint);
  }

  canvas.restore();
}

/// 方格网：线**锚在卡片右上角**（与参考图一致，靠边的格子是完整的）。
void _paintGrid(Canvas canvas, Rect cardRect, Rect region, Paint paint) {
  const cell = 22.0;
  paint.strokeWidth = 1;
  for (double x = cardRect.right; x > region.left; x -= cell) {
    canvas.drawLine(Offset(x, region.top), Offset(x, region.bottom), paint);
  }
  for (double y = cardRect.top; y < region.bottom; y += cell) {
    canvas.drawLine(Offset(region.left, y), Offset(cardRect.right, y), paint);
  }
}

/// 同心弧：圆心在卡片**右上角**（多半在卡外），所以只看得见朝左下的几道弧。
void _paintArcs(Canvas canvas, Rect cardRect, Rect region, Paint paint) {
  const step = 34.0;
  paint
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;
  final center = cardRect.topRight;
  final maxRadius = cardRect.width + cardRect.height;
  for (double radius = 22; radius < maxRadius; radius += step) {
    // 只画会落进 region 的那几道：圆心到 region 左下角的距离是上界。
    if (radius - step > (center - region.bottomLeft).distance) break;
    canvas.drawCircle(center, radius, paint);
  }
}

/// 45° 菱形格：两组互相垂直的斜线，**垂直间距** [spacing]（不是截距间距）。
void _paintLattice(Canvas canvas, Rect region, Paint paint) {
  const spacing = 26.0;
  final step = spacing * math.sqrt2;
  paint.strokeWidth = 1;

  // 斜率 +1：y = x + c
  for (double c = region.top - region.right; c <= region.bottom - region.left; c += step) {
    final x0 = math.max(region.left, region.top - c);
    final x1 = math.min(region.right, region.bottom - c);
    if (x1 <= x0) continue;
    canvas.drawLine(Offset(x0, x0 + c), Offset(x1, x1 + c), paint);
  }
  // 斜率 −1：y = −x + c
  for (double c = region.top + region.left; c <= region.bottom + region.right; c += step) {
    final x0 = math.max(region.left, c - region.bottom);
    final x1 = math.min(region.right, c - region.top);
    if (x1 <= x0) continue;
    canvas.drawLine(Offset(x0, c - x0), Offset(x1, c - x1), paint);
  }
}

/// 点阵：一次 `drawRawPoints` 画完（几十个点也不逐点 `drawCircle`，省一次遍历）。
void _paintDots(Canvas canvas, Rect region, Paint paint) {
  const spacing = 18.0;
  paint
    ..strokeWidth = 2.6
    ..style = PaintingStyle.stroke;
  final points = <double>[];
  for (double y = region.top + spacing * 0.5; y < region.bottom; y += spacing) {
    for (double x = region.right - spacing * 0.5; x > region.left; x -= spacing) {
      points
        ..add(x)
        ..add(y);
    }
  }
  if (points.isEmpty) return;
  canvas.drawRawPoints(
    ui.PointMode.points,
    Float32List.fromList(points),
    paint,
  );
}

/// 给「不是 `Card`」的自绘卡片（`Container` + `BoxDecoration`）补同一层纹理。
///
/// 用法：把它**套在卡片底与内容之间** —— `Container(decoration: …)` 的 child 直接包
/// 这层，纹理就画在底色之上、内容之下（`CustomPaint` 的 `painter` 先画自己再画 child）。
///
/// ⚠ 与 [paintCardTexture] 的差别只有两处：这里**没有卡片外轮廓可裁**（那块由调用方的
/// `BoxDecoration` 圆角 / `ClipRRect` 负责），所以额外按 [radius] 裁一次直角圆角，
/// 免得纹理从卡角溢出。
class CardTextureLayer extends StatelessWidget {
  const CardTextureLayer({
    super.key,
    required this.child,
    this.kind = kCardTextureDefaultKind,
    this.radius = 0,
  });

  /// 纹理种类（`none` = 不加这一层的内容）。
  final CardTextureKind kind;

  /// 卡片圆角（`0` = 直角；只用来裁纹理，不画任何形状）。
  final double radius;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // ⚠ 恒返回 `CustomPaint`、只把 painter 置空（§44.4 ② 的教训：在"有纹理 / 没纹理"
    // 之间换组件类型会把子树重新挂载 —— 内嵌页滚动归零那种事故）。
    return CustomPaint(
      painter: kind.paints
          ? _CardTexturePainter(
              kind: kind,
              radius: radius,
              brightness: Theme.of(context).brightness,
            )
          : null,
      child: child,
    );
  }
}

class _CardTexturePainter extends CustomPainter {
  const _CardTexturePainter({
    required this.kind,
    required this.radius,
    required this.brightness,
  });

  final CardTextureKind kind;
  final double radius;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final clip = radius <= 0
        ? (Path()..addRect(rect))
        : (Path()..addRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(radius)),
          ));
    paintCardTexture(
      canvas,
      rect,
      clip: clip,
      kind: kind,
      brightness: brightness,
    );
  }

  @override
  bool shouldRepaint(_CardTexturePainter old) =>
      old.kind != kind || old.radius != radius || old.brightness != brightness;
}
