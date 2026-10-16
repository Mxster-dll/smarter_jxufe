/// 左侧导航栏视图（仅电脑端宽窗口；判定见 `domain/home_layout.dart`）。
///
/// 用户 2026-09-15 裁定：
/// - 第 1 条：侧栏按分组列出全部服务；
/// - 第 2 条（同日二轮，**推翻了本文件旧注释里「点它直接 push 功能页」的写法**）：
///   「点击左侧导航栏后，不是跳转页面，而是直接在右侧显示原跳转页面，并取消原
///   页面的返回按钮」→ 侧栏只负责**选中**（[onSelect]/[selectedTitle]），页面由
///   `HomeScreen` 装进右侧的 `HomeDetailPane`（面板自带 Navigator，见该文件）。
///   返回按钮的取消是自动的：内嵌页在面板路由栈里是首页 → `canPop == false`
///   → 各页 AppBar 不再画返回键（`ims_tab_container.dart` / `data_center_screen.dart`
///   两处硬编码返回键已改为按 `canPop` 判定）。
///
/// 顶部固定一行「数据一览」= 未选中任何服务时的右侧概览（[onOverview] 为 null
/// 时不渲染，测试与旧调用点因此不受影响），**紧跟其后**是
/// [HomeServiceEntry.sidebarPinned] 的条目（2026-09-19 起只有「AI 助手」一条，
/// 用户要求它「和"数据一览"下方紧贴」）。这两行同样不画分割线、不插分组标题。
///
/// ⚠ 「数据一览」与它下面第一个分组（`HomeServiceGroup.values[0]` = 「教务系统」）
/// 之间**不画分割线**（用户 2026-09-17：「桌面端主页的侧边导航栏里，顶部"数据
/// 一览"和教务系统之间不要显示分割线」）—— 靠分组标题自身的上内边距（14）留白
/// 即可。分组之间本来就没有分割线，别再加回来（列表里唯一的另一条线在底部
/// 固定区上方，那条不动）。
///
/// 底部固定区（用户 2026-09-16 裁定：「桌面端把标题栏里的头像和设置都应该改到
/// 侧边导航栏，设置在下，头像在上，并且这两个是固定在底部不浮动的」）：由调用方通过
/// [footer] 传入（用 [HomeSidebarFooterRow] 拼行），渲染在滚动区**之外** ——
/// 服务列表再长也压不到它。
///
/// **卡片形态**（用户 2026-10-09 二轮：「我希望 内容区一个卡片、侧栏一个卡片，然后
/// 都是在设置了可选的」+「要阴影」）：[card] = true 时整条侧栏是一张圆角卡片
/// （圆角 / 描边 / 阴影见 `lib/design/card_frame.dart`），底色换成「卡片色」；
/// 外圈那道缝由调用方（`home_screen.dart`）按边留（见那边的 `_buildSidebarBody`）。
///
/// **可收起**（用户 2026-10-09 七轮：「我希望侧边栏可收起」）：[collapsed] = true 时
/// 只留一条 [collapsedWidth] 的窄轨（**图标与选中胶囊照旧**，十一轮口径）。
/// 收起状态由页面 State 持有、调用方切换；**没有做持久化**（与
/// `_selectedService` 同口径：切走再回来是展开的）。
/// ⚠ **收起后仍然是卡片**（十八轮）：[card] 与 [collapsed] **互不影响**。
library;

// ⚠ `gestures.dart` 是**为横置的滚轮**加的（`PointerScrollEvent`）——
// `material.dart` 不再导出它（2026-10-11 实测：不 import 就 `undefined`）。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/card_frame.dart';
import 'package:smarter_jxufe/design/glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_shadow.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';

/// 概览行文案（也是它在侧栏里的 Key 后缀）。
const String homeSidebarOverviewTitle = '数据一览';

/// 展开 / 收起侧栏那枚按钮的 Key（展开态在工具栏行尾，收起态在列表下方）。
/// 标题栏里那枚「展开 / 收起侧边栏」的 Key（2026-10-09 从侧栏挪到标题栏）。
const Key homeSidebarTitleBarToggleKey = Key('homeSidebarTitleBarToggle');
const Key homeSidebarToggleKey = Key('homeSidebarToggle');

/// 底部固定区：AI 助手行的 Key（2026-10-11 从顶部固定项移到这里）。
const Key homeSidebarAiKey = Key('homeSidebarAi');

/// 底部固定区：设置行的 Key。
const Key homeSidebarSettingsKey = Key('homeSidebarSettings');

/// 侧栏底部固定区的两行（2026-10-09 五轮起它们和目录条目一样**选中后显示在右侧内容区**）。
///
/// ⚠ **2026-10-11 起改成「AI 助手 / 设置」两行**（用户当轮口径）：
/// - 「我的」那行**整行撤掉**（原话：「把"我的"移入设置页顶部置顶卡片，然后点击进入"我的"页」）
///   —— 它连同头像一起搬进了设置页顶部那张置顶卡，`homeSidebarProfileKey` 随之删除；
/// - AI 助手**从顶部固定项移到底部**（原话：「把 ai 功能从顶部移动到底部固定区」「侧边栏顶部不留 AI 了」），
///   于是 2026-09-19 那条「AI 助手在侧边栏放到和"数据一览"下方紧贴」作废，
///   catalog 里的 `sidebarPinned` 也一并删掉（**宫格照旧第一格，不动**）。
enum HomeSidebarFooter {
  /// 星芒行 =「AI 助手」。
  ai,

  /// 齿轮行 =「设置」。
  settings,
}

/// 侧栏一行的**圆角高亮胶囊**（用户 2026-10-09 十轮：「我希望改成圆角高亮，侧边条
/// 改成短的圆角的」—— 取代原来那条通高的 3px 左侧指示条）。
///
/// 用它的是：目录行 / 顶部「数据一览」/ 底部固定区两行 —— 四类行**共用一套**
/// （[HomeSidebar._rowShell] 与 [HomeSidebarFooterRow] 都调这里）。
///
/// 三个口径：
/// - 胶囊**上下各留 [pillVerticalInset]**（行高 38 → 胶囊高 30）：不缩的话圆角一贴到
///   上下边缘就看不出来，读起来还是"整条色块"；缩完之后左右圆角才是明确的圆角；
/// - **左右各退 [HomeSidebar.pillInset]**（默认 4）：所以圆角不会切到侧栏边缘 ——
///   侧栏是卡片时，那圈留白落在卡片底色上（正确的观感）；侧栏是通栏色块时，就是
///   同色留白（用户 2026-10-09 十轮裁定：**简单退一个固定 4 就够**，不按卡片形态分档）；
/// - **描边很淡**：`AppColors.hairline` 再乘 0.4 —— 深色下不给（10% 白已经够分界）。
///   ⚠ 加上它是为了**浅色下的白卡**：`primary @ 10%` 那种淡红叠在纯白上几乎看不出边界，
///   有一圈同色描边圆角才读得出来（那是本应用的默认形态）——这是本轮唯一超出
///   「只用填充色」的一笔，用户否掉的话删掉这一行即可。
BoxDecoration sidebarPillDecoration(
  BuildContext context,
  Color accent, {
  required bool selected,
}) => BoxDecoration(
  color: selected ? AppColors.tint(context, accent, 0.12) : null,
  borderRadius: BorderRadius.circular(HomeSidebar.pillRadius),
  border: selected ? Border.all(color: _pillBorderColor(context, accent)) : null,
);

Color _pillBorderColor(BuildContext context, Color accent) {
  if (AppColors.isDark(context)) {
    return AppColors.tintBorder(context, accent, 0.0);
  }
  return AppColors.hairline(context, 0.4);
}


/// 横置时竖排**一行**字实际占多高。
///
/// ⚠ **估大了和估小了都出事**（两轮 bug 都栽在这个数上）：
/// - 估**小**（19）：收起态那 8 高的余量被判成"还放得下 1 行" → `RenderFlex overflowed`；
/// - 估**大**（22）：行数少判 → 要更多列 → 超宽 → 还是截字。
///
/// 取 **20**：13.5 号字一行实测约 19，20 留一点余量。
const double _verticalLineHeight = 20;

/// 横置时图标位的边长 —— **就是图标自己的 18**（不留额外白）。
///
/// ⚠ 竖置那边是 30（要给**头像外径 30** 留位），横置这两格只有 18 的图标，
/// 照抄那个数就会左右各多出 6 的白（用户读到的就是「很不贴」）。
const double _hIconBoxSize = 18;

/// 横置时图标与文字之间的缝。
const double _hIconGapSize = 2;

/// 横置时固定区**两格之间**的缝（用户 2026-10-11：「我希望固定区两项的间距应该缩小」）。
///
/// ⚠ 原来是 `pillInset × 2 = 8`；横置这两格本来就窄（内容各约 33），缝占 8 很扎眼。
/// 取 **2**：两格各自的胶囊内边距还有 6，实际视觉间隔 = 6+2+6 = 14，仍读得出是两块。
const double _hFooterGap = 2;

/// 横置时**图标上方的固定留白** —— 让每格的图标落在**同一条水平线**上。
///
/// ⚠ 用户 2026-10-11：「图标对齐（成一条直线）」。图标是"钉住"的，
/// 所以它的 y = 本留白（加外层那几像素内边距），**与文字有几行无关**。
///
/// 取值 **12**：目录行的图标位落在 y=18、固定区那两格落在 y=20（两者只差 2px，
/// 肉眼是一条线），同时 4 行文字**刚好**放得下（`12 + 18 + 2 + 4×20 ≤ 112`）——
/// 14 会多出 2px 让最长的标题溢出（实测 `RenderFlex overflowed by 2.0 pixels`）。
const double _hIconTopInset = 12;


/// 侧栏底部固定区的一行：左内边距 / 行高与上方服务行同口径（图标或头像 + 标签）。
///
/// [selected] 与目录行同一套选中观感（**圆角胶囊高亮** + 字重）——侧栏底部这两行
/// 也是右栏的内容来源之一，选中态不能只有目录行有（用户 2026-10-09 五轮；
/// 十轮把高亮从"左侧通高指示条"改成圆角胶囊，见 [sidebarPillDecoration]）。
///
/// ⚠ **不自带左右外边距**：内嵌在侧栏里时由 [HomeSidebar] 那层给（连同缩进），
/// 这样胶囊与目录行**左右对齐**；单独用（旧调用点 / 测试）时就是通栏一行。
class HomeSidebarFooterRow extends StatelessWidget {
  final Widget leading;
  final String label;
  final VoidCallback onTap;

  /// 本行是不是右栏当前显示的内容。
  final bool selected;

  /// 选中胶囊的强调色（默认主题色，与「目录行 / 数据一览」同口径）。
  final Color? accent;

  /// 图标色（`null` = 跟随正文色 `scheme.onSurface`）。
  ///
  /// ⚠ 2026-10-11 加（用户：「为什么底部悬停的两个功能图标没有颜色，而是白色」）：
  /// 这两行的图标原来**写死跟随正文色** —— 深色主题下就是**白**、浅色下是深灰，
  /// 与上方目录行 /「数据一览」那套「**图标拿功能特征色**」的语言不一致
  /// （目录行见 [_HomeSidebarState._row] 的 `Icon(item.icon, color: item.accent)`）。
  /// 现在由调用方把特征色传进来，两处终于同一套。
  final Color? iconColor;

  /// 本行画在**横置的侧栏**里（图标在上、文字逐字竖排在下）。
  ///
  /// ⚠ 默认 false = 竖置那一套（图标在左、文字横排），**旧调用点逐值不变**。
  /// 由 [HomeSidebar] 装配时按方向统一给，调用方（`home_screen.dart`）不用管。
  final bool horizontal;

