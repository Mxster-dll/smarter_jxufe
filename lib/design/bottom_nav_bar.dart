/// 移动端底部导航栏本体 —— 悬浮毛玻璃胶囊 + 左右两颗圆钮（**逐值复刻 vshell**）。
///
/// 2026-10-11 立 · 用户原话：「我希望复刻一个 vsc-ui 项目中同款移动端底部导航栏，
/// 包括动画效果」。
///
/// 结构（照 vshell 的 `.vshell-nav-dock`）：
/// ```
/// dock（fixed，left/right/bottom 都是 14 + 安全区）
///  ├─ 左圆钮（可选；无项时收成 0 宽、不占位）
///  ├─ 胶囊条（flex:1 → 圆钮缺席时自动占满整行）
///  │   ├─ 滑动指示器（当前项的子节点，inset:0）
///  │   └─ 条目 × n（竖排：图标 19 + 10px 文字）
///  └─ 右圆钮（可选）
/// ```
///
/// **三条动画**（都是 vshell 实测口径，不是估的）：
/// 1. **滑动指示器**：切页时高亮从旧条目滑到新条目（`transform+width` 260ms
///    `cubic-bezier(.4,0,.2,1)`）。vshell 用 FLIP 是因为 DOM 里指示器得**搬进**当前项
///    才能保证静止态对齐；Flutter 这边不需要搬 —— 直接用 `Stack` + 补间定位，
///    静止态与动画态**同一套几何**（见 [_BottomNavStrip]）。
/// 2. **圆钮收放**：出现 / 消失走 `width 58→0 + margin→0 + scale .6 + opacity`
///    220ms（opacity 160ms）—— 胶囊被同步挤开 / 占满，不再是瞬变。
/// 3. **条目自身的颜色淡入**：`background/color` 120ms（vshell `.vshell-nav-pill-item`
///    的 `transition: background .12s ease, color .12s ease`）。
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/bottom_nav_theme.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';

/// 底栏某一条的**特征色**（选中时图标与文字的颜色）。
///
/// 用户 2026-10-11 定：「**使用每个功能的特征色**」。出处 = 首页服务目录
/// （[homeServiceEntries]）里那条入口自带的 `accent` —— 那是本仓「功能入口色」的
/// **唯一口径**（§3 色彩约定），宫格磁贴与侧栏图标都拿它着色，底栏认同一套观感才连续。
///
/// 取法是**按标签对目录标题**（`bottomNavDestinations` 里没有 title 字段，
/// 直接拿 `label` 去比最省事，也不用新增一张会漂移的对照表）：
/// `grades` 的标签「成绩」正好等于 `ImsTab.grade.title`。
///
/// 对不上时的兜底 = 主题强调色（校红）—— 保证**永远有一个可用的强调色**，
/// 不会因为目录改了标题就让底栏某个条目掉成灰的。
/// 守卫 = `test/bottom_nav_test.dart`「特征色」组（含「目录里能对上的条目标签」快照）。
Color bottomNavAccentFor({
  required String id,
  required String label,
  required Brightness brightness,
}) {
  final entries = homeServiceEntries(push: (_) {}, brightness: brightness);
  for (final entry in entries) {
    if (entry.title == label) return entry.accent;
  }
  return FeatureColors.forBrightness(brightness).cardAccent;
}

/// 中心导航条里第 [index] 条**左边**到条内左缘的距离（条内 = 去掉左右 padding）。
///
/// 公式与 `Row` 的排布**同一套**（`flex:1` + 固定 gap）—— 滑动指示器因此永远与条目
/// 同框，不需要量第二遍。vshell 用 FLIP 是因为 DOM 里指示器得**搬进**当前项才能保证
/// 静止态对齐；Flutter 这边 `Stack` + 这一个公式就同时管住了动画态与静止态。
///
/// ⚠ vshell 踩过的坑（`movePillIndicator` 的注释）：早先那种「绝对定位 + 每帧重算」的
/// 写法，在胶囊被圆钮挤宽时会把过渡反复重启，高亮变成「追着跑」—— 这里只在**条目索引
/// 或宽度变化**时改 `AnimatedPositioned` 的目标值，所以中途不会重启。
double bottomNavItemOffset({
  required double innerWidth,
  required int count,
  required int index,
  double gap = kBottomNavItemGap,
}) {
  if (count <= 0) return 0;
  final each = (innerWidth - gap * (count - 1)) / count;
  return index * (each + gap);
}

