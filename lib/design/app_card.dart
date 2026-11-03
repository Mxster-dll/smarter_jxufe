/// 应用统一卡片语言（2026-09-15 立 · 用户口径：全应用卡片统一为「综合测评 > 评测结果卡」形态）。
///
/// **唯一口径来源**：卡片的形状 / 底色 / 边框 / 强调色只在本文件定义，别处一律引用，
/// 不要在页面里再写一套 `BorderRadius.circular(…)` + `BorderSide(…)`。
///
/// - 形状 = 圆角 12 + `outlineVariant` 60% 淡边框（无阴影；深色下改为 `outlineVariant` 原值，
///   即 `rgba(255,255,255,.10)`，见 [appCardBorderSide]）
/// - 底色 = 纯白（浅色）/ `#1A1A1A`（深色 A 中性深灰），见 [appCardColorOf]
/// - 内边距 = 14
/// - 强调色 = `colorScheme.primary`（浅色校红 `#C3282E` / 深色亮红 `#F2555A`，
///   用户裁定：单色强调一律改红）
/// - **右上角一层极淡纹理**（2026-10-12 追加，用户口径「每张卡右上角一种不同的极淡纹理，
///   全应用逐处考虑」）：四种画法 + 亮度档 + 小卡自动不画，**唯一实现 = `card_texture.dart`**，
///   本文件只把它挂进 [AppCardShape]（顺带一句话覆盖全应用所有 `Card(`）。
///
/// 覆盖路径有两条：`lib/main.dart` 的全局 `cardTheme`（所有 `Card(`）+ [appCardShape]
/// （显式写 shape 的 `Card`/`Material`，含 `geCardShape` 的 48 处调用点）。
library;

import 'package:flutter/material.dart';

import 'app_ladder.dart';
import 'card_texture.dart';
import 'feature_palette.dart';

/// 卡片圆角。
const double kAppCardRadius = 12;

/// 卡片默认内边距。
const double kAppCardPadding = 14;

/// 浅色卡片底色（纯白；不用 `colorScheme.surfaceContainerLow` —— 那是 #FAFAFA）。
const Color kAppCardColor = Color(0xFFFFFFFF);

/// 深色卡片底色（A 中性深灰的 `--card`；与顶栏同色）。
const Color kAppCardColorDark = AppLadder.darkCard;

/// 按亮度取卡片底色（浅色纯白 / 深色 `#1A1A1A`）。
Color appCardColorOf(ColorScheme scheme) =>
    scheme.brightness == Brightness.dark ? kAppCardColorDark : kAppCardColor;

/// 按亮度取卡片底色（有 context 的写法）。
Color appCardColor(BuildContext context) =>
    appCardColorOf(Theme.of(context).colorScheme);

/// 卡片描边。
///
/// 浅色 = `outlineVariant` 的 60% 透明度（目标样式的原始取值）；
/// 深色 = `outlineVariant` 原值 —— 深色主题里它本身就是 `rgba(255,255,255,.10)`
/// （用户拍板的 A 档 `--border`），再乘 0.6 会淡到看不见。
BorderSide appCardBorderSide(ColorScheme scheme) => BorderSide(
  color: scheme.brightness == Brightness.dark
      ? scheme.outlineVariant
      : scheme.outlineVariant.withValues(alpha: 0.6),
);

/// 由 [ColorScheme] 直接构造卡片形状（给 `ThemeData`/`CardThemeData` 这类没有 context 的地方用）。
///
/// [texture] = 右上角的角标纹理（口径见 `card_texture.dart`）。默认 [kCardTextureDefaultKind]
/// —— **全应用所有走这套形状的卡片自动带纹理**，调用方一般不传。
RoundedRectangleBorder appCardShapeOf(
  ColorScheme scheme, {
  CardTextureKind texture = kCardTextureDefaultKind,
}) => AppCardShape(
  borderRadius: BorderRadius.circular(kAppCardRadius),
  side: appCardBorderSide(scheme),
  texture: texture,
  brightness: scheme.brightness,
);

/// 卡片形状（页面里给 `Card`/`Material` 用）。
///
/// [texture] 给「一行并列的卡片」轮换用（[cardTextureAt]）；同一屏里能不能换、换哪一种，
/// 是**逐处考虑过的**，不是随手传的。
RoundedRectangleBorder appCardShape(
  BuildContext context, {
  CardTextureKind texture = kCardTextureDefaultKind,
}) => appCardShapeOf(Theme.of(context).colorScheme, texture: texture);

