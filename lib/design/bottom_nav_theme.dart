/// 移动端底部导航栏的**几何 / 时长 / 曲线 / 材质**常量（唯一出处）。
///
/// ⚠ 2026-10-11 有一条重要经过：这个文件曾被改成「学鸿蒙 NEXT 悬浮页签」那一套
/// （底色提到 .90、加顶部光效、内部受光面、渐变蒙层、模糊改 14、图标 19→24、文字 10→12、
/// 选中态换强调色）—— **用户看了真机之后裁定「样式不好看」，全部回滚**（见 §47.9）。
/// 现在的值 = vshell 原值，**只在选中态上做了一处增强**（见 [BottomNavGlass.activeAccent]）。
///
/// 所以：动这个文件之前先读 §47.9，别再把那套搬回来。
library;

import 'package:flutter/material.dart';

// ---------------------------------------------------------------- 几何

/// 胶囊高度（= 圆钮直径）。
const double kBottomNavBarHeight = 58;

/// 胶囊 / 圆钮的内边距（胶囊内条目因此高 46）。
const double kBottomNavPadding = 6;

/// 条目之间的间距。
const double kBottomNavItemGap = 6;

/// 胶囊与圆钮的圆角（= 高度 / 2）。
const double kBottomNavBarRadius = kBottomNavBarHeight / 2;

/// 条目的圆角（= 条目高 46 / 2）。
const double kBottomNavItemRadius =
    (kBottomNavBarHeight - kBottomNavPadding * 2) / 2;

/// 距屏幕左 / 右 / 底边的留白。
const double kBottomNavInset = 14;

/// 圆钮与胶囊之间的间距（vshell 用 margin 而不是 gap —— gap 不可动画）。
const double kBottomNavButtonGap = 8;

/// 圆钮图标字号。
const double kBottomNavButtonIconSize = 19;

/// 条目图标字号。
const double kBottomNavItemIconSize = 19;

/// 条目文字字号。
///
/// ⚠ 曾按鸿蒙规范提到 12（「≥12fp」），随整轮回滚降回 **10** ——
/// 10 配 19 才是 vshell 原比例（12+24 那套会把 46 的内容高撑爆，实测 `overflowed`）。
const double kBottomNavItemFontSize = 10;

/// 条目文字小于这个宽度就不画（否则 10px 的「智慧江财」会溢出）。
const double kBottomNavLabelMinWidth = 44;

/// 条目竖排里图标与文字之间的缝。
const double kBottomNavLabelGap = 1;

/// 滑动指示器时长 / 曲线。
const Duration kBottomNavIndicatorDuration = Duration(milliseconds: 260);
const Curve kBottomNavIndicatorCurve = Cubic(0.4, 0, 0.2, 1);

/// 圆钮收放（出现 / 消失）时长 / 曲线。
const Duration kBottomNavRevealDuration = Duration(milliseconds: 220);
const Curve kBottomNavRevealCurve = Cubic(0.4, 0, 0.2, 1);

/// 圆钮淡入淡出时长。
const Duration kBottomNavFadeDuration = Duration(milliseconds: 160);

/// 条目颜色（选中 / 未选中切换）时长。
const Duration kBottomNavColorDuration = Duration(milliseconds: 120);

/// 底栏顶到屏幕底边之间的总高（含 [kBottomNavInset]）—— 页面要按它给内容留白。
double bottomNavReservedInset(BuildContext context) =>
    kBottomNavBarHeight +
    kBottomNavInset +
    MediaQuery.viewPaddingOf(context).bottom;

/// 底栏**遮住内容**的高度（给 `BottomNavController.bottomInset` 用；含底部安全区）。
///
/// 与 [bottomNavReservedInset] 同义，只是收 `bottomInset` 数值而不是 `BuildContext`
/// （host 里在 build 期算，手上只有 `MediaQuery` 的两个数）。
double bottomNavOverlapHeight(double bottomInset) =>
    kBottomNavBarHeight + kBottomNavInset + bottomInset;

