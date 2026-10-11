/// 侧栏**贴哪一边**的口径（上下左右四向）。
///
/// 用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，其中在上下时，
/// 文本改成竖向显示」。
///
/// 纯逻辑、无 Flutter 依赖：方向带来的**所有**差异（横置还是竖置、主/交叉轴是谁、
/// 收起后缩的是哪条边、文字该不该逐字竖排）都在这里判一次，
/// 页面与侧栏只按这里的结果渲染 —— 免得"横置"这件事散在 `home_sidebar.dart`
/// 与 `home_screen.dart` 里各写一遍（那正是漂移的开始）。
library;

/// 侧栏在窗口里的四向位置。
///
/// ⚠ **顺序 = 设置页里四选一的显示顺序**（上 / 下 / 左 / 右），
/// 也是"用户找得到从左开始的习惯"的排法：先上下、再左右。
enum HomeSidebarSide {
  top('上', '侧栏横在内容上方，文字逐字竖排'),
  bottom('下', '侧栏横在内容下方，文字逐字竖排'),
  left('左', '侧栏竖在内容左侧（改造前的默认形态）'),
  right('右', '侧栏竖在内容右侧');

  const HomeSidebarSide(this.label, this.description);

  /// 设置页里的选项名。
  final String label;

  /// 设置页里的说明文案。
  final String description;

  /// 是不是**横置**（贴上下边 → 主排方向是水平）。
  ///
  /// 它一个判据管三件事：① 侧栏内部改排 `Row`；② 文字**逐字竖排**；
  /// ③ 收起时缩的是**高度**而不是宽度。
  bool get isHorizontal => this == HomeSidebarSide.top || this == HomeSidebarSide.bottom;

  /// 是不是竖置（贴左右边）。
  bool get isVertical => !isHorizontal;

  /// 贴的是不是**主轴的后端**（右 / 下）。
  ///
  /// 用来决定"侧栏与内容谁排前面"：`Row` / `Column` 的 children 顺序由它翻。
  bool get isTrailing => this == HomeSidebarSide.right || this == HomeSidebarSide.bottom;

  /// 从落盘字符串还原（未知值 / null → [HomeSidebarSide.left]）。
  ///
  /// ⚠ 兜底是 **left** 而不是"第一个值"：改造前侧栏**只有左侧**这一种形态，
  /// 老用户盘上没有这个 key —— 收到 null 时必须还原成他们一直看的样子。
  /// （`HomeSidebarSide.values.first` 是 top，拿它兜底会让所有老用户
  /// 一升级就看见侧栏跳到顶上。）
  static HomeSidebarSide fromName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return HomeSidebarSide.left;
  }
}

/// 侧栏收起后那条**窄轨的横截面**（= 轨道有多粗），逻辑像素。
///
/// 与 `HomeSidebar.collapsedWidth` 同源同值：竖置时它是**宽**，
/// 横置时它是**高**（见 [sidebarCollapsedExtent]）。
const double kSidebarCollapsedExtent = 40;

/// 侧栏展开时**竖置**的宽度（逻辑像素）。
///
/// 横置时没有对应的"固定长度"——长度就是窗口宽度（见 [sidebarExpandedLength]）。
const double kSidebarExpandedWidth = 232;

/// 侧栏展开时**横置**的高度（逻辑像素）。
///
/// ⚠ 比竖置的 232 大不少，且**不能再压**：横置时每一格是"图标 18 + 缝 2 + 逐字竖排的
/// 文字"，竖排要**几行就是几十像素**。竖置那边一行的内高是
/// `rowHeight 38 − pillVerticalInset 4×2 = 30`，装不下「图标 + 文字」→
/// 会静默落进"只画图标"那一支（实测：横置下 `ROWCONSTRAINTS maxH=30.0`，
/// 行文字整个不画，只剩分组标题）。
/// 所以横置用自己的行高与轨道高（[kSidebarHorizontalRowHeight] / 本常量）。
const double kSidebarHorizontalHeight = 300;

