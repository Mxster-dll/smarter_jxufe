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

/// 横置时**一行（一格）**的高度（逻辑像素）。
///
/// ## 口径：**正好等于"最高项"**（2026-10-11 · 用户四轮打磨出来的）
///
/// 用户依次说过：「图标对齐（成一条直线）」「文本应该是单列」「侧栏高度应该等于
/// **最高项**高度」→ 最后又指出「感觉现在高度还是**略大于**最长项的高度」。
/// 所以这个数**不留余量**，一项一项加起来：
///
/// | 项 | 高 |
/// |---|---|
/// | 行外壳的上下内边距（`pillVerticalInset 4` × 2） | 8 |
/// | 胶囊的上下内边距（`pillHorizontalPadding 6` × 2） | 12 |
/// | 图标上留白（`_hIconTopInset`） | 12 |
/// | 图标 | 18 |
/// | 图标与文字的缝 | 2 |
/// | 文字 **4 行** × 20（`_verticalLineHeight`） | 80 |
/// | **合计** | **132** |
///
/// 「4 行」= 侧栏里最长的标题（4 个汉字：`数据一览` / `教务系统` / `培养方案`）；
/// 文本单列 ⇒ 4 个字就占 4 行。所有格子等高 ⇒ 图标自然成一条直线。
///
/// ⚠ **别再"留点余量"**：144 那版比最高项多 **12** 的死白，一眼就看得出来。
/// 「刚好放得下」由 `_iconAndLabel` 的容量判据兜着（放不下就只画图标，不会溢出）。
const double kSidebarHorizontalRowHeight = 132;

/// 侧栏展开时**横置**的高度（逻辑像素）—— **与一格同高**。
///
/// ⚠ 不是另外拍一个数（原来拍的是 300）：用户要「侧栏高度 = 最高项高度」，
/// 而所有格子已经按最高项（4 字标题）等高 ⇒ 整条横栏就该**正好一格那么高**。
/// 拍大了会读成"侧栏比内容高出一大截"。
///
/// ⚠ 与 [kSidebarCollapsedExtent]（40）之间是收起 / 展开的补间。
const double kSidebarHorizontalHeight = kSidebarHorizontalRowHeight;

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
