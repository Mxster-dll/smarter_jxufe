/// `BottomNavClaim` —— 页面告诉底栏「我在这一格上」（高亮的唯一来源）。
///
/// 2026-10-11 立。背景与记账口径见 `lib/core/navigation/bottom_nav_controller.dart`：
/// 底栏挂在 `MaterialApp.builder`（Navigator 之上），拿不到路由，所以高亮由**页面自己
/// 声明**，底栏只管按路由栈取最上面那条。
///
/// 用法（放在服务页的 `Scaffold.body` 里，或套住整个 `Scaffold`）：
/// ```dart
/// BottomNavClaim(id: 'grades', child: Scaffold(...))
/// ```
/// - [id]   = 中心导航条里的那一格（`null` = 本页没有对应条目，不点亮）；
/// - [slot] = `'left'` / `'right'`：本页是从某颗圆钮进来的（那时中心条不点亮）。
///
/// ⚠ 它必须位于**页面的路由之内**（`ModalRoute.of(context)` 要拿得到自己那条路由）——
/// 所以别把它挂在 `MaterialApp.builder` 上，那是所有路由的**外面**。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_controller.dart';
import 'package:smarter_jxufe/design/bottom_nav_theme.dart' show BottomNavMaterial;
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart'
    show appRouteObserver;

/// 把 controller 递到子树（由 `BottomNavHost` 在自己的 child 外面套一层）。
///
/// ⚠ **刻意用朴素 `InheritedWidget` 而不是 `InheritedNotifier`**（实测踩过）：
/// `InheritedNotifier` 会在 controller 每次 `notifyListeners()` 时把**整棵子树**
/// （含页面）标脏，而声明件正是在**页面 build 期间**调 `claim()` 的 →
/// 立刻得到 `setState() or markNeedsBuild() called during build`（祖先在子之后建）。
/// 这里只把 controller **递下去**，重建谁由各处自己 `watch` 决定：
/// 底栏 watch `bottomNavControllerProvider`，页面只是 `readOnce` 一次拿引用。
class BottomNavScope extends InheritedWidget {
  const BottomNavScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final BottomNavController controller;

  /// 最近的 controller（没有则 null —— 单测里没套宿主时静默退化）。
  static BottomNavController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<BottomNavScope>()
      ?.controller;

  /// **只读一次、不登记依赖**（在 `initState` 里用；框架不允许 initState 登记依赖）。
  static BottomNavController? readOnce(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BottomNavScope>()?.controller;

  @override
  bool updateShouldNotify(BottomNavScope oldWidget) =>
      !identical(oldWidget.controller, controller);
}

/// 「我在这一格上」的声明（见文件头）。
class BottomNavClaim extends StatefulWidget {
  const BottomNavClaim({
    super.key,
    required this.child,
    this.id,
    this.slot,
    this.consumeOriginSlot = true,
  });

  final Widget child;

  /// 中心导航条里的条目 id（如 `'grades'`）。
  final String? id;

  /// 圆钮槽位（`'left'` / `'right'`）。给了它，中心条就不点亮。
  ///
  /// ⚠ 与 [consumeOriginSlot] 的区别：
  /// - 写死 `slot` = 「**我永远是这一格**」（AI 页走底栏左圆钮时就是这样，从别处进来也传它）；
  /// - [consumeOriginSlot] = 「**谁点我谁算**」——从底栏圆钮进来才点亮，从别处进来不亮。
  final String? slot;

  /// 认领「我是从哪颗圆钮点进来的」那一次性的记录（见
  /// [BottomNavController.takeOriginSlot]）。
  ///
  /// ⚠ 默认 **true** —— 这是**原本就有**的语义（页面建好时取一次「我是从哪颗圆钮进来的」），
  /// 组③的守卫 `originSlot：点圆钮进的页面报 slot` 钉着它，别把默认改掉。
  /// 只有像 AI 页那样**已经写死 `slot`** 的才该关掉（否则会把一次性的来源白白吃掉，
  /// 后面真正认领的那一页就拿不到了）。
  ///
  /// ⚠ 为什么设置页要用「认领」而不是写死 `slot: 'right'`：设置页**不是只有底栏能进** ——
  /// 首页宫格齿轮、标题栏齿轮都会打开同一页。写死会让那几条路也点亮右圆钮（错的）。
  /// 用认领：底栏点它 → `_open` 记下来源 → 本页认领 → 亮；从别处进 → 没人记 → 不亮。
  final bool consumeOriginSlot;