  const HomeSidebarFooterRow({
    super.key,
    required this.leading,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.accent,
    this.iconColor,
    this.horizontal = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accentColor = accent ?? scheme.primary;
    final horizontal = this.horizontal;
    // 图标色：显式给了就用它，否则跟随正文色（与改动前逐值一致 —— 旧调用点不受影响）。
    //
    // ⚠ 用 `IconTheme` 包住 `leading` 而不是让调用方自己给 `Icon(color:)`：
    // `leading` 是个 `Widget`（可能不是裸 `Icon`），包一层能**同时**管住
    // 「窄轨只画图标」与「宽态图标 + 文字」两条分支 —— 下面那两处 `leading` 引用
    // 都不用改，将来换成别的图标件也自动生效。
    final iconWidget = IconTheme.merge(
      data: IconThemeData(color: iconColor ?? scheme.onSurface),
      child: leading,
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        // ⚠ 横置时这一格**不再吃固定行高** —— 它要跟着轨道高（细横轨 40 / 展开 232），
        // 由外层 `Column(root).stretch` 给；竖置仍是那个 46。
        height: horizontal ? null : HomeSidebar.footerRowHeight,
        padding: horizontal
            ? const EdgeInsets.symmetric(
                horizontal: HomeSidebar.pillVerticalInset,
              )
            : const EdgeInsets.symmetric(
                vertical: HomeSidebar.pillVerticalInset,
              ),
        // ⚠ `AnimatedContainer`（与目录行的 `_rowShell` 同口径，见那边的注释）：
        // 底部固定区这两行的选中胶囊也要淡入淡出，不然"目录行会动、这两行瞬切"。
        child: AnimatedContainer(
          duration: HomeSidebar.pillDuration,
          curve: Curves.easeOutCubic,
          // ⚠ 横置时**高度夹到内容**（2026-10-11）：外层那一格是 300 高的横幅，
          // 不夹的话胶囊会被拉到整格那么高（实测 `38x300`）。
          // 高 118 是按"图标 30 + 缝 2 + 3 行竖排文字（3×17.5≈53）+ 上下内边距 12"
          // 算的 —— 见 [horizontalFooterMaxLines]。
          height: horizontal ? HomeSidebar.horizontalFooterCellHeight : null,
          decoration: sidebarPillDecoration(
            context,
            accentColor,
            selected: selected,
          ),
          padding: horizontal
              ? const EdgeInsets.symmetric(
                  vertical: HomeSidebar.pillHorizontalPadding,
                )
              : const EdgeInsets.symmetric(
                  horizontal: HomeSidebar.pillHorizontalPadding,
                ),
          alignment: horizontal ? Alignment.topCenter : Alignment.centerLeft,
          // ⚠⚠ **横置那一支不用 `LayoutBuilder`**（2026-10-11 · 用户：
          // 「我感觉固定区还是很宽，为什么不能适应宽度」）：
          // `LayoutBuilder` **不支持内在尺寸** —— 有它在，`IntrinsicWidth` 那条
          // "按内容自适应宽"的路就走不通（实测
          // `_RenderLayoutBuilder does not support returning intrinsic dimensions`）。
          // 横置的几何是**固定的**（高 [HomeSidebar.horizontalFooterCellHeight]，
          // 文字行数由 [_VerticalLabel] 按可用高自适应），所以这里能直接判常量、
          // 把 `LayoutBuilder` 让给需要自适应的地方。
          child: horizontal
              // ⚠⚠ **横置这一格的高度必须"跟着可用高走"，不能写死**
              // （2026-10-11 · 用户报「折叠时，固定区也有 ui 报错」）：
              // 收起态的横轨只有 [kSidebarCollapsedExtent] 40 高，而展开态那一格是 140 ——
              // 写死 140 塞进 40 里就是 `RenderFlex overflowed by 11 pixels`（实测）。
              // 用 `LayoutBuilder` 夹一下：放得下就按目标高（140），放不下就按可用高。
              ? LayoutBuilder(
                  builder: (context, constraints) {
                    final want =
                        HomeSidebar.horizontalFooterCellHeight;
                    final room = constraints.maxHeight;
                    final h = room.isFinite
                        ? (room < want ? room : want)
                        : want;
                    return SizedBox(
                      // ⚠ 高度取"目标高"（= 一格高，与目录行同源），放不下才按可用高。
                      height: h,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        // ⚠ **图标钉在固定 y 上**（与目录行同一套：上面垫 [_hIconTopInset]），
                        // 这样固定区那两格的图标与目录行的图标**落在同一条线上**。
                        children: [
                          // ⚠ **图标上那点垫高只在放得下时才加**（与下面"放不下就不画文字"
                          // 同一套口径）：收起时那一格只有 40 高、内高 32，而
                          // 「垫高 12 + 图标 18 + 缝 2」正好 32 —— 再加就顶破
                          // （实测 `RenderFlex overflowed by 2.0 pixels`）。
                          // 紧的时候**只留图标、居中**，这也是收起态该有的样子。
                          if (h >=
                              _hIconTopInset +
                                  _hIconBoxSize +
                                  _hIconGapSize +
                                  _verticalLineHeight)
                            const SizedBox(height: _hIconTopInset),
                          // ⚠ 图标位**就是图标自己的边长**（[_hIconBoxSize] = 18），
                          // 不再套竖置那个"给头像留的 30" —— 否则左右各白 6（用户：「很不贴」）。
                          SizedBox(
                            width: _hIconBoxSize,
                            height: _hIconBoxSize,
                            child: Center(child: iconWidget),
                          ),
                          // ⚠⚠ **放不下就别画文字**（2026-10-11 · 收起态实测
                          // `RenderFlex overflowed by 4.0 pixels`，真凶就是这个 `Column`）：
                          // 收起时那一格只给 40 高，扣掉图标上留白 12 + 图标 18 + 缝 2
                          // 只剩 8，而一行字本身要 20 —— 画哪个字都溢出。
                          // 口径与目录行 `_iconAndLabel` **完全同一套**（放不下只画图标）。
                          if (h >=
                              _hIconTopInset +
                                  _hIconBoxSize +
                                  _hIconGapSize +
                                  _verticalLineHeight) ...[
                            const SizedBox(height: _hIconGapSize),
                            Flexible(
                              child: _VerticalLabel(
                                text: label,
                                // ⚠ 容量**由外面给**（同一份口径），别让本件自己再推一套
                                rows: _horizontalCapacity(
                                  label.characters
                                      .where((c) => c.trim().isNotEmpty)
                                      .length,
                                ).rows,
                                cols: _horizontalCapacity(
                                  label.characters
                                      .where((c) => c.trim().isNotEmpty)
                                      .length,
                                ).cols,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: scheme.onSurface,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final room = constraints.maxWidth;
                    if (!room.isFinite || room < 30 + 10 + 24) {
                      return iconWidget;
                    }
                    final labelWidth = (room - 30 - 10).clamp(
                      0.0,
                      double.infinity,
                    );
                    return Row(
                      children: [
                        SizedBox(
                          width: 30,
                          height: 30,
                          child: Center(child: iconWidget),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: labelWidth,
                          child: Stack(
                            clipBehavior: Clip.hardEdge,
                            alignment: AlignmentDirectional.centerStart,
                            children: [
                              SizedBox(
                                width: labelWidth,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: scheme.onSurface,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  /// 横置时这一格**按内容算出来的宽**（自我量测，不走 `IntrinsicWidth`）。
  ///
  /// ## 为什么不用 `IntrinsicWidth`
  ///
  /// 用户 2026-10-11：「我感觉固定区还是很宽，为什么不能适应宽度」——
  /// 之前那版是我用**常量**估的宽（100 → 68 → 46），估一次偏一次。
  /// `IntrinsicWidth` 本来是正解，但它撞上这一支里的 `LayoutBuilder`
  /// （`_VerticalLabel` 要按可用高自适应行数）——
  /// `_RenderLayoutBuilder does not support returning intrinsic dimensions`。
  ///
  /// ✅ 所以**自己量**：这一格的宽 = 图标 30 + 缝 10 + **文字实际宽度**（取最长那个字，
  /// 因为竖排是逐字换行），再加上胶囊的左右内边距。
  /// 直接问 `TextPainter`，比估常量准，也不受"有几个字、字多宽"影响。
  double computeHorizontalWidth(BuildContext context) {
    if (!horizontal) return 0;
    final glyphs = label.characters.where((c) => c.trim().isNotEmpty).toList();
    if (glyphs.isEmpty) return _hIconBoxSize + HomeSidebar.pillHorizontalPadding * 2;
    var widest = 0.0;
    for (final ch in glyphs) {
      final painter = TextPainter(
        text: TextSpan(text: ch, style: _labelStyle),
        textDirection: Directionality.of(context),
      )..layout();
      if (painter.width > widest) widest = painter.width;
    }
    final cap = _horizontalCapacity(glyphs.length);
    return _hIconBoxSize +
        _hIconGapSize +
        widest * cap.cols +
        HomeSidebar.pillHorizontalPadding * 2;
  }

  /// 标签用的字面样式（量宽与画出来必须是同一份，否则量了也白量）。
  TextStyle get _labelStyle => TextStyle(
    fontSize: 13.5,
    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
  );

  /// 横置时图标位的边长 —— **就是图标自己的 18**（不留额外白）。
  ///
  /// ⚠ 竖置那边是 30（要给**头像外径 30** 留位），横置这两格只有 18 的图标，
  /// 照抄那个数就会左右各多出 6 的白（用户读到的就是「很不贴」）。


  /// 横置时图标与文字之间的缝。

}

/// 横置时**竖排文字放得下几行几列** —— 全侧栏**唯一**的出处。
///
/// ## ⚠ 为什么必须只有一处（2026-10-11 · 用户：「各功能的文本都显示不全」）
///
/// 竖排的容量 = 行 × 列，而这两者**互相牵制**（行少了就要折列、列多了就超宽）。
/// 之前三处各推一套：
/// - `HomeSidebarFooterRow.computeHorizontalWidth` 按"固定区那 140 高"推行数；
/// - `_VerticalLabel` 按**自己收到的高**推（它**看不到**上方图标占掉的几十像素）；
/// - `_HomeSidebarState._iconAndLabel` 又按另一份约束推。
///
/// 结果就是"外层说放得下、内层却截了字"：目录行的实际可用高只有
/// `kSidebarHorizontalRowHeight 92 − 图标 18 − 缝 2 − 胶囊上下内边距 12 = 60`，
/// 而内层只看到 57 → 判 2 行 → 4 字标题被截成 `数/据…`。
///
/// 现在统一按**行高那一档**（最小的那个）算，宁可多折一列，也不让两边对不上。
({int rows, int cols}) _horizontalCapacity(int charCount) {
  const labelH =
      kSidebarHorizontalRowHeight -
      _hIconBoxSize -
      _hIconGapSize -
      HomeSidebar.pillHorizontalPadding * 2;
  final rows = (labelH / _verticalLineHeight).floor().clamp(1, 8);
  // ⚠⚠ **永远单列**（用户 2026-10-11：「文本应该是单列」）：
  // 格子高是按"最长标题（4 个汉字）"撑够的，单列一定放得下 ——
  // 折列会让文字拐到第二列去，那就不是竖排了。
  // 只有超过 4 字（当前侧栏文案没有）才留个折列的兜底，免得又出现截字。
  final need = ((charCount + rows - 1) ~/ rows).clamp(1, charCount);
  return (rows: rows, cols: need);
}



/// 左侧导航栏。
class HomeSidebar extends StatefulWidget {
  final List<HomeServiceEntry> entries;

  /// 本栏**贴哪一边**（上 / 下 / 左 / 右）。
  ///
  /// 用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，其中在上下时，
  /// 文本改成竖向显示」。
  ///
  /// ⚠ **默认 [HomeSidebarSide.left]**：这是改造前的唯一形态，
  /// 老调用点（含既有测试）不传也逐值不变。
  ///
  /// ⚠ 方向带来的差异**不在这里判**（`isHorizontal` / 谁是主排轴 / 文字竖不竖排 /
  /// 收起缩哪条边），一律问 [HomeSidebarSide] —— 那些判据只写一份，见
  /// `domain/home_sidebar_side.dart` 的文件头。
  final HomeSidebarSide side;

  /// 栏宽（默认 [homeSidebarWidth]）。**横置时按"长度"理解**。
  final double width;

  /// 当前选中的服务标题；`null` = 没选中目录条目（可能是概览，也可能是底部固定区
  /// 那两行之一 —— 概览高亮另看 [overviewSelected]，别再拿 null 当判据）。
  final String? selectedTitle;

  /// 顶部「数据一览」是不是当前选中项。
  ///
  /// 默认 = `selectedTitle == null`（旧调用点原样）。**底部固定区那两行选中时必须传
  /// false** —— 它们不是目录条目，`selectedTitle` 同样为 null，不区分就会「上下一同
  /// 高亮」（用户 2026-10-09 五轮报的那个 bug）。
  final bool? overviewSelected;

  /// 底部固定区那两行**是不是当前选中项**（默认 false）。
  ///
  /// 为什么要这两个参数：那两行不是目录条目，`selectedTitle` 也是 null，
  /// 光靠"目录里没选中"分不出「选中了底部那两行」和「选中了概览」。
  ///
  /// ⚠ 2026-10-10 起因**高亮框**需要它们：框要能飞到那两行上去。从前认不出它们 →
  /// `_selectedRowKey()` 返回 null → 框直接消失，用户点「我的 / 设置」时看到"啪"地一闪
  /// （原话：「位置会闪动」）。
  final bool footerSelected;

  /// 底部固定区选中的是「设置」还是「AI 助手」（仅在 [footerSelected] 为 true 时有意义）。
  final bool settingsSelected;

  /// 底部两行**各自的高亮强调色**（`null` = 回落主题色）。
  ///
  /// 用户 2026-10-11：「那设置的高亮框应该也要应用设置的颜色」——
  /// 那两行的图标色是调用方给的（设置 = 中性灰、AI = 主题红），**高亮胶囊也要同一套**，
  /// 否则会出现"图标是灰的、高亮框是红的"这种两处对不上。
  ///
  /// ⚠ 必须由调用方传、不能在这里现取：`HomeSidebar` 拿不到那两行的功能色
  /// （设置压根不在服务目录里，没有可查的 `accent`）。飞行的那个胶囊也读这两个值
  /// （见 `_accentOfCurrent()`），所以补间途中会从旧色渐变到新色。
  final Color? aiAccent;
  final Color? settingsAccent;

  /// 点击服务条目。为 null 时回落到条目自带的 [HomeServiceEntry.onTap]。
  final ValueChanged<HomeServiceEntry>? onSelect;

  /// 点击顶部「数据一览」；为 null 时不渲染该行。
  final VoidCallback? onOverview;

  /// 底部固定区（不随列表滚动）；为 null 时整块不画。
  final Widget? footer;

  /// 是否画成**圆角卡片**（带阴影）。
  ///
  /// 用户 2026-10-09 二轮：「我希望 内容区一个卡片、侧栏一个卡片，然后都是在设置了
  /// 可选的。可以都不显示为卡片样式」+「要阴影」。口径 = `HomeCardStyle.sidebarIsCard`
  /// （设置页可拨），形状与阴影落在 `lib/design/card_frame.dart`。
  ///
  /// **默认 `false`**：旧调用点（测试、别的装配）零改动 —— 不开卡片时这块区域与从前
  /// 逐像素一致（通栏 `surfaceContainerLow` 底 + 无圆角无描边无阴影）。
  ///
  /// 开卡片时**底色跟着换成「卡片色」**（浅色纯白 / 深色 `#1A1A1A`）：原来那档
  /// `surfaceContainerLow` 是为「通栏分区」挑的，浮起来之后要和页面内的卡片同色。
  final bool card;

  /// 区域卡片的圆角（逻辑像素，默认 [kCardFrameRadius]）。
  ///
  /// 用户 2026-10-09 十五轮：「我希望卡片圆角大小也是可控的」—— 由设置页调、
  /// 落盘在 `homePrefs` 的 `homeCardRadius`（见 `domain/home_card_radius.dart`），
  /// 这里只负责透传给 [CardFrame]。
  final double radius;

  /// 卡片阴影开关（用户 2026-10-10 三十六轮：「我希望侧边栏内容卡片的阴影是可选的」）。
  ///
  /// 默认 [kCardShadowDefault] = **关**（用户当面选定「默认没有阴影」）；
  /// 由设置页「主页布局 → 卡片样式」下面那两行开关控制，落盘在 `homePrefs`。
  /// 这里只负责透传给 [CardFrame]。
  final bool cardShadow;

  /// **卡片毛玻璃强度**（σ；`0` = 不糊 · 用户 2026-10-11 追加）。
  ///
  /// 由设置页「主页布局 → 卡片毛玻璃」那两个开关 + 强度滑杆决定
  /// （`HomeLayoutStore.effectiveSidebarGlassBlur`：开关关着时传进来就是 0）。
  /// 透传给 [CardFrame]；**本栏自己的底色也要跟着变半透明**，否则糊了也看不见
  /// （见 [build] 里 `background` 那一段）。
  final double cardGlass;

  /// 是否**收起**（用户 2026-10-09 七轮：「我希望侧边栏可收起」）。
  ///
  /// 收起 = **同一条侧栏变窄到 [collapsedWidth]**、文本不画、**图标与选中胶囊照旧**
  /// （十一轮口径），切换由调用方（`home_screen.dart` 的 `_sidebarCollapsed`）持有，
  /// `onToggleCollapsed` 回传。
  ///
  /// ⚠ **与 [card] 互不影响**（用户 2026-10-09 十八轮：「我希望卡片模式的侧边栏收起后
  /// 仍然是卡片」）：收起后的窄轨**仍然是卡片**（圆角 / 描边 / 阴影都在），
  /// 所以调用方传的是 `card: sidebarCard`（不再 `&& !collapsed`）。
  final bool collapsed;

  /// 点展开 / 收起按钮；为 null 时不画那枚按钮（旧调用点零改动）。
  final VoidCallback? onToggleCollapsed;

  const HomeSidebar({
    super.key,
    required this.entries,
    this.side = HomeSidebarSide.left,
    this.width = homeSidebarWidth,
    this.selectedTitle,
    this.overviewSelected,
    this.footerSelected = false,
    this.settingsSelected = false,
    this.aiAccent,
    this.settingsAccent,
    this.onSelect,
    this.onOverview,
    this.footer,
    this.card = false,
    this.radius = kCardFrameRadius,
    this.cardShadow = kCardShadowDefault,
    this.cardGlass = 0,
    this.collapsed = false,
    this.onToggleCollapsed,
  });

  /// 概览行是否高亮（[overviewSelected] 未传时的旧口径）。
  bool get _overviewSelected => overviewSelected ?? selectedTitle == null;

  /// 单个条目行高。
  static const double rowHeight = 38;

  /// 行内容（图标 / 文字）距侧栏左右边的留白。
  static const double rowPadding = 18;

  /// 圆角高亮胶囊的圆角（比行高的一半小一点，读起来是"圆角块"而不是药丸）。
  static const double pillRadius = 8;

  /// 胶囊左右各退多少（见 [sidebarPillDecoration] 的注释）。
  static const double pillInset = 4;

  /// 胶囊内部再缩进的量（让图标 / 文字仍在原来的 x 上，不因圆角而右移）。
  static const double pillHorizontalPadding = 6;

  /// 胶囊上下各留多少（行高 38 → 胶囊高 30）。
  static const double pillVerticalInset = 4;

  /// **高亮切换的动画时长**（用户 2026-10-10 三十/三十一轮：先要"切换动画"，
  /// 再明确要"**高亮框有移动和颜色大小改变动画**"）。
  ///
  /// 口径（决定了观感，改之前先读）：
  /// - 侧栏里**只有一个**高亮框，它**会飞**：换选中项时从旧行的矩形**平移到**新行的矩形
  ///   （所以"位置"与"尺寸"一起补间 —— 行高一致、宽度在收起态会变，两者都由矩形插值覆盖）；
  /// - **颜色也一起补间**：不同条目各有 accent，飞行途中从旧色渐变到新色；
  /// - 时长与 [CardFrame.duration]（220ms）同档，切换侧栏 / 内容卡片时观感一致。
  static const Duration pillDuration = Duration(milliseconds: 200);

  /// 底部固定区单行行高（比服务行略高：头像外径 30）。
  static const double footerRowHeight = 46;

  /// 手机端**抽屉**形态时这一栏的宽度（用户 2026-10-11：
  /// 「手机端侧边栏**抽出来盖在内容区上方**」）。
  ///
  /// ⚠ 比桌面那个 232 略宽、但**不是随便拍的**：抽屉是"盖在内容上"的，
  /// 还要**让开左边那一列 40 宽的窄轨**（用户要的"漏"），
  /// 所以在 360 宽的手机上它正好盖住"窄轨右侧的绝大部分"，仍露一条内容作参照。
  static const double overlayWidth = 300;

  /// 横置时**一格**固定区格子的宽 —— **只作兜底**，正常走
  /// [HomeSidebarFooterRow.computeHorizontalWidth]（按内容量）。
  ///
  /// ## ⚠ 这一路是怎么走到"自适应"的（2026-10-11 · 用户逼出来的）
  ///
  /// 用户原话依次是：「右侧固定区右侧还有大量的空间」→「占用宽度太宽」→
  /// 「我感觉固定区还是很宽，**为什么不能适应宽度**」。
  /// 我前面一直在**估常量**（100 → 68 → 46），估一次偏一次；真正的拦路石是：
  ///
  /// | 写法 | 结果 |
  /// |---|---|
  /// | `Expanded` | 强行占掉半条横幅 |
  /// | `Flexible`（fit loose） | 外层 `Row` 要算**内在宽度** → `forces an infinite width` |
  /// | `IntrinsicWidth` | 撞上支内的 `LayoutBuilder`（不支持内在尺寸） |
  /// | ✅ **自己 `TextPainter` 量**（见 `computeHorizontalWidth`） | 成了 |
  ///
  /// 关键一步是**把横置支里的 `LayoutBuilder` 拿掉**（横置几何本来就是固定的：
  /// 高是常量、行数由 [_VerticalLabel] 自适应）—— 那一支不再依赖 `LayoutBuilder` 之后，
  /// "自己量"就没有任何障碍了。
  static const double horizontalFooterCellWidth = 46;

  /// 横置时竖排文字最多画几个（**只用来算宽度**，实际行数由可用高决定）。
  static const int horizontalFooterMaxChars = 3;

  /// 横置时胶囊的高：图标 30 + 缝 2 + [horizontalFooterMaxLines] 行字 + 上下内边距 12。
  ///
  /// ⚠ 这个数**决定竖排能显示几个字**（用户 2026-10-11：「展开后文本显示不全」）：
  /// 实测 118 时给文字只剩 ~57（`row h=106` − 图标 30 − 缝 2 − 胶囊内边距 12），
  /// 只够 **2 行** → 「AI 助手」被截成「AI …」。140 才容得下 3 行。
  /// 横置时**一格**胶囊的目标高 —— **与目录行一格同源**（[kSidebarHorizontalRowHeight]）。
  ///
  /// ⚠ 原来写的是 140，与目录行的行高**不同源** ⇒ 两张卡（目录行 / 固定区）视觉上不等高。
  /// 现在一律用同一个数，`kSidebarHorizontalHeight` 也是它。
  ///
  /// ⚠ 收起态的横轨只有 [kSidebarCollapsedExtent] 40 高 —— 那里由 `LayoutBuilder`
  /// 夹到可用高（写死会 `RenderFlex overflowed`，实测过）。
  static const double horizontalFooterCellHeight = kSidebarHorizontalRowHeight;

  /// 横置时竖排文字最多几行（与 [horizontalFooterCellHeight] 对得上）。
  static const int horizontalFooterMaxLines = 3;

  /// 收起态的宽度 = **刚好装下一个图标 + 高亮胶囊的左右留白**
  /// （`pillInset 4` + `pillHorizontalPadding 6` + 图标 18 + 6 + 4 = 38 → 取 40）。
  ///
  /// 「折叠也要显示图标，只是不显示文本」（见 [HomeSidebar.collapsed]）。40 宽
  /// 刚好让图标列居中、胶囊铺满可用宽度。
  static const double collapsedWidth = 40;

  /// 收起 / 展开的时长（与卡片形态的同款补间，读起来是「让开 / 收回来」）。
  static const Duration collapseDuration = Duration(milliseconds: 200);

  @override
  State<HomeSidebar> createState() => _HomeSidebarState();
}

/// [HomeSidebar] 的状态：**只为一件事存在 —— 那个会飞的高亮框**。
///
/// 用户 2026-10-10 三十一轮：「我希望是高亮框有移动和颜色大小改变动画」。
/// 做法：侧栏里**只有一个**高亮框，换选中项时它在**旧行的矩形 → 新行的矩形**之间补间
/// （于是位置与尺寸一起动 —— 行高 / 栏宽（收起态）变化都被矩形插值覆盖），
/// 颜色同时从旧条目的 accent 渐变到新条目的 accent。
///
/// ⚠ 为什么不用 `AnimatedPositioned` + `AnimatedContainer`：那只能补间**目标值**，
/// 表达不了"从旧矩形飞过来"（旧矩形的来源是**上一帧量出来的**，不是某个常量）；
/// 所以这里自己拿一个 `AnimationController`，两端都是量出来的 `Rect`。
class _HomeSidebarState extends State<HomeSidebar>
    with SingleTickerProviderStateMixin {
  /// 选中项的高亮矩形（**本栏坐标系**，见 [_measure]）；null = 还没有目标。
  Rect? _target;

  /// 补间起点（= 上一次画出来的矩形）。
  Rect? _from;

  /// 目标条目的 accent（飞行途中 `Color.lerp(_fromAccent → _accent, t)`）。
  Color? _accent;
  Color? _fromAccent;

  /// ⚠ **必须在 `initState` 里就建出来**，不能写成 `late final … = AnimationController(…)`
  /// 的惰性初始化：若这一帧没有任何人碰过它（例如首帧 `_rect` 还是 null），`dispose()` 里
  /// 的 `_anim.dispose()` 才是**第一次**读它 → 那一刻 element 已经 deactivated →
  /// `createTicker` 去查 `TickerMode` 会抛
  /// 「Looking up a deactivated widget's ancestor is unsafe」（实测踩过）。
  late final AnimationController _anim;

  /// 侧栏的测量锚点。
  ///
  /// ⚠ **必须是 `GlobalKey`**（2026-10-11 改）：`_geometrySettled` 要在 build 期直接取
  /// 它的宽度（判断栏宽补间到没到位）。普通 `Key` 只能靠 `_ctxOfKey` 自上而下遍历去找，
  /// 而那个查找实测**在这一帧不可靠** —— 会误判成"已稳定"，于是展开第 0 帧照样把框
  /// 画在错位置上（落后 48.0，被守卫抓到）。GlobalKey 直接给 RenderBox。
  final GlobalKey _measureBarKey = GlobalKey();

  /// 滚动区的测量锚点（高亮框画在**滚动区**的坐标系里，见 [_measure]）。
  static const Key _measureScrollKey = Key('homeSidebar_scrollAnchor');

  /// 本栏滚动区的控制器 —— **只为横置的滚轮**（用户 2026-10-11：
  /// 「我希望横过来时仍能响应鼠标滚动」）。
  ///
  /// ## ⚠ 为什么非得自己持一个（2026-10-11 · 连试三条路都失败，实测记录）
  ///
  /// `ListView` 的滚轮**只认自己的主排轴**：横置列表对垂直滚轮完全无反应
  /// （滚轮给 `dy`，列表要 `dx`）。要自己接就得拿到那个 `ScrollPosition`，
  /// 而它并不好拿：
  ///
  /// | 写法 | 结果 |
  /// |---|---|
  /// | `Scrollable.maybeOf(context)`（`build` 里） | `null` —— 那个 context 在 `Scrollable` **之上** |
  /// | 外面再套 `Builder` 取子 context | 仍然 `null`（探针：`pos=null`） |
  /// | `NotificationListener` 里缓存 | **鸡生蛋**：通知只在滚动之后才有，而它永远滚不动 |
  ///
  /// ✅ 自己 `ScrollController` 最直接：`position` 在挂上列表后随取随用，
  /// 也不依赖任何查找。
  final ScrollController _scrollController = ScrollController();

  /// 每一行自己的测量锚点（`GlobalKey` + `currentContext` 取 RenderBox）。
  ///
  /// ⚠ **别退回"遍历 element 树按 `Key` 找"**：那样**底部固定区那两行找不到**
  /// （实测：`find.byKey(homeSidebarProfileKey)` 明明能定位，自己自上而下遍历却拿不到）
  /// → `_measure()` 返回 null → 点「我的 / 设置」时高亮框整个消失，用户看到"啪"地一闪
  /// （原话：「位置会闪动」）。`GlobalKey` 是确定性的。
  final GlobalKey _overviewAnchor = GlobalKey();
  final GlobalKey _aiAnchor = GlobalKey();
  final GlobalKey _settingsAnchor = GlobalKey();
  final Map<String, GlobalKey> _itemAnchors = <String, GlobalKey>{};

  /// 选中行此刻的测量锚点。
  GlobalKey? _selectedAnchor() {
    if (widget.footerSelected) {
      return widget.settingsSelected ? _settingsAnchor : _aiAnchor;
    }
    final overview = widget.overviewSelected ?? widget.selectedTitle == null;
    if (overview) return _overviewAnchor;
    final title = widget.selectedTitle;
    if (title == null) return null;
    return _itemAnchors.putIfAbsent(title, () => GlobalKey());
  }

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: HomeSidebar.pillDuration,
    )..addListener(_onTick);
    // 首帧之后才量得到（那时锚点都挂上了）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _retarget());
  }

  @override
  void didUpdateWidget(HomeSidebar old) {
    super.didUpdateWidget(old);
    // ⚠ **两条路必须分开**（2026-10-11 四十轮，实测踩过）：
    //
    // - **换选中项 / 换高亮目标** → `_retarget()`（`animate: true`）：框**飞**过去
    //   （"高亮框会飞"就是这个）。⚠ 若把它也换成下面那个"贴合"循环，
    //   `_rectNow`（旧位置）与量到的新位置不同 → 循环第一帧就用 `animate: false`
    //   把框**瞬移**过去，**飞行整个被吃掉**（实测：三条"会飞"用例立刻红）。
    // - **只是收起 / 展开**（选中项没变，是外部几何在补间）→
    //   `_remeasureUntilStable()`：逐帧贴合、不补间（用户 2026-10-11：
    //   「高亮框会先留在原位置，然后再触发动画移动到正确位置，我希望没有此过程」）。
    //
    // ⚠ **必须挂到帧末**，不能同步量（实测过的一条）：
    // 父级重建有可能让 `HomeSidebar` 的 State **整个重建**，此时
    // `didUpdateWidget` 之后紧跟的那次 build 还没跑，锚点的 `currentContext` 仍是
    // null（实测 `ctx=false → rowBox=Null`）→ 量出 null → 框直接消失。
    // 挂到帧末，量与画用的是同一份布局。
    //
    // ⚠⚠ **只量一帧远远不够**（用户 2026-10-10 三十九轮：「侧边栏展开时，会导致
    // 高亮框位置错乱」）：侧栏自身那条 `AnimatedContainer` 的**宽度也是补间的**
    // （[collapseDuration]），而**行的纵向位置会随它一路变** —— 帧末那一次量到的是
    // **收起态**的值，之后宽度继续补间、行继续挪，却再没有人重量 →
    // 框**永久停在错的位置**。实测（收起 → 展开，列表被 60 条撑得可滚）：
    // 行从 860 挪到 792，而框停在 860 —— **恒错 64px**，一直错到下一次交互。
    final selectionChanged =
        old.selectedTitle != widget.selectedTitle ||
        old.overviewSelected != widget.overviewSelected ||
        old.footerSelected != widget.footerSelected ||
        old.settingsSelected != widget.settingsSelected;
    // ⚠ `collapsed` 翻转 = `AnimatedContainer` 开始补间 → 这一帧起先不画框
    // （见 [_geometrySettled]）。
    if (old.collapsed != widget.collapsed) {
      _collapsedChanged = true;
      // ⚠ 抑制窗口**只盖第一帧**：这一帧量到的是**上一帧的几何**，画出来必然错位。
      // 从第二帧起就交给"逐帧贴合"（[_remeasureUntilStable]）——
      // 它每帧重量一次并就地平移，所以收起 / 展开全程**既画着、又贴着**。
      // ⚠ 别再把它调大：调大等于整个补间都不画框（实测 8 帧时收起/展开全程"隐"），
      // 那既丢了"框跟着行一起收"的观感，也会打掉竖置那条"宽度跟着补间"的守卫。
      _settleFrames = 1;
    }
    if (selectionChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _retarget();
        // 选中项变化的同时也可能在收起 / 展开（比如窄屏自动收起时正好点了一行）：
        // 飞完之后继续用"贴合"跟住几何，直到它稳定。
        if (old.collapsed != widget.collapsed) _remeasureUntilStable();
      });
    } else if (old.collapsed != widget.collapsed) {
      _remeasureUntilStable();
    }
  }

  /// 每帧重量一次，直到**量到的矩形与此刻画出来的一致**为止。
  ///
  /// 用来跟住"外部几何还在补间"的那些过程（侧栏自身的收起 / 展开）。
  /// ⚠ 自己排帧、自己收敛：目标不再变就停，不会变成常驻的每帧回调。
  ///
  /// ⚠⚠ 收敛判据必须是 **`_rectNow`（此刻实际画出来的）** 与量到的值一致，
  /// **不能拿 `_target` 比它**：收起 → 展开时 `_target` 还停在**收起态**算出来的那个值，
  /// 于是"量到的 != 目标"第一帧就不成立 → 循环立刻退出，框卡在补间中途
  /// （实测卡出 **−15px** 的平段）。比 `_rectNow` 才能一路量到"画出来的就是量到的"。
  ///
  /// ⚠⚠ **必须 `animate: false`（逐帧贴合，不补间）** —— 用户 2026-10-11：
  /// 「展开收起侧边栏时，高亮框会先留在原位置，然后再触发动画移动到正确位置，
  /// 但是我希望没有此过程，高亮框与对应按钮同步移动变形」。
  ///
  /// 为什么：收起 / 展开时**行自己**是被 `AnimatedContainer` 逐帧推着走的
  /// （宽度 232 ↔ 40 补间 → 行的纵向位置跟着变）。这条循环每帧都量到新位置；
  /// 若每次都给 200ms 补间，框就变成**追着一个正在移动的目标** ——
  /// 表现正是"先留在原地、再飞过去"。**贴合**（起点=终点）才是与按钮同步变形。
  ///
  /// ⚠ 与「换选中项要飞」不冲突：那条走的是 `didUpdateWidget`（**用户切换意图**），
  /// 仍是 `animate: true`。这里只是**外部几何自己变了**，不是选中项变了。
  ///
  /// ## ⚠⚠ 为什么用「先隐一帧」而不是「帧首回调」（2026-10-11 二轮 · 实测两次）
  ///
  /// 用户二轮：「**会闪动一下**」。逐帧实测根因 = **绘制比测量晚一帧**：
  /// ```
  /// M next=864  →  M next=816  →  画出来 864      ← 帧末回调里 setState 已错过本帧绘制
  /// M next=816  →  M next=800  →  画出来 816
  /// ```
  /// 展开第一步因此是「先画在旧位置(864) → 下一帧弹回(816)」—— 那 48px 的来回就是"闪动"。
  ///
  /// 试过改用 `scheduleFrameCallback`（帧首，理论上同一帧内 `setState` 还赶得上重建）
  /// —— **行不通**：它只许在"帧处理中"调用，而这里是在 `didUpdateWidget`（build 期）
  /// 触发的 → 直接犯断言（实测：`setState() or markNeedsBuild() called during build`
  /// 同级的那条 `_remeasureUntilStable` 栈）。
  ///
  /// 所以改成：**几何还在补间的那几帧干脆不画框**（[_geometrySettled]），量到新几何后再出现。
  /// 一行行自己的选中胶囊照旧亮着（那是行内画的，与几何补间无关），所以不会"整块高亮消失"。
  void _remeasureUntilStable() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final more = _remeasureStableOnce();
      // ⚠ 稳定了就**把"不画"的窗口收掉**（下一帧起照常画）。
      // ⚠ 判据放在这里（帧末）而不是 build 期：`more` 只有量过一次才知道。
      // 若一直不稳定（过渡期间滚动通知会持续打这条循环），就一直隐着 —— 那是对的，
      // 反正那几帧框本来就不该出现在错位置上。
      if (!more && (_collapsedChanged || _settleFrames != 0)) {
        setState(() {
          _collapsedChanged = false;
          _settleFrames = 0;
        });
      }
      if (more) _remeasureUntilStable();
    });
  }

  /// 量一次并按需贴合；返回 **true = 还没稳定、要再排一帧**。
  ///
  /// ⚠ 收敛判据必须是 **`_rectNow`（此刻实际画出来的）** 与量到的值一致，
  /// **不能拿 `_target` 比它**：收起 → 展开时 `_target` 还停在**收起态**算出来的那个值，
  /// 于是"量到的 != 目标"第一帧就不成立 → 立刻退出，框卡在中间（实测 −15px 的平段）。
  bool _remeasureStableOnce() {
    final next = _measure();
    // ⚠⚠ **"量到 null / 量到相等"也必须算"这一帧量过了"**（2026-10-11 ·
    // 用户报「展开侧边栏时，高亮框位置会错乱」）：
    // 原来这两条都是**提前 return false**，而"把 `_collapsedChanged` 复位"那段代码
    // 在函数**末尾** —— 于是"一量就相等"的那种情形（收起时几何几乎不变，
    // 探针实测第一帧就 `next == now`）**永远走不到复位那一步**，
    // `_collapsedChanged` 一直是 true ⇒ [`_geometrySettled`] 恒 false ⇒ **框一直不画**。
    // 现在把复位逻辑提到前面：只要**几何已经一致**（含"量不到"这种无几何可跟的情况），
    // 就认为这次补间已经贴合完毕。
    final settled = next == null || _rectNow == next;
    if (settled) {
      if (_collapsedChanged || _settleFrames != 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_collapsedChanged || _settleFrames != 0) {
            setState(() {
              _collapsedChanged = false;
              _settleFrames = 0;
            });
          }
        });
      }
      return false;
    }
    _retarget(animate: false);
    return true;
  }

  /// 此刻侧栏宽度是不是已经**到了收起 / 展开的那一端**（= 几何不再补间）。
  ///
  /// 用来决定"这一帧能不能画框"（见 [_remeasureUntilStable] 的说明）。
  ///
  /// ## ⚠⚠ 三轮试错的结论（2026-10-11 · 都实测过）
  ///
  /// 1. **"隐 N 帧"的计数器**：需要一个"什么时候收手"的信号，当时用的是
  ///    `_remeasureStableOnce()` 的返回值（还没稳定）—— 那个信号**在整个补间期间恒为
  ///    true**（滚动通知每帧都在打循环、行也每帧在挪），计数器**清不掉**，实测框连着
  ///    10 帧一次都没画。
  /// 2. **按"栏宽到没到两端"判**：判据本身没错，但**读宽度的时机错了** ——
  ///    这个 getter 在 **build 期**求值，那时 `RenderBox` 还是**上一帧的布局**：
  ///    展开的第一帧读到的是"宽度 = 40"（收起端点）→ 判成"已稳定"→ 照画在旧位置
  ///    （实测落后 48.0，被守卫抓到）。
  /// 3. **现在的判据 = widget 属性 [_collapsedChanged]**：`AnimatedContainer` 的补间
  ///    是由 `collapsed` **翻转**触发的，所以"翻转了、还没稳定"正是要隐的窗口 ——
  ///    而这些信息在 **build 期就能拿到**，不依赖布局。
  bool get _geometrySettled => !_collapsedChanged && _settleFrames == 0;

  /// 本帧 `collapsed` 是否**相对上一帧翻转**了（= `AnimatedContainer` 刚开始补间）。
  ///
  /// ⚠ 见 [_geometrySettled] 的三轮试错说明：这个信号在 **build 期**就准确，
  /// 不依赖布局（读 `RenderBox` 只能拿到上一帧的）。
  bool _collapsedChanged = false;

  /// 贴合循环中"几何还没稳定"（量到的 ≠ 画出来的）的帧数计数。
  ///
  /// 与 [_collapsedChanged] 一起构成"这一帧能不能画框"的判据（见 [_geometrySettled]）。
  int _settleFrames = 0;

  @override
  void dispose() {
    _anim.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    setState(() {});
  }

  /// 给底部固定区那两行套上测量锚点（顺序与 `home_screen.dart` 的装配一致：
  /// 头像 = 「我的」，齿轮 = 「设置」）。
  ///
  /// 调用方给的是两行的 `Column`（见 `home_screen.dart`）—— 这里按 **child 下标**套锚点：
  /// 下标 0 = 我的、1 = 设置。万一将来底部区换了形状，最坏只是框飞的位置偏一点，不会崩。
  Widget _footerWithAnchors(Widget footer) {
    // ⚠ **横置时固定区那几格要跟着竖排**（图标在上、文字逐字竖排在下）：
    // 那由 [HomeSidebarFooterRow.horizontal] 表达，而调用方（`home_screen.dart`）
    // 并不知道本栏贴哪一边 —— 所以在这里**就地补齐**（只补没给过的那些）。
    // 语义与该字段的注释天然一致：它就是"画在横置侧栏里"。
    final horizontal = widget.side.isHorizontal;
    if (horizontal) {
      footer = _withHorizontalRows(footer);
    }
    if (footer is! Column) {
      // 不是 `Column`（旧调用点 / 测试里的自定义 footer）：整块套一个锚点，
      // 框仍然会飞向它，只是不区分是哪一行。
      return KeyedSubtree(key: _aiAnchor, child: footer);
    }
    final children = footer.children;
    if (horizontal) {
      // ⚠⚠ 横置时**整个容器换轴**（2026-10-11 用户：「横着时，应该改为一行两列」）：
      // 竖置那个 `Column` 是本栏"一列行"的排法，横置时本栏自己就是**一行格** ——
      // 固定区那几格当然也要**并排**（`Row`），不是继续叠着。
      // 只把每一格换成 `horizontal: true`（图标在上、文字逐字竖排）而容器仍用
      // `Column`，就得到"一列两行" —— 用户报的正是这个。
      return Row(
        key: footer.key,
        // center：让每格在**高**上居中（`stretch` 会把它们拉满）。
        crossAxisAlignment: CrossAxisAlignment.center,
        // ⚠ **`min` + `end`**（2026-10-11 · 用户：「为什么不能适应宽度」）：
        // `min` = 这一行按**子级算出来的宽**取宽（每格各自 `computeHorizontalWidth`），
        // `end` = 整块贴住这一行的右端。外面那层 `Align(centerRight)` 再把它贴到窗口边。
        // ⚠ 一开始这里写的是 `max` + "外层预先定宽"，那要求外层先算准总宽 ——
        // 算错就是 `RenderFlex overflowed by 39 pixels` 并挤出栏外（实测）。
        // 现在**总宽由内容决定**，外层不再需要知道任何数字。
        mainAxisAlignment: MainAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        textDirection: footer.textDirection,
        verticalDirection: footer.verticalDirection,
        textBaseline: footer.textBaseline,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            // ⚠ **两格之间的缝**（用户 2026-10-11：「我希望固定区两项的间距应该缩小」）：
            // 原来是 `pillInset × 2 = 8`，看着松散；横置这两格本来就窄（内容各 ~33），
            // 缝占 8 就很扎眼。收到 **2** —— 两格的胶囊各自还有 6 的内边距，
            // 实际视觉间隔 = 6+2+6 = 14，仍然读得出是两块。
            if (i > 0) const SizedBox(width: _hFooterGap),
            // ⚠⚠ **每格按内容算宽**（2026-10-11 · 用户：「我感觉固定区还是很宽，
            // 为什么不能适应宽度」）：之前每格是常量估的（100 → 68 → 46），
            // 估一次偏一次；`IntrinsicWidth` 又被 `LayoutBuilder` 挡着。
            // 现在直接问那一行自己（[HomeSidebarFooterRow.computeHorizontalWidth]）。
            SizedBox(
              width: children[i] is HomeSidebarFooterRow
                  ? (children[i] as HomeSidebarFooterRow)
                        .computeHorizontalWidth(context)
                  : HomeSidebar.horizontalFooterCellWidth,
              child: KeyedSubtree(
                key: i == 0 ? _aiAnchor : _settingsAnchor,
                child: children[i],
              ),
            ),
          ],
        ],
      );
    }
    return Column(
      key: footer.key,
      mainAxisAlignment: footer.mainAxisAlignment,
      crossAxisAlignment: footer.crossAxisAlignment,
      mainAxisSize: footer.mainAxisSize,
      textDirection: footer.textDirection,
      verticalDirection: footer.verticalDirection,
      textBaseline: footer.textBaseline,
      children: [
        for (var i = 0; i < children.length; i++)
          KeyedSubtree(
            key: i == 0 ? _aiAnchor : _settingsAnchor,
            child: children[i],
          ),
      ],
    );
  }

  /// 把固定区里的 [HomeSidebarFooterRow] 打成"横置版"（`horizontal: true`）。
  ///
  /// ⚠ **不是 `Column` 的整块原样返回**（旧调用点 / 测试里的自定义 footer 不算数）；
  /// 其余 child 也原样留着 —— 这个函数的职责只有一件事：给那几行补上方向。
  Widget _withHorizontalRows(Widget footer) {
    if (footer is! Column) return footer;
    return Column(
      key: footer.key,
      mainAxisAlignment: footer.mainAxisAlignment,
      crossAxisAlignment: footer.crossAxisAlignment,
      mainAxisSize: footer.mainAxisSize,
      textDirection: footer.textDirection,
      verticalDirection: footer.verticalDirection,
      textBaseline: footer.textBaseline,
      children: [
        for (final child in footer.children)
          if (child is HomeSidebarFooterRow)
            HomeSidebarFooterRow(
              key: child.key,
              leading: child.leading,
              label: child.label,
              onTap: child.onTap,
              selected: child.selected,
              accent: child.accent,
              iconColor: child.iconColor,
              horizontal: true,
            )
          else
            child,
      ],
    );
  }

  /// 量一次「选中行」在**本栏坐标系**里的胶囊矩形。
  ///
  /// ⚠ 用 `globalToLocal` 相减而不是累加行高：滚动、分组标题、收起态宽度全都自动跟上。
  /// ⚠ 外面那圈留白在这里让掉（[HomeSidebar.pillInset] / [HomeSidebar.pillVerticalInset]），
  /// 所以量出来的就是**胶囊**的矩形（与从前每行自己画的那个一致）。
  Rect? _measure() {
    final anchor = _selectedAnchor();
    if (anchor == null) return null;
    final rowBox = anchor.currentContext?.findRenderObject();
    final scrollBox = _ctxOfKey(_measureScrollKey)?.findRenderObject();
    if (rowBox is! RenderBox || scrollBox is! RenderBox) return null;
    if (!rowBox.hasSize || !scrollBox.hasSize) return null;
    final topLeft = scrollBox.globalToLocal(rowBox.localToGlobal(Offset.zero));
    final rowRect = topLeft & rowBox.size;
    return Rect.fromLTWH(
      rowRect.left + HomeSidebar.pillInset,
      rowRect.top + HomeSidebar.pillVerticalInset,
      rowRect.width - HomeSidebar.pillInset * 2,
      rowRect.height - HomeSidebar.pillVerticalInset * 2,
    );
  }

  /// 按 key 找 element（用来取 RenderBox）。
  ///
  /// ⚠ 不引入 `GlobalKey` 表：行 key 已经存在（`homeSidebarItem-<标题>` / 概览行），
  /// 用 `WidgetsBinding.instance.rootElement` 自上而下找一次即可 —— 只发生在
  /// "选中项变了 / 收起态变了"这两种时刻，不在每帧热路径上。
  Element? _ctxOfKey(Key key) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == key) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    return found;
  }

  /// 把高亮框**按滚动增量平移**（不重新量、不补间）。
  ///
  /// 只给滚动那条路用：滚动的每一帧里，"行在可视区里的 y"与 `ScrollPosition.pixels`
  /// **严格反向**，所以平移量与滚动增量一一对应 —— 当帧就能严丝合缝。
  /// ⚠ 别改成"重新量一次"：滚动通知在 reflow **之前**到，量到的是上一帧（会恒定落后）。
  void _shiftPill(double dy) {
    final target = _target;
    if (target == null || dy == 0) return;
    setState(() {
      // 平移的是**整条补间**（起点与终点一起走）—— 于是正在飞的框也会跟着滚，
      // 而不会因为滚动被打断。
      _from = _from?.shift(Offset(0, dy));
      _target = target.shift(Offset(0, dy));
    });
  }

  /// 把高亮框挪到当前选中行。
  ///
  /// [animate] 决定"是飞过去还是立刻到位"，两者必须分开（用户 2026-10-10 三十五轮：
  /// 「当左侧导航栏滚动时，会导致高亮矩形位置不能随着滚动立刻相应位置，而是慢慢变到
  /// 目标位置」）：
  /// - **换选中项 / 收起展开** → `animate: true`：从此刻画着的矩形**平移到**新位置
  ///   （"高亮框会飞"就是这个）；
  /// - **滚动** → `animate: false`：行是被手指/滚轮**连续**推着走的，框必须**每一帧都钉在
  ///   那一行上**。给它跑 200ms 补间的话，每一帧都在追一个又变了的目标 ——
  ///   观感就是"糊在后面慢慢追"。
  void _retarget({bool animate = true}) {
    if (!mounted) return;
    final next = _measure();
    final nextAccent = next == null ? null : _accentOfCurrent();
    if (next == null) {
      if (_target == null) return;
      setState(() {
        _from = _target;
        _target = null;
        _fromAccent = _accent;
      });
      if (animate) _anim.forward(from: 0);
      return;
    }
    // ⚠ 判据是「此刻**画出来的**」而不是 `_target`（2026-10-11 改）：
    // `_target` 可能已经等于 `next`、而框还在补间路上 —— 那种情况正需要接管
    // （接手"逐帧贴合"或改去新位置）。拿 `_target` 比会**提前返回、什么也不做**，
    // 于是"行在动、框不动"。`animate:false` 时 `_from` 恒等于 `_target`，
    // 两条判据等价，旧行为不变。
    if (_rectNow == next) return;
    // ⚠ **起点必须是"此刻画着的位置"，而不是上一帧的目标**（用户报「位置会闪动」）：
    // 补间途中目标变了时，如果保留旧的 `_from` 而让控制器继续跑，下一帧就会把
    // **已经跑了一半的 t** 重新作用到"旧起点 → 新终点"上 —— 位置"啪"地跳一下。
    // 正确做法：先把当前**实际画出来的**矩形固化成新起点，再从头补间到新终点。
    final current = _rectNow;
    setState(() {
      // 不补间 = 起点直接等于终点（`_rectNow` 于是恒等于目标）。
      _from = animate ? (current ?? next) : next;
      _target = next;
      final currentAccent = _currentAccent;
      if (nextAccent != _accent) {
        // 颜色只在**真的换了条目**时才重设起点（滚动不该让颜色重跑一遍）。
        _fromAccent = currentAccent ?? nextAccent;
        _accent = nextAccent;
        if (animate) _anim.forward(from: 0);
      } else {
        _fromAccent = currentAccent ?? _fromAccent;
        if (animate && _from != next) _anim.forward(from: 0);
      }
      if (!animate) _anim.stop();
    });
  }

  /// 此刻**实际画出来**的矩形（未捕获到目标时就是目标本身）。
  ///
  /// ⚠ **补间跑完必须精确落在目标上**：`AnimationController` 的最后一帧不保证
  /// `value == 1`（实测停在 0.99 附近 → 框离那一行差 1px，然后下一帧才对齐 ——
  /// 那 1px 的"蠕动"看起来就是闪）。所以 `isCompleted` 时直接给目标。
  Rect? get _rectNow {
    final from = _from;
    final target = _target;
    if (target == null) return null;
    if (from == null || _anim.isCompleted) return target;
    return Rect.lerp(from, target, Curves.easeOutCubic.transform(_anim.value));
  }

  /// 当前选中项该用的 accent（概览 = 主题色；条目 = 自己的 accent；底部两行 = 各自给）。
  ///
  /// ⚠ **底部固定区必须单独一支**（用户 2026-10-11：「那设置的高亮框应该也要应用设置
  /// 的颜色」）：这条原来**没有 footer 分支**，底部那两行选中时一路落到最后那行
  /// 兜底 `scheme.primary` —— 于是「设置」那行图标已经是中性灰了，
  /// **高亮胶囊却还是主题红**，两处颜色对不上。
  Color? _accentOfCurrent() {
    if (widget.footerSelected) {
      return widget.settingsSelected
          ? (widget.settingsAccent ?? Theme.of(context).colorScheme.primary)
          : (widget.aiAccent ?? Theme.of(context).colorScheme.primary);
    }
    final overview = widget.overviewSelected ?? widget.selectedTitle == null;
    if (overview) return Theme.of(context).colorScheme.primary;
    final title = widget.selectedTitle;
    for (final e in widget.entries) {
      if (e.title == title) return e.accent;
    }
    return Theme.of(context).colorScheme.primary;
  }

  /// 此刻该画出来的胶囊矩形（见 [_rectNow]）。
  ///
  /// ## ⚠ 两个方向**各取哪一对**（2026-10-11）
  ///
  /// - **竖置**：长度那一维取**纵向**（`top` / `height`）；横向（`left` / `right`）
  ///   由 `Positioned` 现拿这一帧的栏宽算 —— 收起时栏宽自己也在补间，
  ///   而"量"出来的宽度永远是**上一帧**的（实测：`_measure()` 在收起动画里一路读到
  ///   232，框纹丝不动地停在展开态宽度）。布局阶段拿到的宽度才是这一帧真正在用的。
  /// - **横置**：正好反过来 —— 长度取**横向**（`left` / `width`），
  ///   上下内缩交给 `Positioned` 的 `top` / `bottom`（那两维是交叉轴、恒为 `pillInset`）。
  ({double top, double left, double height, double width})? get _pillVertical {
    final rect = _rectNow;
    if (rect == null) return null;
    return (
      top: rect.top,
      left: rect.left,
      height: rect.height,
      width: rect.width,
    );
  }
  /// 此刻该画出来的 accent（旧色 → 新色）。
  Color? get _currentAccent {
    final base = _accent ?? _fromAccent;
    if (base == null) return null;
    final from = _fromAccent ?? base;
    return Color.lerp(from, base, Curves.easeOutCubic.transform(_anim.value));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 通栏 = `surfaceContainerLow`（原口径，逐像素不变）；
    // 卡片 = 「卡片色」（浅色纯白 / 深色 `#1A1A1A`，见 [card] 的说明）。
    //
    // ⚠ **铺了全应用背景图时，通栏那档要让位**（2026-10-11）：这一栏否则是一整块
    // 不透明的 `surfaceContainerLow`，背景图中线被它从中间截断（右栏是页面底、已经让过位）。
    // 让位之后它变成透明 —— 露出来的是背景图 + 遮罩，与右栏同一片底。
    // **卡片那档不透明**（卡片色 / 文字对比度是冻结的）—— 除非开了毛玻璃，见下。
    //
    // ⚠ **卡片毛玻璃时底色要换半透明那一档**（2026-10-11 追加）：不透明就看不见模糊
    // （`CardFrame` 会把背后糊掉，但这一栏自己那层不透明底把它盖回去了）。
    // 不透明度取 `cardGlassFillAlpha`（有下限，保证正文仍过 AA）。
    final background = widget.card
        ? (widget.cardGlass > 0
              ? cardGlassColor(context)
              : appCardColorOf(scheme))
        : (appBackgroundActive(context)
              ? Colors.transparent
              : scheme.surfaceContainerLow);
    // ⚠ **收起态不是另一棵子树**（2026-10-09 十一轮 · 用户：「侧边栏折叠也要显示图标，
    // 只是不显示每一项的文本了，高亮什么的照旧」）：原来是「窄轨 = 只有一枚按钮」，
    // 现在收起只是**宽度变窄 + 所有文本不画**，列表 / 分组 / 底部固定区 / 选中胶囊
    // 全部照旧 —— 也从根上避免了"换子树 → 滚动位置归零"那类问题（见 §44.4 ②）。
    // ⚠ 宽度是**补间**的（用户 2026-10-09 十二轮：「展开收起侧边栏要有动画」）：
    // `AnimatedContainer` 在 `width` 与 `HomeSidebar.collapsedWidth` 之间跑 [collapseDuration]，
    // 与 `home_screen` 那两层 `AnimatedPadding`（左缝 / 块间缝）**同时启动、同一时长**
    // → 收起来是「文字先消失、整块缩回去」，右栏同时让开。
    // ⚠ **两种形态返回的是同一个组件类型**（九轮那次的教训，见 §44.4 ②）：`collapsed`
    // 只改 `width` 与「文本画不画」，绝不换 key / 换类型，否则子树重挂（内嵌页滚动归零）。
    //
    // ⚠ **行的内容按「本行此刻有多宽」决定画不画文字**（十二轮 · 见 [_iconAndLabel]）：
    // 宽度是补间的，动画中途会出现「图标 18 + 缝 10 = 28 就已经超过可用宽 20」的帧 ——
    // 那种帧里连文字都不该有，`Row` 才不会 `RenderFlex overflowed by 8.0 pixels`
    // （实测：光把文字夹成 0 宽度**不管用**，那 8px 是图标 + 缝本身撑出去的）。
    // 工具行与底部固定区外面那两层 `ClipRect` 只是第二道保险（视觉上"切掉"而不是溢出）。
    final body = AnimatedContainer(
      // ⚠ `homeSidebar` 这个 key **测试在用**（量宽度 / 量矩形），不许换成测量用的那个。
      key: const Key('homeSidebar'),
      duration: HomeSidebar.collapseDuration,
      curve: Curves.easeOutCubic,
      // ⚠ **收起缩的是哪条边由方向决定**（用户 2026-10-11：「位置在上下左右」）：
      // 竖置（贴左右）缩宽度、横置（贴上下）缩高度。判据只有 [HomeSidebarSide] 一处。
      width: widget.side.isHorizontal
          ? null
          : (widget.collapsed
                ? kSidebarCollapsedExtent
                : widget.width),
      height: widget.side.isHorizontal
          ? (widget.collapsed
                ? kSidebarCollapsedExtent
                // ⚠ 横置用**自己的轨道高**，不是竖置那个 232：
                // 横置每格要放"图标 + 逐字竖排的文字"，232 装不下 →
                // 会静默落进"只画图标"那一支（见 [kSidebarHorizontalHeight] 的注释）。
                : kSidebarHorizontalHeight)
          : null,
      color: background,
      // ⚠ `Stack` 是为了那个**会飞的高亮框**（三十一轮）：它画在整栏之上、内容之下，
      // 位置由 `_rect` 给（本栏坐标系 → 滚动也跟着动，因为它量的是行的全局位置）。
      // ⚠ **不能**给这个 Stack 挂 `clipBehavior`：栏宽是补间的，收起那一下内容照旧
      // 由各行的 `ClipRect` 兜着（见上面那段），这里再裁一层会连带把高亮框裁掉。
      child: Stack(
        // 测量锚点与 `homeSidebar` 是**同一个盒子**（Stack 铺满 AnimatedContainer），
        // 所以行矩形减出来的就是本栏坐标系里的位置。
        key: _measureBarKey,
        children: [
          // ⚠ 主排轴由方向决定（2026-10-11）：竖置 = `Column`（本栏一列行）、
          // 横置 = `Row`（本栏一行格）。`crossAxisAlignment.stretch` 两种都成立。
          //
          // ⚠ 竖置那一支仍写 `Column`、**不合并成一个 `Flex`**：默认路径保持
          // "逐字一致"，回归时才好一眼看出是谁的锅。
          if (widget.side.isHorizontal)
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ⚠⚠ **横置时两格都必须包 `Flexible`**（2026-10-11 · 用户报
                // 「切到下方后窗口里什么都没有」）：
                // `Row` 给**非 flex 子级**的是**无界宽**，而 `_footerCell` 里是
                // `crossAxisAlignment: stretch` 的 `Column` → 直接
                // `BoxConstraints forces an infinite width` 断言 → **整页不画**。
                // 用 `Flexible`（fit 默认 loose）而不是 `Expanded`：两格各自按内容取宽、
                // 剩余空间留给……也留不出问题（两格合计不会超过总宽，
                // 因为"内容区"那格自己会用 `Expanded` 吃掉多余的）。
                // ⚠⚠ 固定区那一格在横置时要**给一个确定的宽**（2026-10-11 踩了两次）：
                // - `Expanded` → 强行占掉一半横幅（用户报的"一大块空白 + 右边两个小格"）；
                // - `Flexible`（fit loose）→ 外层 `Row` 要算**内在宽度**，
                //   而这一格外层是 `stretch` 的、内在宽无解 → 直接
                //   `BoxConstraints forces an infinite width` 断言。
                // 一个固定的宽最省事、也最稳：两格叠着（AI 上、设置下），
                // 宽度取高亮胶囊那一行的宽度口径（图标 30 + 缝 + 文字）。
                  Expanded(child: _scrollCell(context, scheme)),
                  if (_footerCell(context) case final cell?)
                    // ⚠⚠ **不再预先定宽**（2026-10-11 · 用户：「为什么不能适应宽度」）：
                    // 固定区那一格现在**自己按内容算宽**（见 `_footerWithAnchors` 的横置
                    // 分支 + [HomeSidebarFooterRow.computeHorizontalWidth]），
                    // 外面只要"把它放到最右、并允许它按内容取宽"就够了。
                    //
                    // ⚠ 必须包 `Align`（不是 `SizedBox`）：外层 `Row` 是 `stretch`，
                    // 会给这一格**紧高**（实测两格被拉成 `38x300`）；
                    // `Align` 把紧约束松成 `0..300`，于是它按内容取高、并按内容取宽。
                    Align(alignment: Alignment.centerRight, child: cell),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _scrollCell(context, scheme)),
                if (_footerCell(context) case final cell?) cell,
              ],
            ),
        ],
      ),
    );
    // 卡片形态：圆角 + 描边 + 阴影，内容按圆角裁掉（见 `lib/design/card_frame.dart`）。
    // ⚠ **不挂 key**（2026-10-09 九轮）：`CardFrame` 两种形态返回的是同一个
    // `AnimatedContainer`，就地补间即可；挂一个「随 card 变」的 Key 会让整棵子树
    // 重新挂载（侧栏不内含设置页，但同一份口径要一致）。
    return CardFrame(
      card: widget.card,
      radius: widget.radius,
      shadow: widget.cardShadow,
      glass: widget.cardGlass,
      child: body,
    );
  }