/// 横置时**一行（一格）**的高度（逻辑像素）。
///
/// 内高 = 本值 − 上下各 4 = 88，够放「图标 18 + 缝 2 + 竖排文字」。
///
/// ⚠ 这个数**直接决定目录行能显示几个字**（用户 2026-10-11：
/// 「各功能的文本都显示不全」）：探针实测行高 85 时那一行的标签只拿到 **57 高**
/// （85 − 图标 30 − 缝 2 − 胶囊上下内边距 12），按「一行 ≈ 20」只够 **2 行** ——
/// 而侧栏里 4 字标题（`数据一览` / `教务系统` / `培养方案`）很常见，2 行必然截字。
/// 92 才够 **3 行**（`(61/20).floor() == 3`）。
/// ⚠ 行数是 `_VerticalLabel` 按可用高算的，而**折列的列数又由行数反推** ——
/// 所以这个数调小会连带把文字截掉，别只看"图标放得下"。
const double kSidebarHorizontalRowHeight = 92;

/// 侧栏展开时沿**主排方向**占的长度。
///
/// - 竖置：宽度 = [kSidebarExpandedWidth]（232）；
/// - 横置：**铺满窗口宽度** —— 一条横栏没有理由只占一半，
///   而且条目是按组横排的，长度不够就会挤成一团。
double sidebarExpandedLength({
  required HomeSidebarSide side,
  required double availableWidth,
}) => side.isVertical ? kSidebarExpandedWidth : availableWidth;

/// 侧栏此刻**沿主排方向**占的长度（收起 = 窄轨的横截面）。
double sidebarExtent({
  required HomeSidebarSide side,
  required bool collapsed,
  required double availableWidth,
}) => collapsed
    ? kSidebarCollapsedExtent
    : sidebarExpandedLength(side: side, availableWidth: availableWidth);

/// 侧栏与内容之间那道缝该由**哪一侧**留出。
///
/// 竖置时它是水平的（左栏留右边、右栏留左边）；横置时它是垂直的（上栏留下边、下栏留上边）。
/// 返回的 `EdgeInsets` 只有**一条边**非零 —— 缝的那条边。
///
/// [gap] 的取值口径仍走 `home_card_gap.dart` 的 `cardGapMetricsOf`（用户 2026-10-09
/// 十七轮：卡片间距与窗口边距同值 = `a`），本函数只管**方向**。
EdgeInsetsLike sidebarGapEdge(HomeSidebarSide side, double gap) =>
    EdgeInsetsLike(
      left: side == HomeSidebarSide.right ? gap : 0,
      right: side == HomeSidebarSide.left ? gap : 0,
      top: side == HomeSidebarSide.bottom ? gap : 0,
      bottom: side == HomeSidebarSide.top ? gap : 0,
    );

/// 侧栏贴窗口那一侧该留的边距（与 [sidebarGapEdge] 同为 `a`）。
///
/// 竖置：左栏留**左**、右栏留**右**；横置：上栏留**上**、下栏留**下**。
/// 另一条横向边（底 / 顶）也一起留，与改造前"侧栏也留底边"的口径一致
/// —— 否则两张卡的下边不齐（用户 2026-10-09 二十三轮报过）。
EdgeInsetsLike sidebarWindowEdge(HomeSidebarSide side, double gap) =>
    EdgeInsetsLike(
      left: side == HomeSidebarSide.left ? gap : 0,
      right: side == HomeSidebarSide.right ? gap : 0,
      top: side == HomeSidebarSide.top ? gap : 0,
      bottom: side == HomeSidebarSide.bottom ? gap : 0,
    );

/// 一个**不依赖 Flutter** 的四边数值（`EdgeInsets` 的同形替身）。
///
/// ⚠ 为什么要这个替身：本文件是**纯逻辑**（文件头那条口径），
/// 引 `package:flutter/material.dart` 只为拿 `EdgeInsets` 不划算 ——
/// 它会把"方向口径"和渲染层绑死，单测也得起 Flutter 环境。
/// 渲染层再把它翻成真正的 `EdgeInsets`（一行的事，见 `home_screen.dart`）。
class EdgeInsetsLike {
  const EdgeInsetsLike({
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  @override
  bool operator ==(Object other) =>
      other is EdgeInsetsLike &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() => 'EdgeInsetsLike($left, $top, $right, $bottom)';
}
