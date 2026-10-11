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

  test('★ 横置侧栏：主排轴 `Row` 里的每一格都必须包 `Flexible`/`Expanded`', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');

    // ① 「主排轴」那一处：横置分支里两格都要 flex。
    expect(
      src,
      contains('Flexible(child: _scrollCell(context, scheme))'),
      reason: '★ 横置时滚动区那一格必须包 `Flexible` —— `Row` 给非 flex 子级的是'
          '**无界宽**（实测会犯 `BoxConstraints forces an infinite width`）',
    );
    expect(
      src,
      contains('Flexible(child: cell)'),
      reason: '★ 横置时固定区那一格同样要包 —— 它里面是 `stretch` 的 `Column`，'
          '不包就是那句断言的直接触发点',
    );

    // ② 竖置那一支**刻意不包**（`Column` 的交叉轴是宽、本来就有界）：
    //    钉住它别被"顺手也包一下"——那样固定区会被压成 0 高。
    expect(
      src,
      contains('Expanded(child: _scrollCell(context, scheme))'),
      reason: '竖置那一支仍用 `Expanded`（占满剩余高），别改成 `Flexible`',
    );
  });

  test('★ 固定区外层：横置 `MainAxisSize.max`、竖置 `.min`', () {
    final src = read('lib/features/home/presentation/home_sidebar.dart');
    expect(
      src,
      contains('mainAxisSize: horizontal ? MainAxisSize.max : MainAxisSize.min'),
      reason: '★ 横置的主排轴是**水平**，`min` 会让固定区那一格不肯占宽；'
          '竖置反过来要 `min`（按内容高）',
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