/// 底栏此刻该不该显示。
///
/// ## ⚠⚠ 2026-10-11：**暂时恒不显示**（用户裁定 · 改成菜单栏）
///
/// 用户原话：「我希望移动端先**不显示底部导航栏**，改为显示**菜单栏**」→
/// 追问后定稿：**直接复用电脑端的侧边栏**，贴左右时**抽出来盖在内容区上方**（抽屉），
/// 贴上下时与 PC 同款内联；「唯一的改变就是把展开按钮放到导航栏里」。
///
/// 所以这里**直接 `return false`**，上面那两层判据（窄屏 + 主页没用侧栏）**暂时作废**——
/// 但**一行代码都没删**：
/// - 底栏的实现（`bottom_nav_bar.dart` / `bottom_nav_host.dart` / 设置页那一节 /
///   `bottomNavPrefs`）**原样保留**；
/// - `test/bottom_nav_test.dart` 那 40 例也照旧跑（它们直接测组件与判据函数，
///   不依赖"真实组装里是否显示"）。
///
/// 想恢复：把下面这行删掉、恢复原来的 `width < Breakpoints.sidebarLayout && !homeUsesSidebar`
/// 即可（函数的三个参数刻意**保留不改**，就是为了让恢复只是一行）。
bool bottomNavVisibleFor({
  required bool desktop,
  required double width,
  required bool homeUsesSidebar,
}) {
  // 用户 2026-10-11：「移动端先不显示底部导航栏，改为显示菜单栏（＝复用侧边栏）」。
  if (true) return false;
  // ignore: dead_code
  return width < Breakpoints.sidebarLayout && !homeUsesSidebar;
}

/// 桌面平台判定（与 `home_screen.dart` 同一口径：`Theme.of(context).platform`）。
bool bottomNavDesktopPlatform(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };

/// 这条页面此刻该给底栏留多少底部空白（0 = 底栏不显示 / 不用留）。
///
/// 页面用法：`EdgeInsets.fromLTRB(12, 8, 12, 8 + bottomNavReservedInset(context))`
/// （**别用它替掉安全区** —— 函数内部已经把安全区算进去了）。
double bottomNavReservedInset(BuildContext context) {
  final media = MediaQuery.of(context);
  final desktop = bottomNavDesktopPlatform(context);
  final visible = bottomNavVisibleFor(
    desktop: desktop,
    width: media.size.width,
    // 页面这里读不到 `homeLayoutStoreProvider`（core/design 不该依赖 feature 的
    // 偏好），保守按「主页可能用侧栏」= 桌面且够宽来算：只有在**宽于**
    // [homeSidebarMinWidth] 的桌面上才可能落空，而那时窗口已宽于
    // [Breakpoints.sidebarLayout]、底栏本来就不显示 —— 两条线不重叠。
    homeUsesSidebar: desktop && media.size.width >= homeSidebarMinWidth,
  );
  return visible ? bottomNavOverlapHeight(media.viewPadding.bottom) : 0;
}

/// 一条已解析好、可以直接画的条目（id / 图标 / 文字）。
@immutable
class BottomNavItem {
  const BottomNavItem({
    required this.id,
    required this.label,
    required this.icon,
  });

  /// 条目标识（点它时回传给 [BottomNavBar.onTap]）。
  final String id;

  /// 胶囊里那一行小字。
  final String label;

  final IconData icon;
}

/// 胶囊 + 左右圆钮（**纯渲染件，不碰 Riverpod** —— 便于单测直接 pump）。
class BottomNavBar extends StatelessWidget {
  const BottomNavBar({
    super.key,
    required this.centerItems,
    this.leftItem,
    this.rightItem,
    this.activeId,
    this.activeSlot,
    this.onTap,
    this.material = BottomNavMaterial.glass,
  });

  /// 中心导航条（最多 [kBottomNavMaxItems] 条；空 = 条不画，但圆钮照旧）。
  final List<BottomNavItem> centerItems;

  /// 左 / 右圆钮（null = 无项 → 收成 0 宽、不占位）。
  final BottomNavItem? leftItem;
  final BottomNavItem? rightItem;

  /// 当前高亮的条目 id（null = 都不亮）。
  final String? activeId;

  /// 当前高亮的**圆钮槽位**（`'left'` / `'right'`）。
  ///
  /// 给了它，中心导航条就**一格都不亮** —— 页面是从圆钮进来的，中心条没有对应条目
  /// （用户口径：「左右圆钮无项时，隐藏不显示」，有项时它自己才该亮）。
  final String? activeSlot;

  /// 点某一条目（中心条与圆钮共用；参数 = [BottomNavItem.id]）。
  final void Function(String id)? onTap;

