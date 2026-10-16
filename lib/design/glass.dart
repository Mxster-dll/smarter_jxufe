/// **毛玻璃（模糊）口径的唯一出处**（2026-10-11 立 · 用户 ⑥ 的追加要求）。
///
/// 用户原话：「我希望**背景图本身**可以设置毛玻璃效果，然后**内容卡片还可以独立设置**
/// 毛玻璃效果」。当面拍板的三条（本轮开工前问过）：
/// 1. **强度都用滑杆**（0 = 关，可调），背景一张、卡片一张，**各自独立**；
/// 2. 「内容卡片」= §44 侧栏视图那张**区域卡**（`CardFrame`），**侧栏卡片也给一个**
///    （与既有的「侧栏卡片阴影 / 内容卡片阴影」成对）；
/// 3. ⚠ **卡片底的半透明度有下限**（浅 `0.65` / 深 `0.70`）—— 卡片要毛玻璃就必须半透明，
///    而半透明会让卡片上的文字对比度**随背景图变化**。那两个数不是拍脑袋来的：
///    **正文压在最坏情况（背景纯黑 / 纯白）上仍过 WCAG AA（4.5:1）**，算账见下。
///
/// ## 两类模糊别搞混（本文件把它们分开了）
/// | 件 | 模糊谁 | 实现 |
/// |---|---|---|
/// | [blurSelf] | **自己**（背景图那张图） | `ImageFiltered`（把子树当成一张图先糊掉） |
/// | [blurBehind] | **自己背后已经画好的东西**（毛玻璃卡） | `BackdropFilter`（把画布上的背景糊掉，再把自己的内容画上去） |
///
/// ⚠ 两处都**恒返回同一个组件类型**、只切 `enabled`（`enabled: false` 是"不施加"，
/// 不是"换一棵子树"）—— §44.4 ② 的教训：在"有效果 / 没效果"之间换组件类型，
/// 会把子树重新挂载（内嵌页滚动归零、开屏自动登录重跑）。
///
/// ## 卡片底不透明度下限的算账（WCAG，正文色 = 主题 `onSurface`）
/// 卡片底 = `卡片色 @ a` 叠在**最坏背景**上：
/// - **浅色**：`#FFFFFF @ a` 叠纯黑图 → 底 = `255a`；正文 `#201A1A`（L≈0.017）
///   要 ≥ 4.5:1 → `(L底+0.05)/(0.067) ≥ 4.5` → `L底 ≥ 0.2516` → `255a ≥ 137` → **a ≥ 0.537**；
/// - **深色**：`#1A1A1A @ a` 叠纯白图 → 底 = `26a + 255(1−a)`；正文 `#EBEBEB`（L≈0.836）
///   要 ≥ 4.5:1 → `L底 ≤ 0.1469` → `26a + 255(1−a) ≤ 107` → **a ≥ 0.646**。
///
/// 取上整（留一点余量）：浅 **0.65** / 深 **0.70** —— 守卫按"最坏背景"实测这两档的对比度。
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'app_card.dart';

/// 模糊强度上限（σ，逻辑像素）。
///
/// 30 已经糊到"只剩一片色块"，再大没有意义；下限 0 = **关闭**。
const double kGlassBlurMax = 30;

/// 模糊强度**滑杆步长**（每 1σ 一格；`divisions` = [kGlassBlurMax] 段 → 31 个刻度）。
const double kGlassBlurStep = 1;

/// 背景图模糊的默认值 = **0（关）**。
///
/// ⚠ 必须是 0：用户没动过这一项时，界面要与改造前**逐像素一致**
/// （守卫 = `test/glass_test.dart`「默认关 → 与没有这层过滤器逐字节一致」）。
const double kBackgroundBlurDefault = 0;

/// 卡片毛玻璃的**默认强度**（只在开关打开时才用得上，默认两个开关都是关的）。
///
/// 12σ ≈ "看得出磨砂、但底下的图案还认得出轮廓"；开关一打开就能看到效果，
/// 免得"开了没反应"。
const double kCardGlassBlurDefault = 12;

/// 卡片底的**不透明度下限 · 浅色**（算账见文件头）。
const double kCardGlassFillAlphaLight = 0.65;

/// 卡片底的**不透明度下限 · 深色**（算账见文件头）。
const double kCardGlassFillAlphaDark = 0.70;

/// 按亮度取卡片毛玻璃时的底色不透明度。
double cardGlassFillAlpha(Brightness brightness) =>
    brightness == Brightness.dark
    ? kCardGlassFillAlphaDark
    : kCardGlassFillAlphaLight;

/// 夹取模糊强度（盘上脏数据 / 滑杆越界都走这里；NaN / 无穷 → 0 = 关）。
double clampGlassBlur(double value) {
  if (value.isNaN || value.isInfinite) return 0;
  return value.clamp(0, kGlassBlurMax);
}

/// 吸附到整数档（滑杆本来每格 1，这里再保险一次：落盘文本是整数）。
double snapGlassBlur(double value) => clampGlassBlur(value).roundToDouble();

/// 强度 → 盘上文本（整数；0 = 关闭）。
String formatGlassBlur(double value) => clampGlassBlur(value).round().toString();

/// 强度 → 设置页读数（0 读作「关闭」）。
String glassBlurLabel(double value) {
  final v = clampGlassBlur(value).round();
  return v <= 0 ? '关闭' : '$v';
}

/// 盘上文本 → 强度（空 / 认不出 → `null` = 保持当前值）。
double? parseGlassBlur(String? raw) {
  if (raw == null) return null;
  final value = double.tryParse(raw.trim());
  if (value == null || value.isNaN || value.isInfinite) return null;
  return clampGlassBlur(value);
}

/// **模糊自己**（背景图那张图）：把子树先当成一张位图糊掉，再画上去。
///
/// ⚠ `enabled: false`（σ = 0）时**不施加**，但不换组件类型（见文件头）。
Widget blurSelf({required double sigma, required Widget child}) {
  final s = clampGlassBlur(sigma);
  return ImageFiltered(
    // `ImageFilter.blur` 默认 `TileMode.clamp`：图边缘**不会**被糊成透明
    // （透明的话窗底会透进来，四边出现一圈白边）。
    imageFilter: ui.ImageFilter.blur(sigmaX: s, sigmaY: s),
    enabled: s > 0,
    child: child,
  );
}

/// **模糊背后**（毛玻璃卡 / 区域）：把画布上已经画好的内容糊掉，再把自己的内容画上去。
///
/// ⚠ 只对**它自己那一块矩形**生效，而矩形由调用方的裁剪决定（`CardFrame` 用
/// `ClipRRect(radius - 1)` 裁到卡片圆角里）。
Widget blurBehind({required double sigma, required Widget child}) {
  final s = clampGlassBlur(sigma);
  return BackdropFilter(
    filter: ui.ImageFilter.blur(sigmaX: s, sigmaY: s),
    enabled: s > 0,
    child: child,
  );
}

/// 毛玻璃卡片的底色（= 卡片色 @ [cardGlassFillAlpha]；**不透明那档不走这里**）。
Color cardGlassColor(BuildContext context) {
  final theme = Theme.of(context);
  return appCardColorOf(theme.colorScheme).withValues(
    alpha: cardGlassFillAlpha(theme.brightness),
  );
}