  @override
  State<BottomNavClaim> createState() => _BottomNavClaimState();
}

/// 让**本子树**期间底栏换一种材质（目前只有 [BottomNavMaterial.solid] 一种用法）。
///
/// ⚠ 为什么要有这个件（2026-10-11 立 · 用户报「智慧江财内嵌网页底部看起来是黑的」）：
/// 平台视图（WebView2 / Android WebView）**不在 Flutter 的光栅管线里**，
/// `BackdropFilter` 取样取到的是空 → 那一层渲染成**黑**，
/// 再叠上底栏那层半透明深色就是「底部发黑」。把 α 调高只能让黑得没那么明显，
/// **必须把模糊整个撤掉** —— 所以这里是一个**模式**，不是一个色值。
///
/// ⚠ 用 `StatefulWidget` 成对 push / pop（`initState` / `dispose`），**不要**让调用方手写配对：
/// 忘了 pop 会让底栏在整条会话里退不回毛玻璃，而那种 bug 很难发现（底栏只是「不好看」）。
class BottomNavMaterialScope extends StatefulWidget {
  const BottomNavMaterialScope({
    super.key,
    required this.material,
    required this.child,
  });

  final BottomNavMaterial material;
  final Widget child;

  @override
  State<BottomNavMaterialScope> createState() => _BottomNavMaterialScopeState();
}

class _BottomNavMaterialScopeState extends State<BottomNavMaterialScope> {
  BottomNavController? _controller;

  @override
  void initState() {
    super.initState();
    // ⚠ 不能在 initState 里直接改 provider —— 那正是 §47.7.2 踩了四轮的那条守卫
    //（「Tried to modify a provider while the widget tree was building」）。
    // 这里只**读一次** controller 引用，真正的写入排到 mount 之后（post-frame + 微任务）。
    _controller = BottomNavScope.readOnce(context);
    final controller = _controller;
    if (controller != null) {
      _schedule(() => controller.pushMaterialOverride(widget.material));
    }
  }

  @override
  void dispose() {
    // ⚠ dispose 里**也不能同步**改 provider（同一道守卫；异常会打断当帧，
    // 表现为「点了没反应」）。所以同样推迟，那时组件已卸载、controller 还活着。
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      scheduleMicrotask(controller.popMaterialOverride);
    }
    super.dispose();
  }