/// 底栏出现的最小窗口宽度门槛（窄屏才出）。
///
/// ⚠ 桌面端**一律不出**（[bottomNavDesktopPlatform]），这条只管窗口窄到
/// 接近手机宽度时的判据；真正的门控在 `bottomNavVisibleFor`。
double bottomNavMinWidth() => 600;

// ---------------------------------------------------------------- 材质

/// 底栏的**材质模式**（页面通过 `BottomNavController.materialOverride` 切换）。
enum BottomNavMaterial {
  /// 默认：毛玻璃（`BackdropFilter` + 半透明底）。绝大多数页面用它。
  glass,

  /// **不透明**：底栏下方是**平台视图**（WebView 等原生层）时**必须**用它。
  ///
  /// ⚠⚠ 为什么（2026-10-11 立 · 用户报「智慧江财内嵌网页底部看起来是黑的」）：
  /// 平台视图（Windows 的 WebView2 / Android 的 WebView）**不在 Flutter 的光栅管线里**，
  /// `BackdropFilter` 取样取到的是空 → 那一层渲染成**黑**，再叠上 [BottomNavGlass.background]
  /// 那层 `.66` 的深色，就是「底部发黑」。
  /// 这不是配色能修的（把 α 调高只能让黑得没那么明显），**必须把模糊整个撤掉** ——
  /// 所以这里是一个**模式**，而不是一个色值。
  solid,
}

/// 毛玻璃的配色与材质（浅色 / 深色两套）—— **vshell 原值**。
class BottomNavGlass {
  const BottomNavGlass._({
    required this.background,
    required this.solidBackground,
    required this.border,
    required this.borderLight,
    required this.shadows,
    required this.indicator,
    required this.activeForeground,
    required this.idleForeground,
    required this.hoverBackground,
    required this.pressedBackground,
    required this.activeAccent,
  });

  final Color background;

  /// **不透明底**：平台视图（WebView 等原生层）之上毛玻璃做不出来时用它
  /// （见 `BottomNavMaterial.solid`）。
  ///
  /// 取值的来路：把 [background] 那层半透明**压在最坏情况（纯黑）上**再取整 ——
  /// 于是它和玻璃态在「最暗内容」上的观感**逐值一致**，切换时不会「突然变了一块」。
  final Color solidBackground;

  /// 底下一圈**发丝描边**（负责「边界在哪」）。
  final Color border;

  /// 盖在上面的一圈**白色半透明光框线**（用户 2026-10-11 要求：
  /// 「给中间的条、左右圆加白色半透明模拟光的框线」）。
  ///
  /// 为什么是两层而不是把 [border] 直接调亮：
  /// 单靠白色在**浅色主题**下是看不出来的（白压白），只能靠发丝线兜住轮廓；
  /// 而**深色主题**下发丝线又太暗、读不出「有一层玻璃浮在上面」。
  /// 两层叠加 = 轮廓始终在 + 受光面随主题变亮，这才是玻璃边缘的观感。
  final Color borderLight;

  final List<BoxShadow> shadows;

  /// 滑动指示器（当前项的底）。
  ///
  /// ⚠ 用户 2026-10-11 二轮裁定「**取消底部变色，只图标和文本变色**」→
  /// 已置为**完全透明**。**但那个 `AnimatedPositioned` 滑块仍然保留**：
  /// 它现在是「透明但仍在补间」的一块，滑动的 260ms 时序与几何一点没变
  /// （想恢复只改这一个色值即可，见 `_PillBar` 里那段注释）。
  final Color indicator;

  /// 当前项的图标 / 文字色。
  final Color activeForeground;

  /// 其余项的图标 / 文字色。
  final Color idleForeground;

  final Color hoverBackground;
  final Color pressedBackground;