  /// 材质模式（默认毛玻璃）。
  ///
  /// ⚠ 底栏下方是**平台视图**（WebView 等原生层）时必须是 [BottomNavMaterial.solid]：
  /// 那种情形下 `BackdropFilter` 取不到背景像素，模糊层会渲染成**黑** ——
  /// 用户 2026-10-11 报的「智慧江财内嵌网页底部看起来是黑的」就是这个。
  final BottomNavMaterial material;

  @override
  Widget build(BuildContext context) {
    final glass = BottomNavGlass.of(Theme.of(context).brightness);
    final solid = material == BottomNavMaterial.solid;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    // 圆钮的特征色在这里先算好（提到局部变量：字段的 null 提升在闭包里不成立，
    // 直接写 `leftItem == null ? … : leftItem.id` 会报 `unchecked_use_of_nullable_value`）。
    final brightness = Theme.of(context).brightness;
    Color accentOf(BottomNavItem? item) => item == null
        ? glass.activeForeground
        : bottomNavAccentFor(
            id: item.id,
            label: item.label,
            brightness: brightness,
          );
    // ⚠⚠ 必须自带 `Material`（用户 2026-10-11 报「文本底部有黄色下划线」）：
    // 本栏挂在 `MaterialApp.builder` 上，而 builder 的 child **外面没有 `Material`**
    // （`material/app.dart:1038-1045`：builder 的返回值只被 `ScaffoldMessenger` /
    // `DefaultSelectionStyle` 包着；`Material` 是每个页面 `Scaffold` 自己带的）——
    // 于是这里的 `Text` 落到 `DefaultTextStyle` 的**兜底样式**：红字 + 黄色双下划线
    // （`text_style.dart` 的 `debugTextStyle`）。`type: transparency` 只补祖先、
    // 不画底色，毛玻璃照旧。
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: double.infinity,
        height: kBottomNavBarHeight + kBottomNavInset + bottomInset,
        child: Stack(
          children: [
            Positioned(
              left: kBottomNavInset,
              right: kBottomNavInset,
              bottom: kBottomNavInset + bottomInset,
              child: Row(
                children: [
                  _SideButton(
                    item: leftItem,
                    glass: glass,
                    solid: solid,
                    slot: 'left',
                    margin: const EdgeInsets.only(right: kBottomNavButtonGap),
                    active: activeSlot == 'left',
                    // 圆钮选中时同样用它自己的**特征色**（用户 2026-10-11 二轮：
                    // 「我希望左右圆也可以变色」）—— 与中间三格同一套取法。
                    activeColor: accentOf(leftItem),
                    onTap: onTap,
                  ),
                  // 胶囊条：`flex:1`（照 vshell 的 `.vshell-nav-bottombar`）——
                  // 圆钮缺席时自动占满整行、且**没有**多余的左右空档。
                  Expanded(
                    child: _PillBar(
                      items: centerItems,
                      glass: glass,
                      solid: solid,
                      activeId: activeSlot == null ? activeId : null,
                      onTap: onTap,
                    ),
                  ),
                  _SideButton(
                    item: rightItem,
                    glass: glass,
                    solid: solid,
                    slot: 'right',
                    margin: const EdgeInsets.only(left: kBottomNavButtonGap),
                    active: activeSlot == 'right',
                    activeColor: accentOf(rightItem),
                    onTap: onTap,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 毛玻璃表面（**鸿蒙材质三层**里最下面那层：模糊 + 底色 + 描边 + 顶部高光 + 阴影）。
///
/// 圆角与尺寸由调用方给：胶囊 29 / 圆钮 50%。
class _Glass extends StatelessWidget {
  const _Glass({
    required this.glass,
    required this.radius,
    required this.child,
    this.semanticLabel,
    this.solid = false,
  });

  final BottomNavGlass glass;
  final double radius;
  final Widget child;
  final String? semanticLabel;

  /// **不透明模式**：不做 `BackdropFilter`、底色换成不透明的。
  ///
  /// ⚠ 用在「底栏下方是平台视图（WebView 等原生层）」的页面上 —— 那时
  /// `BackdropFilter` 取不到背景像素、会渲染成黑色（见 `BottomNavMaterial.solid`）。
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        // 不透明模式下用不透明底：既盖住底下那层取不到像素的模糊，
        // 也保证文字对比度不会随内容变。
        color: solid ? glass.solidBackground : glass.background,
        borderRadius: r,
        // 第 1 层描边 = **发丝线**（黑/白 12%）：负责「边界在哪」。
        // ⚠ 不透明模式下**不画**：没有模糊层压着，这根线会显得脏（看着像嵌了一圈灰边）。
        border: solid ? null : Border.all(color: glass.border),
        boxShadow: glass.shadows,
      ),
      child: ClipRRect(
        borderRadius: r,
        child: solid
            // ⚠ **完全不放 `BackdropFilter`**（而不是「放了但看不见」）：
            // 在平台视图上它不只是无效，还会让这一块走额外的合成路径。
            ? _withBorderLight(r, child)
            : BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: BottomNavGlass.blurSigma,
                  sigmaY: BottomNavGlass.blurSigma,
                ),
                child: _withBorderLight(r, child),
              ),
      ),
    );
  }

  /// 内容 + 最上层那圈**白色半透明光框线**（用户 2026-10-11 要求）。
  Widget _withBorderLight(BorderRadius r, Widget child) {
    return Stack(
      children: [
        Semantics(label: semanticLabel, container: true, child: child),
        // 第 2 层描边 = 光框线。
        // ⚠ **只画框线本身，不加外扩光晕**（用户 2026-10-11 二轮明确：
        // 「我不要外扩光晕，我只要你修改框线」）。第一版配了
        // `BoxShadow(blurRadius: 6)` 想模拟「光糊在边上」，被否掉了 ——
        // 那会让边缘发虚、看着像描边没对齐。
        // ⚠ 不能改用 `BoxDecoration` 的 `border` 画它：`Border.paint` 有断言
        // 「A borderRadius can only be given on borders with uniform colors」。
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: r,
                border: Border.all(color: glass.borderLight),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 中心导航条：毛玻璃胶囊 + 滑动指示器 + n 个条目。
class _PillBar extends StatelessWidget {
  const _PillBar({
    required this.items,
    required this.glass,
    required this.solid,
    required this.activeId,
    required this.onTap,
  });

  final List<BottomNavItem> items;
  final BottomNavGlass glass;

  /// 不透明模式（见 [BottomNavMaterial.solid]）—— 透传给 `_Glass`。
  final bool solid;
  final String? activeId;
  final void Function(String id)? onTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final activeIndex = activeId == null
        ? -1
        : items.indexWhere((e) => e.id == activeId);
    return SizedBox(
      height: kBottomNavBarHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inner =
              constraints.maxWidth - kBottomNavPadding * 2;
          final each = items.isEmpty
              ? 0.0
              : (inner - kBottomNavItemGap * (items.length - 1)) /
                    items.length;
          return _Glass(
            glass: glass,
            solid: solid,
            radius: kBottomNavBarRadius,
            semanticLabel: '底部导航',
            child: Padding(
              padding: const EdgeInsets.all(kBottomNavPadding),
              child: Stack(
                children: [
                  // 指示器**仍然在**（几何与 260ms 补间一点没变），只是 `glass.indicator`
                  // 现在是**完全透明** —— 用户 2026-10-11 裁定「取消底部变色，只图标和文本
                  // 变色」。想恢复那层底：把 `glass.indicator` 改回不透明即可，
                  // **这里一行都不用动**。
                  if (activeIndex >= 0 && each > 0)
                    AnimatedPositioned(
                      duration: kBottomNavIndicatorDuration,
                      curve: kBottomNavIndicatorCurve,
                      left: bottomNavItemOffset(
                        innerWidth: inner,
                        count: items.length,
                        index: activeIndex,
                      ),
                      top: 0,
                      width: each,
                      height: constraints.maxHeight - kBottomNavPadding * 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: glass.indicator,
                          borderRadius: BorderRadius.circular(
                            kBottomNavItemRadius,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: kBottomNavItemGap),
                        Expanded(
                          child: _PillItem(
                            item: items[i],
                            glass: glass,
                            active: i == activeIndex,
                            // 选中态的颜色 = **该功能的特征色**（用户 2026-10-11 定）。
                            // 取法见 `bottomNavAccentFor`：按条目标签去首页服务目录
                            // 取那条入口的 `accent`（已按明暗主题分档）。
                            activeColor: bottomNavAccentFor(
                              id: items[i].id,
                              label: items[i].label,
                              brightness: Theme.of(context).brightness,
                            ),
                            onTap: onTap,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 一个条目（竖排图标 + 文字，圆角胶囊底由指示器画）。
class _PillItem extends StatefulWidget {
  const _PillItem({
    required this.item,
    required this.glass,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final BottomNavItem item;
  final BottomNavGlass glass;
  final bool active;

  /// 选中时图标与文字的颜色（= 该功能的特征色，见 `bottomNavAccentFor`）。
  final Color activeColor;

  final void Function(String id)? onTap;

  @override
  State<_PillItem> createState() => _PillItemState();
}

class _PillItemState extends State<_PillItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final glass = widget.glass;
    final active = widget.active;
    return Semantics(
      button: true,
      selected: active,
      label: widget.item.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () => widget.onTap?.call(widget.item.id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.ease,
            decoration: BoxDecoration(
              color: _pressed
                  ? glass.pressedBackground
                  : (_hovered ? glass.hoverBackground : Colors.transparent),
              borderRadius: BorderRadius.circular(kBottomNavItemRadius),
            ),
            child: LayoutBuilder(
              // 文字窄了就不画（照 vshell 的观感：条被挤窄时先丢文字、图标照旧）——
              // 按**本行此刻多宽**决定而不是按布尔，动画中间帧才不会 overflow。
              builder: (context, constraints) {
                final showLabel =
                    constraints.maxWidth >= kBottomNavLabelMinWidth;
                // 选中 = 该功能的特征色；未选中 = 原 vshell 的 idle 色。
                final fg = active
                    ? widget.activeColor
                    : glass.idleForeground;
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      widget.item.icon,
                      size: kBottomNavItemIconSize,
                      color: fg,
                    ),
                    if (showLabel) ...[
                      const SizedBox(height: kBottomNavLabelGap),
                      Text(
                        widget.item.label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontSize: kBottomNavItemFontSize,
                          height: 1.1,
                          color: fg,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 左右圆钮：出现 / 消失是**动画**的（`width 58→0 + margin→0 + scale .6 + opacity`）。
class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.item,
    required this.glass,
    required this.solid,
    required this.slot,
    required this.margin,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final BottomNavItem? item;
  final BottomNavGlass glass;

  /// 不透明模式（见 [BottomNavMaterial.solid]）—— 透传给 `_Glass`。
  final bool solid;

  final String slot;
  final EdgeInsets margin;
  final bool active;

  /// 选中时图标颜色（= 该圆钮那一项的特征色，见 `bottomNavAccentFor`）。
  final Color activeColor;

  final void Function(String id)? onTap;

  @override
  Widget build(BuildContext context) {
    final shown = item != null;
    final hiddenMargin = slot == 'left'
        ? margin.copyWith(right: 0)
        : margin.copyWith(left: 0);
    return AnimatedContainer(
      // 槽位 key：圆钮的显隐是**几何**（宽 58↔0），守卫按它量宽度。
      key: Key('bottomNavSideButton-$slot'),
      duration: kBottomNavRevealDuration,
      curve: kBottomNavRevealCurve,
      width: shown ? kBottomNavBarHeight : 0,
      height: kBottomNavBarHeight,
      margin: shown ? margin : hiddenMargin,
      child: ClipRRect(
        // 收起时宽度归零 → 内容必须一起被裁掉（否则圆钮「压扁」成椭圆）。
        borderRadius: BorderRadius.circular(kBottomNavBarRadius),
        child: AnimatedOpacity(
          duration: kBottomNavFadeDuration,
          opacity: shown ? 1 : 0,
          child: AnimatedScale(
            duration: kBottomNavRevealDuration,
            curve: kBottomNavRevealCurve,
            scale: shown ? 1 : 0.6,
            child: IgnorePointer(
              ignoring: !shown,
              child: _Glass(
                glass: glass,
                solid: solid,
                radius: kBottomNavBarRadius,
                semanticLabel: item?.label,
                child: _SideButtonBody(
                  item: item,
                  glass: glass,
                  active: active,
                  activeColor: activeColor,
                  onTap: onTap,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SideButtonBody extends StatefulWidget {
  const _SideButtonBody({
    required this.item,
    required this.glass,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final BottomNavItem? item;
  final BottomNavGlass glass;
  final bool active;

  /// 选中时图标颜色（= 该圆钮那一项的特征色）。
  final Color activeColor;

  final void Function(String id)? onTap;

  @override
  State<_SideButtonBody> createState() => _SideButtonBodyState();
}

class _SideButtonBodyState extends State<_SideButtonBody> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (item == null) return const SizedBox.expand();
    final glass = widget.glass;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () => widget.onTap?.call(item.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.ease,
          color: _pressed
              ? glass.pressedBackground
              : (_hovered ? glass.hoverBackground : Colors.transparent),
          child: Center(
            child: Icon(
              item.icon,
              size: kBottomNavButtonIconSize,
              // 圆钮选中时也换成**它自己的特征色**（用户 2026-10-11 二轮要求）。
              color: widget.active
                  ? widget.activeColor
                  : glass.idleForeground,
            ),
          ),
        ),
      ),
    );
  }
}