  /// `addPostFrameCallback` + 微任务两道 —— 与 `_BottomNavClaimState._publishAfterFrame`
  /// 同一套路（前者仍跑在 `BuildOwner.buildScope` 之内，Riverpod 那时还没复位守卫）。
  void _schedule(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(action);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _BottomNavClaimState extends State<BottomNavClaim> with RouteAware {
  BottomNavController? _controller;
  ModalRoute<dynamic>? _route;

  /// 页面建好时**取一次**「我是从哪颗圆钮进来的」（见 `BottomNavController.takeOriginSlot`）。
  ///
  /// 取在 `initState` 而不是 `build`：一旦在 build 里取，任何一次重建都会把后面的
  /// 声明改成「没有来源」，圆钮的高亮会在中途掉。
  String? _origin;

  /// 撤回声明时的 owner（拿不到路由就退回本 State，保证「报过的一定撤得掉」）。
  Object get _owner => _route ?? this;

  /// `didChangeDependencies` 执行期间为 true —— 那时**任何**同步声明都丢掉
  /// （包括 `RouteObserver.subscribe` 同步回调来的 `didPush`），见那里的注释。
  bool _deferring = false;

  @override
  void initState() {
    super.initState();
    if (widget.consumeOriginSlot) _origin = _readOrigin();
  }

  /// 从最近的 [BottomNavScope] 取 controller（在 `initState` 里用 [BottomNavScope.readOnce]：
  /// `initState` 阶段还不该登记 InheritedWidget 依赖，但读一次值是可以的）。
  BottomNavController? get _scopeController =>
      BottomNavScope.readOnce(context);

  String? _readOrigin() {
    final slot = _scopeController?.takeOriginSlot();
    return slot;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = BottomNavScope.maybeOf(context);
    final route = ModalRoute.of(context);
    if (controller == null || route == null) return;
    // ⚠⚠ 本方法体内**一发声明都不许同步报**（2026-10-11 实测踩了四轮）：
    //
    // `RouteObserver.subscribe()` 内部会**同步**把当前路由的 `didPush` 回调给刚注册的
    // observer（`routes.dart` 的 `RouteObserver.subscribe` 直接 `routeAware.didPush()`），
    // 而这一刻本 widget 正处在 `didChangeDependencies`（页面 mount 期间、在 build 里）。
    // 于是 `didPush → _republish → controller.claim()` 就在 build 里改了 Riverpod provider：
    //
    //     Tried to modify a provider while the widget tree was building.
    //
    // 后果不是「高亮慢一拍」，而是**整条底栏不画**（异常打断了那一帧的构建）。
    // 四轮踩坑：① 只在分支末尾 defer → subscribe 那发同步回调照样报；② 换顺序不够；
    // ③ 「依赖再次变化」的早退分支也得 defer；④ **光 defer 不够** —— subscribe 同步回调的
    // `didPush` 走的是直接 `_publish`。所以这里立一道闸门：mount 期间**任何**同步声明都
    // 直接丢掉（本方法已经排了一发延时重报，不会漏）。
    _deferring = true;
    try {
      if (identical(controller, _controller) && identical(route, _route)) {
        // 依赖再次变化（MediaQuery 之类）：也要走延时路径。
        return;
      }
      // 换路由（或换 controller）：把旧的撤掉再重新订阅。
      _controller?.release(_owner);
      appRouteObserver.unsubscribe(this);
      _controller = controller;
      _route = route;
      appRouteObserver.subscribe(this, route);
    } finally {
      _deferring = false;
    }
    _publishAfterFrame();
  }

  /// 本帧画完之后补报一次（值没变时 `claim` 自己会跳过通知）。
  ///
  /// ⚠ 两道：`addPostFrameCallback` 之后还要一个微任务 —— 前者仍跑在
  /// `BuildOwner.buildScope` 之内（Riverpod 的 `_debugCanModifyProviders` 那时还没复位，
  /// 照样拦）；微任务排在本次 build 作用域**之后**，才是安全的。
  void _publishAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted) return;
        _republish();
      });
    });
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _controller?.release(_owner);
    super.dispose();
  }

  void _publish(BottomNavController controller, ModalRoute<dynamic> route) {
    // mount 期间（`didChangeDependencies` 里）**一律不报**：那时改 Riverpod provider 会抛
    // `Tried to modify a provider while the widget tree was building`，
    // 而 `RouteObserver.subscribe` 会同步回调 `didPush` 摸到这里（见 `didChangeDependencies`）。
    if (_deferring) return;
    controller.claim(
      BottomNavClaimEntry(
        owner: route,
        id: widget.id,
        // 显式给的 slot 优先；否则用「从哪颗圆钮点进来」那一次性的记录。
        slot: widget.slot ?? _origin,
        // 「我此刻就在根路由上」——底栏的「点已选中的格子 = 空操作」按它判（见字段注释）。
        isRoot: route.isFirst,
      ),
    );
  }

  /// 重新声明（`didChangeDependencies` 的同一份逻辑，供 `RouteAware` 复用）。
  void _republish() {
    final controller = _controller;
    final route = _route;
    if (controller == null || route == null) return;
    _publish(controller, route);
  }

  // `RouteAware`：本页被 push / 回到本页时重报一次；本页被 pop 时撤掉。
  @override
  void didPush() => _republish();

  @override
  void didPopNext() => _republish();

  @override
  void didPop() => _controller?.release(_owner);

  @override
  void didPushNext() {}

  @override
  Widget build(BuildContext context) => widget.child;
}