  /// 列表中要画的东西：概览行 + 各分组。
  List<Widget> _listChildren(BuildContext context, ColorScheme scheme) => [
    if (widget.onOverview != null) _overviewRow(context, scheme),
    // ⚠ **顶部固定项整段已撤**（2026-10-11）：那里从前只有「AI 助手」一条
    // （2026-09-19「紧贴数据一览」），现在 AI 移到了固定区，`sidebarPinned`
    // 与 `homePinnedSidebarEntries` 一并删除（用户：「侧边栏顶部不留 AI 了」）。
    for (final group in HomeServiceGroup.values)
      ..._group(context, scheme, group),
  ];

  /// 滚动区（含那个**会飞的高亮框**）。
  ///
  /// ⚠ 高亮框和滚动区关在同一个 `Stack` 里（三十一轮 · 用户报「动画好奇怪」）：
  /// 框画在本栏坐标系里，而固定区**不滚动** —— 选中行滚出可视区时，量出来的位置会
  /// 落到滚动区之外，不裁就糊到固定区上。关进 `Stack` 之后它天然只出现在滚动区内。
  ///
  /// ⚠ **滚动方向随主排轴走**（2026-10-11）：竖置上下滚、横置左右滚。
  /// ⚠ **不画滚动条**（用户 2026-10-09 十三轮：「我希望侧边栏滚动不显示滚动条」）。
  Widget _scrollCell(BuildContext context, ColorScheme scheme) {
    final horizontal = widget.side.isHorizontal;
    return Stack(
      children: [
        Positioned.fill(
          child: ScrollConfiguration(
            behavior: const _NoScrollbarBehavior(),
            // ⚠ **滚一下就要重新量**（真因之一）：行的全局位置随滚动变，
            // 不监听就变成"列表在滚、框钉在原地不动"。
            child: NotificationListener<ScrollNotification>(
              key: _measureScrollKey,
              onNotification: (notification) {
                // ⚠ **滚动时不能只靠"重新量"**（用户 2026-10-10 三十五轮：
                // 「滚动时…不能随着滚动立刻相应位置，而是慢慢变到目标位置」）：
                // 滚动通知是在 **reflow 之前**到的 —— 那一刻 `_measure()` 读到的
                // 还是**上一帧**的位置（实测：行已经到 784，量出来仍是 788，
                // 恒定落后一个滚动步长）。观感就是"糊在后面慢慢追"。
                //
                // 但这一帧的滚动**增量**是已知的，而"行在可视区里的位置"与 `pixels`
                // **严格反向** → 直接按增量把框平移，当帧严丝合缝；
                // 再挂一次帧末的量测兜底（回弹 / 边界 / 累积误差）。
                if (notification is ScrollUpdateNotification) {
                  final d = notification.scrollDelta ?? 0;
                  if (d != 0) _shiftPill(-d);
                }
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _retarget(animate: false);
                });
                return false;
              },
              // ⚠⚠ **横置时必须自己把滚轮接到横轴上**（用户 2026-10-11：
              // 「我希望横过来时仍能响应鼠标滚动」）：
              // `ListView` 的滚轮只认**自己的主排轴** —— 横置列表对垂直滚轮
              // **完全无反应**（滚轮给的是 `dy`，而列表要的是 `dx`）。
              // 竖置那一支**原样不动**（它本来就认滚轮）。
              //
              // ⚠⚠ 这里必须再套一个 `Builder`：`Listener` 的 `context` 仍在 `Scrollable`
              // **之上**，`Scrollable.maybeOf` 取不到本列表自己那个（实测滚轮毫无反应）。
              // 在 `Builder` 里取才拿得到能 `jumpTo` 的 `ScrollPosition`。
              child: Builder(
                builder: (scrollContext) {
                  final list = ListView(
                    // ⚠ 自己持的 controller：横置的滚轮要靠它的 `position`
                    // （三条"现取 position"的路都失败了，见 [_scrollController]）。
                    controller: _scrollController,
                    scrollDirection: horizontal
                        ? Axis.horizontal
                        : Axis.vertical,
                    padding: horizontal
                        ? const EdgeInsets.only(right: 12)
                        : const EdgeInsets.only(bottom: 12),
                    children: [
                      // ⚠ 横置时整条列表要**包成一行**（`ListView.children` 恒为竖排）。
                      //
                      // ⚠⚠ **居中要用 `Align` + `heightFactor`，不能用 `Center`**
                      // （2026-10-11 实测 · 用户报「切到下方后窗口里什么都没有」）：
                      // `Center` 会给子级**无界宽**，而这一行是一排 `Expanded`
                      // （都需要有界宽）→ 直接
                      // `BoxConstraints forces an infinite width` 断言 → **整页什么都不画**。
                      // `Align(heightFactor: 1)` 是"高度收成子级大小"的居中 ——
                      // 它**把宽度约束原样传下去**，所以 `Expanded` 拿到的还是有界宽。
                      if (horizontal)
                        Align(
                          alignment: Alignment.centerLeft,
                          heightFactor: 1,
                          child: Row(children: _listChildren(context, scheme)),
                        )
                      else
                        ..._listChildren(context, scheme),
                    ],
                  );
                  // ⚠ **两个方向分开写**（2026-10-11）：竖置那一支**逐字不动**给它
                  // 原来的 `ListView`（它本来就认滚轮）；只有横置才包这一层 `Listener`。
                  // 一开始写成"一个 `Listener` + 三元表达式挂 `onPointerSignal`"，
                  // 既不直观、也让"竖置是否被改动"变得难判。
                  if (!horizontal) return list;
                  return Listener(
                    // ⚠ `opaque`：`Listener` 默认 `deferToChild`，子级不认这个信号时
                    // 它自己也不参与命中。
                    behavior: HitTestBehavior.opaque,
                    onPointerSignal: (event) {
                      if (event is! PointerScrollEvent) return;
                      // ⚠ 用**自己持的** controller（见 [_scrollController]）——
                      // `Scrollable.maybeOf` 在这个位置实测取到 `null`。
                      if (!_scrollController.hasClients) return;
                      final position = _scrollController.position;
                      // 滚轮向下（dy > 0）= 内容往右走，与竖置"向下滚 = 内容往上走"
                      // 同一套直觉。
                      final delta = event.scrollDelta.dy;
                      if (delta == 0) return;
                      position.jumpTo(
                        (position.pixels + delta).clamp(
                          position.minScrollExtent,
                          position.maxScrollExtent,
                        ),
                      );
                    },
                    child: list,
                  );
                },
              ),
            ),
          ),
        ),
        // 会飞的高亮框：**唯一一个**，画在滚动内容之上。
        // ⚠ `IgnorePointer`：它只是观感，不许吃点击（行自己的 `InkWell` 照旧收事件）。
        // ⚠ 目标落在固定区时，量出来的位置会**超出滚动区** —— 那正是我们要的：
        // 框往那个方向飞出去、被滚动区裁掉，交接给固定区那一格自己的高亮；
        // 而不是"啪"地整个消失（用户报的「位置会闪动」）。
        //
        // ⚠⚠ **`_geometrySettled`**（2026-10-11 二轮）：侧栏宽度补间的头一帧先不画 ——
        // 那时位置还是上一帧量到的旧几何，画出来就会"错位一帧、下一帧弹回"，
        // 用户读到的正是「闪动一下」。行内的选中胶囊照旧亮着，所以不会显得"高亮没了"。
        if (_pillVertical != null && _geometrySettled)
          Positioned.fill(
            child: IgnorePointer(
              child: Stack(
                children: [
                  // ⚠⚠ **两条边必须跟着主排轴换**（2026-10-11 实测踩过）：
                  // 框的"长度"那一维由 [_measure] 给（它量的是行的矩形、已按方向缩过），
                  // 另一维是**交叉轴的内缩** —— 竖置时缩左右（`pillInset`）、
                  // 横置时要缩**上下**。
                  // 一开始把 `left/right` 写死成 `pillInset`，横置下框就拉成了
                  // **整条滚动区的宽**（实测 `Rect.fromLTRB(4, 101, 1196, 131)` ——
                  // 长 1192，而那一格只有 38 宽）。
                  if (widget.side.isHorizontal)
                    // ⚠ 交叉轴（高）取 [_measure] 算好的 `height`，**不要**写
                    // `top: pillInset, bottom: pillInset` —— `Positioned.fill` 已经把
                    // 四边都设成 0 了，再给 top/bottom 会被它盖掉，实测框高变成整条滚动区
                    // （232−8=224），而那一格只有 38 高。
                    Positioned(
                      left: _pillVertical!.left,
                      width: _pillVertical!.width,
                      top: _pillVertical!.top,
                      height: _pillVertical!.height,
                      child: DecoratedBox(
                        key: const Key('homeSidebarFlyingPill'),
                        decoration: sidebarPillDecoration(
                          context,
                          _currentAccent ?? scheme.primary,
                          selected: true,
                        ),
                      ),
                    )
                  else
                    Positioned(
                      left: HomeSidebar.pillInset,
                      right: HomeSidebar.pillInset,
                      top: _pillVertical!.top,
                      height: _pillVertical!.height,
                      child: DecoratedBox(
                        key: const Key('homeSidebarFlyingPill'),
                        decoration: sidebarPillDecoration(
                          context,
                          _currentAccent ?? scheme.primary,
                          selected: true,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// 固定区那一格（分隔线 + 那几行），`widget.footer` 为 null 时返回 null。
  ///
  /// ⚠ **只在内容区与固定区之间画一条"轻分割线"**（用户 2026-10-10 三十四轮：
  /// 「算了，我希望改成不连接左右边界的轻分割线，去除阴影」）——
  /// 两侧各退 [HomeSidebar.pillInset]，与高亮胶囊的边界对齐；除此之外侧栏里
  /// **一条线都不许再加**。
  /// ⚠ 线色用 `AppColors.hairline`（**不是**裸 `outlineVariant.withValues`）：
  /// `outlineVariant` 深色下自带 alpha（10% 白），`withValues` 是**替换**不是相乘，
  /// 写 0.6 会变成 60% 白、在 `#1A1A1A` 上混出刺眼的亮线（用户原话「太亮」）。
  Widget? _footerCell(BuildContext context) {
    final footer = widget.footer;
    if (footer == null) return null;
    final horizontal = widget.side.isHorizontal;
    // ⚠ 方向化：竖置是**上面一条横线**，横置要变成**侧边一条竖线**
    // —— 线是"内容区与固定区的分界"，跟着主排轴走。
    final inset = horizontal
        ? const EdgeInsets.symmetric(vertical: HomeSidebar.pillInset)
        : const EdgeInsets.symmetric(horizontal: HomeSidebar.pillInset);
    // ⚠⚠ 横置那一份**单独写**（2026-10-11 · 用户报「设置和 ai 的固定区显示不对」）：
    //
    // 原来是 `stretch` 的 `Column` + 一条 `width: 1` 的 `SizedBox`，**两头不讨好**：
    // `stretch` 在**交叉轴**（这里恰好是宽）把子级撑满 → 那条"竖线"被撑成整条 541 宽；
    // 而它在**主轴**（高）上是 `height: null` → **塌成 0 高**。实测
    // `(550,395,1091,395) 541x0` —— 既不是一条线、又占满了宽。
    // 同时两行也被撑满 541 宽 → 看着就是"一大块空白 + 右边两个小格"。
    //
    // 横置的正确形状：
    // - **线是竖的**：宽 1、高撑满这一格（`stretch` 主轴拉伸）；
    // - **固定区收到内容宽**：`IntrinsicWidth` 在 `_mainCells` 里包着它，
    //   这一格自己 `MainAxisSize.min` —— 别去占满给的那半条横幅；
    // - 主轴上别加 `mainAxisAlignment.center`（两格会挤到中间、线也跟着短一截）。
    //
    // ⚠⚠ **两格的高度由 `crossAxisAlignment.center` 定住**（2026-10-11 实测）：
    // 用 `stretch` 时它们会被拉到**整格那么高**（实测 `38x300`）——
    // 一格本该只有"图标 + 几个竖排字"那么高。改成 `center` 之后是自然高。
    if (horizontal) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        // ⚠⚠ **不能是 `MainAxisSize.min`**（2026-10-11 实测）：`min` 会让这一行
        // **按子级的自然宽**排，外面给的 161 宽就传不到子级 —— 两行拿到的是
        // **无界宽**（探针实测 `row w=Infinity`），于是文字按自然宽铺、被裁掉，
        // 同时整块又不占满、贴不到窗口右边。
        // 用默认的 `max` + `MainAxisAlignment.end`：占满、并把内容推到最右。
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          // 竖线：高要"撑满这一格"，但那只在 `stretch` 下才成立 ——
          // 现在交叉轴是 `center`，所以显式给它 `double.infinity`（有界高来自外层）。
          SizedBox(
            key: const Key('homeSidebarFooterDivider'),
            width: 1,
            height: double.infinity,
            child: ColoredBox(color: AppColors.hairline(context)),
          ),
          // ⚠ 线右缝 + 两格之间的缝都用同一个口径（[HomeSidebar.pillInset] ×2）。
          const SizedBox(width: HomeSidebar.pillInset * 2),
          // ⚠ 外面这层 `ClipRect` 是给**收起动画**用的：那 200ms 里文本还在画、
          // 轨道已经收窄 → 不裁就是 `RenderFlex overflowed`。
          ClipRect(
            child: Padding(
              // ⚠ 固定区那几行**自己归侧栏管**，可调用方给的是裸 `Column` / `Row`
              // （没有 key）—— 所以这里替它们套上测量锚点：**按 child 的顺序**。
              // 这样高亮框才能飞到它们身上（否则点这几行时框整个消失 =
              // 用户报的「位置会闪动」）。
              padding: EdgeInsets.symmetric(
                horizontal: HomeSidebar.pillInset,
              ),
              child: _footerWithAnchors(footer),
            ),
          ),
        ],
      );
    }
    // ⚠ 竖置这一份**不套 `Expanded`**（也不给分隔线显式内缩 —— 内缩由外层那层
    // `Padding(padding: inset)` 统一给，两种方向各一套；横置那支的缩进在它自己的
    // `Row` 里）。外面 `_mainCells` 那个 `Column` 已经用 `Expanded` 包过一层，
    // 靠它把固定区压到底边；这里再套一层就是"嵌套 `Expanded`"，直接犯断言
    // （实测：一加这两条就红）。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: inset,
          child: SizedBox(
            key: const Key('homeSidebarFooterDivider'),
            height: 1,
            child: ColoredBox(color: AppColors.hairline(context)),
          ),
        ),
        // ⚠ 外面这层 `ClipRect` 是给**收起动画**用的：那 200ms 里文本还在画、
        // 轨道已经收窄 → 不裁就是 `RenderFlex overflowed`。
        ClipRect(
          child: Padding(
            // ⚠ 固定区那几行**自己归侧栏管**，可调用方给的是裸 `Column` / `Row`
            // （没有 key）—— 所以这里替它们套上测量锚点：**按 child 的顺序**。
            // 这样高亮框才能飞到它们身上（否则点这几行时框整个消失 =
            // 用户报的「位置会闪动」）。
            padding: inset,
            child: _footerWithAnchors(footer),
          ),
        ),
      ],
    );
  }

  /// 顶部「数据一览」：右侧面板的默认内容，也是唯一的「返回概览」入口。
  ///
  /// ⚠ 高亮判据是 [overviewSelected] 而不是 `selectedTitle == null`（2026-10-09 五轮
  /// 用户报的 bug：「点底部设置或我的，会导致设置/我的高亮，然后此时上方功能区的高亮
  /// 不消失」）——底部固定区的两行**不是目录条目**，选中它们时 `selectedTitle` 也是
  /// null，于是「数据一览」被误判成选中，侧栏上下一同高亮 ✗。
  Widget _overviewRow(BuildContext context, ColorScheme scheme) {
    final selected = widget._overviewSelected;
    final accent = scheme.primary;
    return KeyedSubtree(
      key: _overviewAnchor,
      child: InkWell(
        key: const Key('homeSidebarOverview'),
        onTap: widget.onOverview,
        hoverColor: accent.withValues(alpha: 0.06),
        child: _rowShell(
          context,
          selected: selected,
          accent: accent,
          child: _iconAndLabel(
            icon: Icon(Icons.dashboard_outlined, size: 18, color: accent),
            label: homeSidebarOverviewTitle,
            scheme: scheme,
            selected: selected,
          ),
        ),
      ),
    );
  }

  List<Widget> _group(
    BuildContext context,
    ColorScheme scheme,
    HomeServiceGroup group,
  ) {
    // ⚠ 2026-10-11 起**不需要再摘固定项**：`sidebarPinned` 已删（AI 移到底部固定区），
    // 分组里就是该组要画的全部条目。留着这段过滤会是死代码。
    final items = homeServiceEntriesInGroup(widget.entries, group);
    if (items.isEmpty) return const [];
    // ⚠ **横置时分组是"一段"而不是"一节"**（2026-10-11）：竖置是"标题压着一列行"，
    // 横置要变成"一格竖排标题 + 横着排开的行"。两条分支都在这里判一次，
    // 别把方向判据散到 `_row` / `_rowShell` 里去。
    if (widget.side.isHorizontal) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: widget.collapsed
                // 收起（细横轨）时标题换成一小段留白，与竖置那条"同宽分隔线"同义。
                ? const SizedBox(key: Key('homeSidebarGroupRule'), width: 1, height: 18)
                : _VerticalLabel(
                    text: group.title,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ),
        for (final item in items) _row(context, item),
      ];
    }
    return [
      // 分组标题：**收起时不画文字**，改成一条与图标同宽的分隔线 ——
      // 既保住「这里换了一组」这个信息，又不会在 40 宽的轨道里换行 / 溢出。
      if (widget.collapsed)
        Padding(
          padding: EdgeInsets.fromLTRB(
            HomeSidebar.rowPadding + HomeSidebar.pillInset,
            10,
            HomeSidebar.rowPadding,
            10,
          ),
          child: Divider(height: 1, thickness: 1, color: AppColors.hairline(context)),
        )
      else
        Padding(
          // 分组标题与行内容左对齐（缩进跟着行的外边距走，见 [_rowShell]）。
          padding: EdgeInsets.fromLTRB(
            HomeSidebar.rowPadding + HomeSidebar.pillInset,
            14,
            HomeSidebar.rowPadding,
            6,
          ),
          child: Text(
            group.title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final item in items) _row(context, item),
    ];
  }

  Widget _row(BuildContext context, HomeServiceEntry item) {
    final scheme = Theme.of(context).colorScheme;
    final selected = item.title == widget.selectedTitle;
    return KeyedSubtree(
      key: _itemAnchors.putIfAbsent(item.title, () => GlobalKey()),
      child: InkWell(
        key: Key('homeSidebarItem-${item.title}'),
        onTap: () {
          final select = widget.onSelect;
          if (select != null) {
            select(item);
          } else {
            item.onTap();
          }
        },
        hoverColor: item.accent.withValues(alpha: 0.06),
        child: _rowShell(
          context,
          selected: selected,
          accent: item.accent,
          child: _iconAndLabel(
            icon: Icon(item.icon, size: 18, color: item.accent),
            label: item.title,
            scheme: scheme,
            selected: selected,
          ),
        ),
      ),
    );
  }

  /// 「图标 +（有地方放时才画的）文本」—— 侧栏每一行的内容都是这一对。
  ///
  /// 用户 2026-10-09 十一轮：「侧边栏折叠也要显示图标，只是不显示每一项的文本了，
  /// 高亮什么的照旧」。
  ///
  /// ⚠ **判据是「本行此刻有多宽」而不是「侧栏收没收起」**（十二轮 · 逐帧实测把这里
  /// 定死了）：宽度是**补间**的，收起动画中途会出现 `room = 20` 这种帧 —— 此时
  /// **图标 18 + 缝 10 = 28 就已经超过 20**，光把文字夹成 0 照样 `RenderFlex
  /// overflowed by 8.0 pixels`（那 8px 就是被撑出去的图标 + 缝）。
  /// 所以：**放不下就只画图标**（连那道 10 的缝一起收掉），这样任何宽度都不会溢出。
  ///
  /// 宽度阈值怎么来的：`iconSize + gap + minLabelWidth`。给文字留不到
  /// [minLabelWidth] 就干脆不画 —— 比画一两个字的省略号干净。
  Widget _iconAndLabel({
    required Widget icon,
    required String label,
    required ColorScheme scheme,
    required bool selected,
  }) {
    const iconSize = 18.0;
    const gap = 10.0;
    const minLabelWidth = 24.0;
    final iconBox = SizedBox(
      width: iconSize,
      height: iconSize,
      child: FittedBox(fit: BoxFit.contain, child: icon),
    );
    final style = TextStyle(
      fontSize: 13.5,
      color: scheme.onSurface,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
    );
    // ⚠ **横置时这一对要竖过来**（2026-10-11）：图标在上、文字**逐字竖排**在下
    // （用户：「在上下时，文本改成竖向显示」）。
    // ⚠ 判据是"本格此刻有多**高**"（与竖置那边"有多宽"对称）：收起动画的中途
    // 会出现 `room = 20` 那种帧，放不下就只画图标 —— 与竖置那条完全同一套口径，
    // 免得两个方向各有一套"什么时候丢文字"的规则。
    if (widget.side.isHorizontal) {
      // ⚠⚠ **容量由外面算好给进去**（2026-10-11 · 用户：「各功能的文本都显示不全」）：
      // 之前让 `_VerticalLabel` 按**自己收到的高**推，而那个高是"整个胶囊的内高"
      // 再减去图标与缝之后剩下的 —— 它自己**看不到**图标那几十像素，
      // 于是推出来的行数比实际多，4 字标题就变成 `数/据/一…`。
      // 现在用同一份口径 [_horizontalCapacity] 一次算清（与 `computeHorizontalWidth` 共用），
      // 行数/列数**只有一个出处**。
      final glyphs = label.characters.where((c) => c.trim().isNotEmpty).length;
      final cap = _horizontalCapacity(glyphs);
      return LayoutBuilder(
        builder: (context, constraints) {
          // ⚠⚠ **兜底：放不下就只画图标**（收起态的横轨只有 40 高）。
          //
          // 这里踩过两次，两个方向都错过，所以判据写清楚：
          // - 太**严**（`room ≥ 图标 18 + 缝 2 + 行数 × 20`）：`room` 是**这一格**
          //   可用高（胶囊内已扣过胶囊内边距），拿"图标+全部文字"去比会永远不成立 ——
          //   4 字标题**直接丢掉文字**（用户报「有的条目没字」）；
          // - 太**松**（只判 `room ≥ 图标`）：收起态 40 高时图标能放下，于是继续往下画
          //   文字 → `RenderFlex overflowed by 67 pixels`（实测）。
          //
          // 正确口径 = **能放下"图标 + 至少一行字"才画文字**，
          // 而且这个高要用**外面给的 `rows`**（= 容量口径里的行数）去算，不能再推一套。
          final room = constraints.maxHeight;
          final needFull = _hIconTopInset + iconSize + _hIconGapSize;
          if (!room.isFinite || room < needFull + _verticalLineHeight) {
            return Center(child: iconBox);
          }
          // ⚠ 放得下"一行"但放不下全部：把行数按实际可用高夹一下（宁少画一行，不溢出）。
          final fitRows = ((room - needFull) / _verticalLineHeight)
              .floor()
              .clamp(1, cap.rows);
          // ⚠⚠ **图标定住、文字跟在下面**（用户 2026-10-11：「图标对齐（成一条直线）」）。
          //
          // 试过两版都不对：
          // - `center`（整块居中）：2 字条目的"图标+文字"比 4 字的**矮 40**，
          //   居中就把图标抬高 20 ⇒ 实测图标顶 `[22,22,42,22,22,42]`（参差）；
          // - `start`（整块贴顶）：要求"内容比格子矮时顶到上边"，而这一格的内容高
          //   **随字数变**，贴顶只是把参差换个方向。
          //
          // 正解 = 把图标**钉在固定的 y 上**：上面垫一个**固定高度**的占位
          // （与文字行数无关），文字再跟在它下面。无论 2 字还是 4 字，
          // 每个图标的 y 都相同 —— 这就是"成一条直线"。
          //
          // ⚠ `Column` 用**默认的 `max`**（不是 `min`）+ `MainAxisAlignment.start`：
          // `min` 会让整块**贴底**（`Column` 在 `stretch` 里从底部量），
          // 垫的那点占位根本顶不上去 —— 实测图标顶 29 而不是 22。
          // 用 `max` + `start` 才是"从格子顶端往下排"。
          return Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              const SizedBox(height: _hIconTopInset),
              iconBox,
              const SizedBox(height: _hIconGapSize),
              // ⚠ 文字**不再 `Flexible`**：图标已经钉住，文字按自己内容高排在下面即可；
              // 套 `Flexible` 会让它去抢剩余空间、把整体高度算乱（实测多出 2px 溢出）。
              _VerticalLabel(
                text: label,
                style: style,
                rows: fitRows,
                cols: cap.cols,
              ),
            ],
          );
        },
      );
    }
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth;
        if (!room.isFinite || room < iconSize + gap + minLabelWidth) {
          return iconBox;
        }
        final labelWidth = (room - iconSize - gap).clamp(0.0, double.infinity);
        return Row(
          children: [
            iconBox,
            const SizedBox(width: gap),
            // ⚠ 文字外面那层 `Stack` 是「裁剪型布局、不报溢出」的保险：宽度补间期间
            // 万一还被量到比 `labelWidth` 窄的框，也不会冒出 `RenderFlex overflowed`
            // （真正的裁剪由侧栏那层 `ClipRect` 做）。
            SizedBox(
              width: labelWidth,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                alignment: AlignmentDirectional.centerStart,
                children: [
                  SizedBox(width: labelWidth, child: text),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// 行外壳：恒定的定高 + **圆角高亮胶囊**（选中才着色）。
  ///
  /// 用户 2026-10-09 十轮：「我希望改成圆角高亮，侧边条改成短的圆角的」——
  /// 取代原来那条**通高 3px 左侧指示条**（胶囊的样式与三个口径见
  /// [sidebarPillDecoration]）。
  ///
  /// 两层缩进的账：外层 [HomeSidebar.pillInset]（胶囊与侧栏左右边缘之间）＋ 内层
  /// [HomeSidebar.pillHorizontalPadding]（胶囊内部留白）＝ [HomeSidebar.rowPadding] —— 于是**图标 / 文字仍在
  /// 原来的 x 上**，只有高亮块自己缩了进来。
  Widget _rowShell(
    BuildContext context, {
    required bool selected,
    required Color accent,
    required Widget child,
  }) {
    return Container(
      // ⚠ 横置有**自己的行高**（[kSidebarHorizontalRowHeight]）：那一维要放
      // "图标 18 + 缝 2 + 逐字竖排的文字"，38 装不下（见该常量的注释）。
      height: widget.side.isHorizontal
          ? kSidebarHorizontalRowHeight
          : HomeSidebar.rowHeight,
      padding: EdgeInsets.symmetric(
        horizontal: HomeSidebar.pillInset,
        vertical: HomeSidebar.pillVerticalInset,
      ),
      // ⚠ **这里只留几何，不再画高亮**（用户 2026-10-10 三十一轮：
      // 「我希望是高亮框有移动和颜色大小改变动画」）。
      //
      // 高亮本身由侧栏那一层**唯一一个会飞的框**负责（见 [_flyingHighlight] /
      // `TweenAnimationBuilder<Rect?>`）：换选中项时它从旧行**平移**到新行，
      // 同时把颜色与尺寸一起补间过去。所以本行只用一个**透明**的占位盒把矩形与内边距占住
      // （图标 / 文案的 x 不变），填充与描边都交给那个飞行的框。
      //
      // ⚠ 于是"本行选不选中"不再影响这里的观感 —— 但仍要把 [selected] / [accent] 留在签名里：
      // 旧调用点与测试都在用，而且飞行框的目标矩形就是按这些行算出来的。
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: HomeSidebar.pillHorizontalPadding,
        ),
        alignment: Alignment.centerLeft,
        child: child,
      ),
    );
  }
}

/// **逐字竖排**的文字（侧栏横置时用）。
///
/// 用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，其中在上下时，
/// 文本改成竖向显示」。
///
/// 竖排取**中文的天然读法**：一个字一行（「课程」→ 课在上、程在下），
/// 而不是把整行文字旋转 90°（那样得歪头看，中文项目里几乎不这么做）。
/// `Column` + 每字一个 `Text` 就够 —— 字形不侧躺、字距也不用手调。
///
/// ⚠ 逐字拆只对**中日韩**合适；拉丁字母会变成一列单字母（"AI" 还能读，
/// "JP" 这种缩写就读不出来了）。本项目侧栏文案本来就是中文标题，故固定按字拆。
class _VerticalLabel extends StatelessWidget {
  const _VerticalLabel({
    required this.text,
    required this.style,
    this.rows,
    this.cols,
  });

  final String text;
  final TextStyle style;

  /// 由调用方指定"放得下几行"与"一行几个字"。
  ///
  /// ⚠⚠ **一定要传**（2026-10-11 反复踩）：不传时本件按**自己收到的约束**推，
  /// 而调用方（[HomeSidebarFooterRow.computeHorizontalWidth]）按**行高常量**推 ——
  /// 两处会算出不同的行数，于是"外层以为放得下、内层却截了字"。
  /// 实测：目录行那 57 高让内层判 2 行，外层按 92 行高判 3 行 →
  /// `数据一览` 显示成 `数/据…`（用户报的「各功能的文本都显示不全」）。
  /// 传进来之后**容量只有一个出处**。
  final int? rows;
  final int? cols;

  /// 一行字实际占多高（用来算"这一格放得下几行"）。
  ///
  /// ⚠ **估大了和估小了都出事**（2026-10-11 · 两个 bug 都栽在这个数上）：
  /// - 估**小**（19）：收起态那 8 高的余量被判成"还放得下 1 行"，画出来就是
  ///   `RenderFlex overflowed by 11 pixels`（用户报的「折叠时固定区有 ui 报错」）；
  /// - 估**大**（22）：展开态那 90 高的文字区只判到 **4** 行……
  ///   看似够，但它同时决定 [HomeSidebarFooterRow.computeHorizontalWidth] 算几列 ——
  ///   行数少了就要更多列，列一多就超宽，最后还是截字
  ///   （用户报的「各功能的文本都显示不全」）。
  ///
  /// 取 **20**：13.5 号字一行实测约 19，20 留一点余量，又正好让 90 高放下 **4 行**
  /// （`(90/20).floor() == 4`）—— 与最长的 4 字标题对齐。
  static const double _lineHeight = 20;

  /// 一个竖排字的宽度上限（**只用来夹住外面那层 `SizedBox` 的宽**）。
  ///
  /// ⚠ 别拿它算列数 —— 真实字宽随内容变（中文 ≈ 13.5、拉丁更窄），估大了会**低算列数**
  /// （用户报的「各功能的文本都显示不全」就是这么来的）。列数一律问 [_glyphWidth]。
  static const double _maxGlyphWidth = 16;

  /// 这个标签里**最宽那个字**的实际宽度（用 `TextPainter` 量，不估）。
  double _glyphWidth(BuildContext context) {
    var widest = 0.0;
    for (final ch in text.characters) {
      if (ch.trim().isEmpty) continue;
      final p = TextPainter(
        text: TextSpan(text: ch, style: style),
        textDirection: Directionality.of(context),
      )..layout();
      if (p.width > widest) widest = p.width;
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    // ⚠⚠ **容量只在一个地方算**（2026-10-11 · 用户报「各功能的文本都显示不全」）：
    // 行数/列数优先取调用方给的（[rows] / [cols]），拿不到才退回"按自己的约束推"。
    // 两处各推一套时必然对不上 —— 实测目录行那 57 高让内层判 2 行，外层按行高 92 判 3 行，
    // `数据一览` 就显示成 `数/据…`。
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        // ⚠ 列数按**实测字宽**算（别用常量估：估 16 而实际 13.5 就会低算列数）。
        final glyph = _glyphWidth(context);
        final cols =
            this.cols ??
            ((width.isFinite && glyph > 0)
                ? (width / glyph).floor().clamp(1, 4)
                : 1);
        // ⚠ 行数：`height` 已经是"留给文字的那部分"（调用方扣过图标/缝/内边距）。
        final rows =
            this.rows ??
            (height.isFinite
                ? (height / _lineHeight).floor().clamp(1, 16)
                : 3);
        final capacity = rows * cols;
        final chars = text.characters.take(capacity).toList();
        final clipped = text.characters.length > chars.length;
        // ⚠⚠ **放不下就一个字都不画**（2026-10-11 · 用户报「折叠时，固定区也有 ui 报错」）：
        // 收起态的横轨只有 40 高，扣掉图标 18 + 缝 2 + 上下内边距 12，留给文字只有 **8**，
        // 而一行 13.5 号字本身就要 ~19 —— 这时候画哪一个字都会溢出。
        // 宁可只留图标（`ClipRect` 挡不住 `RenderFlex overflowed` 那条断言）。
        if (rows < 1 || (!height.isFinite ? false : height < _lineHeight)) {
          return const SizedBox.shrink();
        }
        // ⚠ 外面这层 `ClipRect` 是第二道保险：`Column`/`Row` 的自然尺寸**不服从**
        // 父级上限，万一还算多了，裁掉比溢出好。
        // ⚠ **宽度也要夹**（2026-10-11 实测）：不夹的话这些 `Text` 会按自己的自然宽
        // 铺出去、**画到格子外面**（实测「AI 助手」那几个字落在 x≈1290，
        // 而侧栏右边界只有 1091）。
        return ClipRect(
          child: SizedBox(
            width: width.isFinite
                ? width.clamp(0.0, _maxGlyphWidth * 4)
                : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < chars.length; i += cols)
                  SizedBox(
                    // ⚠ **每一行都夹住高**：不夹的话 `Row` 里那个 `Text` 的自然高
                    // 会顶破 `Column`（就是上面那条断言的来源）。
                    height: _lineHeight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var j = i; j < i + cols && j < chars.length; j++)
                          Text(
                            // 截断标记挂在**最后一个字**上，比多占一行省地方。
                            j == chars.length - 1 && clipped
                                ? '${chars[j]}…'
                                : chars[j],
                            style: style,
                            textAlign: TextAlign.start,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NoScrollbarBehavior extends MaterialScrollBehavior {
  const _NoScrollbarBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// 展开 / 收起侧栏的那枚小按钮（用户 2026-10-09 七轮：「我希望侧边栏可收起」）。
///
/// 两种位置同一个组件（所以 Key 只有一个）：