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
    expect(
      src,
      contains('width: HomeSidebar.horizontalFooterWidth'),
      reason: '★ 横置时固定区那一格必须**定宽** —— 无界/`Flexible`/`Expanded` 三种都会出问题',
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

  test('★ 横置固定区：两格**并排**（一行两列）、线要竖、格要收到内容高', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    expect(
      src,
      contains('horizontalFooterWidth'),
      reason: '★ 固定区的宽走常量（= 两格 + 缝），别写魔法数字',
    );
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
    // ⚠ 每格必须**显式定宽**：外层给的是"整块"的宽，不定宽时每格按内容取宽，
    // 竖排文字拿不到稳定的宽（实测只拿到 38 = 左右内边距，文字被裁）。
    expect(
      src,
      contains('width: HomeSidebar.horizontalFooterCellWidth,'),
      reason: '★ 横置时每一格要显式定宽',
    );
    // ⚠ 那一行**不能是 `MainAxisSize.min`**：`min` 会让它按子级自然宽排，
    // 外面给的宽传不下去（探针实测 `row w=Infinity`），文字按自然宽铺、被裁，
    // 整块也贴不到窗口右边（用户：「右侧固定区右侧还有大量的空间」）。
    expect(
      src,
      contains('mainAxisAlignment: MainAxisAlignment.end,'),
      reason: '★ 横置固定区要占满并贴右',
    );
    expect(
      src.contains('mainAxisSize: MainAxisSize.min,\n        textDirection: footer.textDirection,'),
      isFalse,
      reason: '★ 横置那一行不许退回 `MainAxisSize.min`',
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