/// 卡片形状的**具体类型**：圆角 + 描边 + 右上角那一层极淡纹理。
///
/// 为什么是 `ShapeBorder` 子类而不是另包一层 widget：`Material` 会把 `shape` 交给
/// `_ShapeBorderPaint` 去 `paint`（`material.dart` 的 `foregroundPainter`），所以
/// **一处改写 = 全应用所有 `Card` 都有纹理**（含各页面显式写 `shape:` 的那 150 多处），
/// 不必逐个卡片改结构、也不会多挂一层 widget。
///
/// 继承 `RoundedRectangleBorder` 而不是从头实现 `ShapeBorder`：圆角、描边、路径、
/// `dimensions`、`lerp` 那套全都现成，`geCardShape` 的返回类型与旧断言也仍然成立。
class AppCardShape extends RoundedRectangleBorder {
  const AppCardShape({
    super.borderRadius,
    super.side,
    this.texture = kCardTextureDefaultKind,
    this.brightness = Brightness.light,
  });

  /// 右上角的纹理种类（`none` = 不画）。
  final CardTextureKind texture;

  /// 亮度档（决定纹理是浅色黑还是深色白）。
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    super.paint(canvas, rect, textDirection: textDirection);
    paintCardTexture(
      canvas,
      rect,
      clip: getOuterPath(rect, textDirection: textDirection),
      kind: texture,
      brightness: brightness,
    );
  }

  @override
  AppCardShape copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
    CardTextureKind? texture,
    Brightness? brightness,
  }) => AppCardShape(
    side: side ?? this.side,
    borderRadius: borderRadius ?? this.borderRadius,
    texture: texture ?? this.texture,
    brightness: brightness ?? this.brightness,
  );

  @override
  AppCardShape scale(double t) => AppCardShape(
    side: side.scale(t),
    borderRadius: borderRadius * t,
    texture: texture,
    brightness: brightness,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is AppCardShape) return AppCardShape.lerp(a, this, t);
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is AppCardShape) return AppCardShape.lerp(this, b, t);
    return super.lerpTo(b, t);
  }

  /// 两种带纹理的卡片形状之间插值（主题色切换时 `Material` 会走这里）。
  static AppCardShape lerp(AppCardShape a, AppCardShape b, double t) {
    return AppCardShape(
      side: BorderSide.lerp(a.side, b.side, t),
      borderRadius: BorderRadiusGeometry.lerp(a.borderRadius, b.borderRadius, t)!,
      // 纹理种类 / 亮度是离散量：过半就换，避免出现"半张方格半张点阵"。
      texture: t < 0.5 ? a.texture : b.texture,
      brightness: t < 0.5 ? a.brightness : b.brightness,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppCardShape &&
      other.side == side &&
      other.borderRadius == borderRadius &&
      other.texture == texture &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(side, borderRadius, texture, brightness);
}

/// 全局 `Card` 主题：一次覆盖全应用所有 `Card(`。
///
/// ⚠️ 刻意**不设 `margin`**：`Card` 默认外边距 4，改动它会连带改变所有页面的卡间距
/// （那不是本次「统一样式」的范围）。
CardThemeData appCardTheme(ColorScheme scheme) => CardThemeData(
  color: appCardColorOf(scheme),
  // 高度叠加色设透明：M3 默认取 primary 系，卡片抬起时会再染一层红。
  surfaceTintColor: const Color(0x00000000),
  elevation: 0,
  shape: appCardShapeOf(scheme),
);

/// 卡片强调色 = 主题红 `colorScheme.primary`（标题竖条 / 图标 / 图标底统一用它）。
Color appCardAccent(BuildContext context) =>
    Theme.of(context).colorScheme.primary;

/// 卡片强调色的淡底（图标底板等，浅色 alpha 0.10 与首页磁贴口径一致）。
///
/// ⚠ **深色下不能还是 0.10**：深底会把低 alpha 的淡色整块吞掉
/// （`#F2555A @ 10%` 叠卡片 `#1A1A1A` 对卡片只有 **1.12:1**，图标底板等于没画），
/// 深色侧一律走 `AppLadder.darkTintAlpha`（与 `AppColors.tint` 同一口径）。
Color appCardAccentSoft(BuildContext context) => appCardAccent(context)
    .withValues(
      alpha: Theme.of(context).brightness == Brightness.dark
          ? AppLadder.darkTintAlpha(0.10)
          : 0.10,
    );

/// 卡片强调色常量（= 主题 primary 的实际取值 `#C3282E`，登记在 [FeaturePalette.cardAccent]）。
///
/// 给「静态 helper / `const` 字段」这类拿不到 `BuildContext` 的地方用；
/// 有 context 时优先用 [appCardAccent]（跟着主题走）。两处同值，不会漂移。
const Color kAppCardAccent = FeaturePalette.cardAccent;

/// [kAppCardAccent] 的 10% 淡底常量。
///
/// ⚠ 这是**编译期常量**，拿不到主题，所以它恒等于浅色档；
/// 只要手边有 `BuildContext`，淡底就该用 [appCardAccentSoft]（深色下会自动抬 alpha）。
const Color kAppCardAccentSoft = FeaturePalette.cardAccentSoft;

/// 「综测评测结果卡」形态的纯装饰卡片容器（不含 Material ink）。
///
/// 需要点击/涟漪时用 `Material(color: appCardColor(context), shape: appCardShape(context))`，
/// 而不是本函数。
///
/// [texture] = 右上角纹理（与 `Card` 那条路同一个口径，见 `card_texture.dart`）；
/// 这层**套在 padding 外面**，纹理才贴着卡片自己的右上角而不是内容框的右上角。
Widget appCard(
  BuildContext context, {
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(kAppCardPadding),
  Color? color,
  CardTextureKind texture = kCardTextureDefaultKind,
}) => Container(
  decoration: BoxDecoration(
    color: color ?? appCardColorOf(Theme.of(context).colorScheme),
    borderRadius: BorderRadius.circular(kAppCardRadius),
    border: Border.all(
      color: appCardBorderSide(Theme.of(context).colorScheme).color,
    ),
  ),
  child: CardTextureLayer(
    kind: texture,
    radius: kAppCardRadius,
    child: Padding(padding: padding, child: child),
  ),
);

/// **带角标纹理的卡片**（全应用页面里写卡片的统一入口，替代裸 `Card(`）。
///
/// 为什么要有这一层：`Card` 内部的 `Material` 默认 `borderOnForeground: true` ——
/// 形状（描边 + 我们的右上角纹理）走的是 `foregroundPainter`，**画在内容之上**。
/// 纹理虽然在 4% 上下，但"压在正文 / 图标 / 图片上"这件事本身不对：用户 2026-10-12
/// 的硬口径是「纹理必须在卡片最底层，不能遮挡任何 UI」。
///
/// 这里把它翻成 `borderOnForeground: false`：`shape.paint` 改成 `painter`，
/// 先画形状（底色之上、内容之下），内容随后覆盖上去 —— 纹理、描边**永远在最底层**。
///
/// ```dart
/// AppCard(child: ...)                       // 用主题默认形状（方格纹理）
/// AppCard(texture: cardTextureAt(i), ...)   // 一排卡轮换纹理
/// AppCard(shape: appCardShape(context).copyWith(side: ...), ...) // 自定义描边
/// ```
///
/// ⚠ 仍然**不要**在页面里直接写 `Card(`：那样纹理又会跑回内容之上（守卫
/// `test/card_texture_test.dart` 有判据）。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    this.texture = kCardTextureDefaultKind,
    this.color,
    this.surfaceTintColor,
    this.shadowColor,
    this.elevation,
    this.margin,
    this.shape,
    this.clipBehavior,
    this.semanticContainer = true,
    required this.child,
  });

  /// 右上角纹理（只在 [shape] 为空时用来现造形状；传了 `shape` 就以那个形状为准）。
  final CardTextureKind texture;

  /// 以下与 [Card] 同名参数一一透传。
  final Color? color;
  final Color? surfaceTintColor;
  final Color? shadowColor;
  final double? elevation;
  final EdgeInsetsGeometry? margin;
  final ShapeBorder? shape;
  final Clip? clipBehavior;
  final bool semanticContainer;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      surfaceTintColor: surfaceTintColor,
      shadowColor: shadowColor,
      elevation: elevation,
      margin: margin,
      shape: shape ?? appCardShape(context, texture: texture),
      clipBehavior: clipBehavior,
      semanticContainer: semanticContainer,
      // ⚠ 关键：形状画在内容**之下**（否则纹理就压到 UI 上了，见类文档）。
      borderOnForeground: false,
      child: child,
    );
  }
}
