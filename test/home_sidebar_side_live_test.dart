// **侧栏四向的装配守卫**（用户 2026-10-11：
// 「我现在选了在下方显示，怎么窗口里什么都没有了」）。
//
// ## 那次"什么都没有"的真因（一条因果链，两个条件同时满足才会炸）
//
//   ① 横置时 `_footerCell` 被直接放进 `Row`，**没包 `Flexible`** ——
//      `Row` 给**非 flex 子级**的约束是**无界宽**；
//   ② 而 `_footerCell` 里是 `crossAxisAlignment: stretch` 的 `Column`。
//
// 合起来 → `BoxConstraints forces an infinite width` 断言 → **整页什么都不画**
// （侧栏、内容、卡片全没了，只剩空白窗口）。
//
// ## ⚠ 为什么这条是**源码守卫**而不是 widget 用例
//
// 我先写了一条"pump 真实 `HomeScreen` 量侧栏矩形"的 widget 用例，它**确实抓到了**
// 那个 bug（修之前侧栏整个找不到、修之后 `Rect(9,9,1271,309)` + 内容逐字竖排）。
// 但它**在 HEAD 上也红** —— 因为 `HomeScreen` 的装配根会带出并行会话那条
// `A WindowTitleBarActions was used after being disposed`
// （`core/window/window_title_bar_actions.dart:90`，在 warm-up 帧就抛，
// 与侧栏四向无关）。那条噪音盖住了我们真正关心的信号。
//
// 所以这里退回**源码判据**：它同样能钉住"`Row` 里的非 flex 子级"这个真正的坑，
// 而且**不受任何人渲染色散的干扰**。等那条 dispose 报错修掉之后，
// 可以再把"真机几何"那半条加回来（见 `test/home_pane_switch_live_test.dart`
// 的同类写法）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('★ 横置侧栏：主排轴 `Row` 里的每一格都必须**有界**（`Expanded` 或定宽）', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');

    // ① 「主排轴」那一处：滚动区用 `Expanded`，固定区用**定宽** `SizedBox`
    //    （2026-10-11 三次踩坑之后的最终形状）：
    //    - 直接放进去 → `Row` 给非 flex 子级**无界宽** → 无限宽断言；
    //    - `Flexible`（fit loose）→ 外层要算内在宽，而固定区里是 `stretch`
    //      的 `Column`，内在宽无解 → 同样那句断言；
    //    - `Expanded` → 强行占掉半条横幅（用户报的「固定区显示不对」）。
    expect(
      src,
      contains('Expanded(child: _scrollCell(context, scheme))'),
      reason: '★ 横置时滚动区那一格用 `Expanded`（吃掉剩余宽）',
    );
    // ⚠⚠ **固定区那一格改为"按内容自适应"**（2026-10-11 · 用户：
    // 「我感觉固定区还是很宽，为什么不能适应宽度」）：
    // 不再有 `horizontalFooterWidth` 这个"预先算好的总宽"常量 ——
    // 总宽由每格自己量出来（`computeHorizontalWidth`）+ `MainAxisSize.min` 决定，
    // 外面只负责"贴右"（`Align(centerRight)`）。
    // ⚠ 反例：一旦退回"外层预先定宽"，算错就是 `RenderFlex overflowed` 并挤出栏外
    // （实测 `overflowed by 39 pixels`）。
    expect(
      src,
      contains('computeHorizontalWidth(context)'),
      reason: '★ 固定区每格的宽要**按内容量**（`computeHorizontalWidth`），别回到常量估算',
    );
    expect(
      src,
      isNot(contains('horizontalFooterWidth')),
      reason: '★ 不许再有"预先算好的固定区总宽" —— 那正是"不能适应宽度"的来源',
    );
  });

  test('★ 横置侧栏：滚轮要自己接到横轴上', () {
    // 用户 2026-10-11：「我希望横过来时仍能响应鼠标滚动」。
    //
    // ⚠ `ListView` 的滚轮**只认自己的主排轴** —— 横置列表对垂直滚轮完全没有反应
    // （滚轮给的是 `dy`，列表要的是 `dx`）。所以必须自己接。
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    expect(
      src,
      contains('onPointerSignal:'),
      reason: '★ 横置要自己处理滚轮信号（框架不会替横置列表把 dy 转成 dx）',
    );
    expect(
      src,
      contains('controller: _scrollController,'),
      reason: '★ 要挂自己持的 `ScrollController` —— 三条"现取 position"的路都失败过'
          '（`Scrollable.maybeOf` 取到 null、`Builder` 里也 null、'
          '`NotificationListener` 是鸡生蛋），见该字段的注释',
    );
    expect(
      src,
      contains('if (event is! PointerScrollEvent) return;'),
      reason: '★ 只认滚动信号（别把 hover / 点击也吃进来）',
    );
    // ⚠ 竖置那一支必须**原样**用裸 `ListView`：它本来就认滚轮，包一层反而多事。
    expect(
      src,
      contains('if (!horizontal) return list;'),
      reason: '★ 竖置分支要原样返回 `ListView`（不许也被 `Listener` 包住）',
    );
    // 滚轮方向：向下（dy > 0）= 内容往右，与竖置"向下滚 = 内容往上"同一套直觉。
    expect(
      src,
      contains('final delta = event.scrollDelta.dy;'),
      reason: '★ 取的是 `dy`（鼠标滚轮只有 dy；横置要把它当横轴增量用）',
    );
  });

  test('★ 横置竖排：文字容量只能有**一个**出处（否则必定截字）', () {
    // 用户 2026-10-11：「各功能的文本都显示不全」+「折叠时，固定区也有 ui 报错」。
    //
    // 两个 bug 同一个根：竖排的容量 = 行 × 列，而**三处各推一套**——
    // `computeHorizontalWidth`（按固定区那 140 高）、`_VerticalLabel`（按自己收到的高，
    // 它看不到上方图标占掉的像素）、`_iconAndLabel`（又一份约束）。
    // 对不上的后果：外层说放得下、内层却截了字（`数据一览` → `数/据…`），
    // 或者内层以为还有地方、画出来 `RenderFlex overflowed`。
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    expect(
      src,
      contains('({int rows, int cols}) _horizontalCapacity(int charCount)'),
      reason: '★ 容量要有一个**文件级**的唯一实现（三种调用点共用）',
    );
    expect(
      src,
      contains('_horizontalCapacity(glyphs.length)'),
      reason: '★ `computeHorizontalWidth`（算格宽）必须用它',
    );
    expect(
      src,
      contains('rows: fitRows,'),
      reason: '★ 目录行那支必须把容量**传进去**（`_VerticalLabel` 自己推的那套看不到图标）；'
          '`fitRows` = 容量行数与"这一格实际放得下几行"取小（收起态只画图标那条兜底）',
    );
    expect(
      src,
      contains('rows: _horizontalCapacity('),
      reason: '★ 固定区那支同样要传',
    );
    // ⚠ `_VerticalLabel` 不许只按自己的高推 —— 那正是"内层看到 57 高、判 2 行"的来源。
    expect(
      src,
      contains('this.rows ??'),
      reason: '★ 容量优先取调用方给的，拿不到才退回"按自己的约束推"',
    );
  });

  test('★ 横置：图标必须**钉在同一个 y 上**（成一条直线）', () {
    // 用户 2026-10-11：「图标对齐（成一条直线）」→ 又说「没有做到顶端对齐」。
    //
    // 走过两版错解，都写进注释了：
    // - `center`（整块居中）：2 字条目的"图标 + 文字"比 4 字的矮 40，居中就把图标
    //   抬高 20 → 实测图标顶 `[22,22,42,22,22,42]`（参差）；
    // - `start`（整块贴顶）：内容高随字数变，只是把参差换个方向。
    //
    // 正解 = 图标"钉住"：上面垫一个**固定高度**的占位（与文字行数无关），文字跟在下面。
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    expect(
      src,
      contains('const double _hIconTopInset = 12;'),
      reason: '★ 图标上方的固定留白（钉住图标的那个占位）',
    );
    expect(
      src,
      contains('const SizedBox(height: _hIconTopInset),'),
      reason: '★ 目录行与固定区**都要**垫它，两者的图标才会落在同一条线上',
    );
    // ⚠ `Column` 必须是默认的 `max` + `start`：`min` 会让整块贴底，占位顶不上去
    // （实测图标顶 29 而不是 18）。所以这一支**不许**出现 `mainAxisSize: min`。
    expect(
      src,
      contains('mainAxisAlignment: MainAxisAlignment.start,'),
      reason: '★ 从格子顶端往下排，占位才有意义',
    );
  });

  test('★ 横置固定区：两格**并排**（一行两列）、线要竖、格要收到内容高', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    // ⚠ 用户 2026-10-11：「固定区现在怎么还是一列两行，横着时，应该改为一行两列」——
    // 横置时本栏自己就是"一行格"，固定区那几格当然也要**并排**（`Row`）。
    expect(
      src,
      contains('// ⚠⚠ 横置时**整个容器换轴**'),
      reason: '★ 横置分支必须是 `Row`（并排），不是继续用竖置那个 `Column`',
    );
    expect(
      src,
      contains('key: i == 0 ? _aiAnchor : _settingsAnchor,'),
      reason: '★ 两格仍要各自套测量锚点（高亮框要能飞到它们身上）',
    );
    // ⚠ 高度：外层 `Row` 是 `stretch`，这一格会被拉成整格那么高（实测 `38x300`）——
    // 必须在横向版那一行里夹一个高，且**高要够放 3 行竖排字**
    // （用户 2026-10-11：「展开后文本显示不全」—— 118 时只够 2 行，「AI 助手」被截成「AI …」）。
    expect(
      src,
      contains('height: horizontal ? HomeSidebar.horizontalFooterCellHeight : null,'),
      reason: '★ 横置时胶囊的高要夹住（不然被拉满整条横幅，实测 38x300）',
    );
    // ⚠ **贴右**：`MainAxisAlignment.end` 把整块推到这一行的右端，
    // 外面再靠 `Align(centerRight)` 贴到窗口边（用户：「右侧固定区右侧还有大量的空间」）。
    expect(
      src,
      contains('mainAxisAlignment: MainAxisAlignment.end,'),
      reason: '★ 横置固定区要贴右',
    );
    // ⚠ 那一行必须 `MainAxisSize.min`：宽度由**每格量出来的内容宽**决定，
    // 不能再要求"外层先算好总宽"（那条路实测 `overflowed by 39 pixels`）。
    expect(
      src,
      contains('mainAxisSize: MainAxisSize.min,\n        textDirection: footer.textDirection,'),
      reason: '★ 横置那一行要 `min` —— 总宽由内容决定，外层不再预先定宽',
    );
    expect(
      src,
      contains('Align(alignment: Alignment.centerRight, child: cell),'),
      reason: '★ 外层只负责"贴右"，不许再包一层定宽 `SizedBox`',
    );
  });

  test('★ 列表行不许用 `Center` 包（会给子级无界宽）', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    // 横置时整条列表被包成一行；包它的是 `Align(heightFactor: 1)` ——
    // **不是** `Center`（后者传无界宽，里面那排 `Expanded` 会炸）。
    expect(
      src,
      contains('heightFactor: 1'),
      reason: '★ 列表行的居中要用 `Align(heightFactor: 1)`（宽度约束原样传下去）',
    );
    expect(
      src.contains('Center(\n                      child: Row(children: _listChildren'),
      isFalse,
      reason: '★ 不许退回 `Center(child: Row(...))` —— 那正是那句无限宽断言的来源',
    );
  });
}