  /// 选中项的**特征色**（用户 2026-10-11 定：「使用每个功能的特征色」）。
  ///
  /// 取值出处 = `home_service_catalog.dart` 的 `HomeServiceEntry.accent`
  /// （`FeatureColors` 那张表，**已按明暗主题分档**：浅色用饱和档、深色自动提亮），
  /// 由 [bottomNavAccentFor] 按**条目标签**去对目录标题取。
  ///
  /// 为什么用「特征色」而不是鸿蒙那支蓝：整站配色是校徽红体系（§3 色彩口径），
  /// 底栏单独一支蓝会跟全应用打架；而「每个功能一个色」本来就是首页宫格与侧栏的既有语言
  /// （目录里每个入口都带自己的 accent）。底栏认同一套，观感才是连续的。
  final bool activeAccent;

  /// 深色（vshell 的默认主题 + 用户 2026-10-11 要求的光框线 / 取消底部变色）。
  static const BottomNavGlass dark = BottomNavGlass._(
    background: Color(0xA8202020), // rgba(32,32,32,.66) —— 透视 34%，玻璃看得见
    // 0xA8/255 = 0.659 → 32×0.659 = 21 = 0x15（压在纯黑上）
    solidBackground: Color(0xFF151515),
    border: Color(0x1FFFFFFF), // 发丝线：白 12%（原 .08，兜轮廓用）
    borderLight: Color(0x38FFFFFF), // 光框线：白 22% —— 深色下要亮才读得出「受光」
    shadows: <BoxShadow>[
      BoxShadow(color: Color(0x73000000), blurRadius: 30, offset: Offset(0, 10)),
      BoxShadow(color: Color(0x4D000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
    indicator: Color(0x00000000), // ← 透明：用户裁定「取消底部变色」
    activeForeground: Color(0xFFFFFFFF),
    idleForeground: Color(0xFFB8B8B8),
    hoverBackground: Color(0xC7383838),
    pressedBackground: Color(0xDB484848),
    activeAccent: true,
  );

  /// 浅色（vshell 的 `.theme-light` + 同上）。
  static const BottomNavGlass light = BottomNavGlass._(
    background: Color(0xADFFFFFF), // rgba(255,255,255,.68)
    // 0xAD/255 = 0.678 → 255×0.678 + 0×0.322 = 173 = 0xAD（压在纯黑上）
    solidBackground: Color(0xFFADADAD),
    border: Color(0x1F000000), // 发丝线：黑 12%
    // ⚠ 光框线在浅色下是**白 20% 压在白胶囊上**，单看几乎看不见 ——
    // 这不是 bug：浅色主题的「光」本来就靠**发丝线 + 投影**读出来，
    // 白色光框线的实际作用是让边缘**更润**（把发丝线的硬边糊开一点）。
    // 想验证它有没有生效，把这一档临时改成 `0xFFFFFFFF` 会明显发白。
    borderLight: Color(0x33FFFFFF),
    shadows: <BoxShadow>[
      BoxShadow(color: Color(0x2E000000), blurRadius: 30, offset: Offset(0, 10)),
      BoxShadow(color: Color(0x1A000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
    indicator: Color(0x00000000), // ← 透明：用户裁定「取消底部变色」
    activeForeground: Color(0xFF1F1F1F),
    idleForeground: Color(0xFF6B6B6B),
    hoverBackground: Color(0xE0FFFFFF),
    pressedBackground: Color(0xEBEDEDED),
    activeAccent: true,
  );

  static BottomNavGlass of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// 毛玻璃模糊：`blur(18px) saturate(160%)`。
  ///
  /// ⚠ Flutter 的 `BackdropFilter` **只有 sigma**（没有 saturate）：模糊照搬 18px，
  /// 饱和度那一半**不近似、直接不做** —— 底色那层半透明黑/白已经拿走了绝大部分观感，
  /// 再叠一层 `ColorFilter.matrix` 反而会让浅色主题的玻璃发灰。
  /// （2026-10-11 曾用 `ImageFilter.compose` 补上饱和度+亮度，随整轮回滚一并去掉。）
  static const double blurSigma = 18;
}
