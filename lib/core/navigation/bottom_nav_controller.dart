/// 移动端底部导航栏的**激活状态**（高亮哪一项）记账。
///
/// 2026-10-11 立。底栏挂在 `MaterialApp.builder` 上（**在 Navigator 之上**，与
/// `lib/design/window_title_bar.dart` 同一层）—— 于是它既 `Navigator.of(context)` 找
/// 不到路由，也拿不到「现在在哪一页」。所以高亮**不由底栏自己推**，而是：
///
/// 1. 页面（或页面外壳）用一个 `BottomNavClaim`（`bottom_nav_claim.dart`）声明「我在这一页」；
/// 2. 本控制器按**路由压栈顺序**取最上面那条声明 = 当前高亮；
/// 3. 栈变化由 [BottomNavRouteObserver] 喂进来。
///
/// 三个好处：
/// - 底栏**不需要认识任何页面**（与 `service_nav.dart` 同一条纪律：core 不 import feature）；
/// - `push` / `pop` / 面板换页 / 路由历史前进后退，高亮自动跟着走（不用各处手动同步）；
/// - 「没声明过的页面」（课程详情这类二级页）**不夺取高亮**——它没有底栏对应的条目，
///   亮着上一格比全灭更不迷惑人；真到了没有任何声明的那一页，退回「最近一次声明」，
///   仍然不会全灭。
///
/// ⚠ 本文件**只认「槽位」这个字符串**（`null` = 中心导航条 / `'left'` / `'right'`），
/// 不 import `lib/design/bottom_nav_destinations.dart`：core 层的记账不需要知道
/// 「左侧圆钮」这个业务概念叫什么。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/bottom_nav_theme.dart' show BottomNavMaterial;

/// 一次「我在这一项上」的声明。
///
/// [owner] 传路由对象（`ModalRoute.of(context)`）—— 用它是为了定位与清理：
/// 一条路由 pop 掉时，它留下的声明要能一起撤掉。测试里给一个自造的 `Object()` 即可。
class BottomNavClaimEntry {
  const BottomNavClaimEntry({
    required this.owner,
    required this.id,
    this.slot,
    this.isRoot = false,
  });

  /// 声明的发起者（真实调用点 = 路由对象）。
  final Object owner;

  /// 命中的条目 id（null = 这一格没有对应条目，只用于占位）。
  final String? id;

  /// 命中的圆钮槽位（`null` = 中心导航条；`'left'` / `'right'` = 那一颗圆钮）。
  final String? slot;

  /// 这条声明是不是挂在**根路由**（`route.isFirst`）上的 —— 即「用户此刻就在首页」。
  ///
  /// 用途：底栏的「点已选中的格子 = 空操作」必须按它判，**不能**用 `activeId`：
  /// `activeId` 会回落到「最近一次声明」，在别的页面上仍可能等于 `'home'`（见 [_last]），
  /// 于是点「主页」会被误判成「已经在这一格上」而**被吞掉**（实测就是这么坏的）。
  final bool isRoot;

  @override
  String toString() =>
      'BottomNavClaim(${slot ?? 'center'}:${id ?? '—'}${isRoot ? ' root' : ''})';
}

/// 激活状态变更通知。
///
/// ⚠ 必须让**底栏自己**监听它才能重建 —— 底栏是 `MaterialApp.builder` 的子树、
/// 页面在它**下面**，页面里的 `setState` 不会让底栏重建。
class BottomNavController extends ChangeNotifier {
  /// 路由压栈顺序（表尾 = 最上面那一页）。key = [BottomNavClaimEntry.owner]。
  final Map<Object, BottomNavClaimEntry> _claims =
      <Object, BottomNavClaimEntry>{};
  final List<Object> _stack = <Object>[];

  /// 底栏此刻该不该显示（窄屏 + 主页不是侧栏布局）。由底栏在 build 里同步进来。
  bool _visible = false;

  /// 底栏此刻遮住内容多少高度（0 = 不显示）。页面据此给内容留白。
  double _bottomInset = 0;

  /// **材质覆盖**：某些页面上毛玻璃根本做不出来，需要底栏换一种画法。
  ///
  /// 唯一用途（2026-10-11 立 · 用户报「智慧江财内嵌网页底部看起来是黑的」）：
  /// **平台视图（platform view）之上 `BackdropFilter` 拿不到背景像素** ——
  /// WebView2 / Android WebView 这类原生视图不在 Flutter 的光栅管线里，
  /// 模糊取样取到的是空 → 那一层渲染成**黑**，再叠上我们那层 `.66` 的深色底就是「底部发黑」。
  /// 页面（`InAppWebScreen`）在 WebView 存活期间把 [materialOverride] 设成
  /// [BottomNavMaterial.solid]，底栏就改用**不透明底 + 不做模糊**。
  ///
  /// ⚠ 用**计数**而不是布尔：同一时刻可能有多层（内嵌页里再开一个内嵌页）。
  BottomNavMaterial? _materialOverride;

  BottomNavMaterial? get materialOverride => _materialOverride;

  /// 压入 / 弹出一次材质覆盖（成对调用；`BottomNavMaterialScope` 负责配对）。
  void pushMaterialOverride(BottomNavMaterial material) {
    if (_materialOverride == material) return;
    _materialOverride = material;
    _notify();
  }

  void popMaterialOverride() {
    if (_materialOverride == null) return;
    _materialOverride = null;
    _notify();
  }

  /// 最近一次**有内容**的声明（栈里没有可用声明时退回它，避免高亮突然全灭）。
  BottomNavClaimEntry? _last;

  /// 底栏刚刚点的是哪颗圆钮（`'left'` / `'right'`，null = 中心条）。
  ///
  /// 用途：点圆钮进的页面（AI 助手这类）**中心条没有对应格子**，页面声明时要把
  /// 「我是从哪颗圆钮进来的」一起报上来 —— 于是那颗圆钮亮、中心条不亮。
  /// 页面用 [takeOriginSlot] 取一次就清（一次性，不会串到下一页）。
  String? _originSlot;

  bool get visible => _visible;

  /// 底栏遮住内容的高度（0 = 不显示 / 不遮）。页面用它给滚动内容留底部空白，
  /// 免得最后一行被胶囊盖住。
  double get bottomInset => _bottomInset;

  /// 底栏同步「我遮住了多少高度」（0 = 隐藏；由 `BottomNavHost` 在 build 里调）。
  void setBottomInset(double value) {
    if (_bottomInset == value) return;
    _bottomInset = value;
    notifyListeners();
  }

  /// 点圆钮之后、目标页声明之前，底栏自己先记的槽位。
  void setOriginSlot(String? slot) => _originSlot = slot;

  /// 取走并清空 [setOriginSlot] 记下的槽位（页面声明时调一次）。
  String? takeOriginSlot() {
    final slot = _originSlot;
    _originSlot = null;
    return slot;
  }

  /// 当前高亮那一项（null = 没有条目该亮）。
  String? get activeId => _active.claim?.id;

  /// 当前高亮是不是由某颗圆钮上的页面声明的（是则**中心条不点亮任何一格**）。
  String? get activeSlot => _active.claim?.slot;

  /// ⚠ `_last` 是**最近一次有内容的声明**，页面被 push 走之后它仍然指着上一页 ——
  /// 于是 `activeId` 会「谎报」成原点那一格的 id（实测：在「智慧江财」上时它还是 `home`）。
  ///
  /// [onRoot] 就是用来分辨这一点的：**栈里只有一条**（`didPush` 记的第一条 = 根路由）
  /// 才说明「用户此刻就在首页」。
  ///
  /// ⚠ 判据必须是「栈里只有一条」，**不是**「命中的声明位于 `_stack[0]`」：
  /// 根路由**永远**在栈底并持有 'home' 声明，只看下标的话在第 3 层页面上也会算出
  /// 「onRoot」→ 点「主页」恒被吞（实测踩了第二遍）。人一离开根路由，`_stack.length`
  /// 就 ≥ 2 了 —— 无论上面那条有没有声明。
  ({BottomNavClaimEntry? claim, bool onRoot}) get _active {
    // ⚠ 栈还空着（观察者还没喂第一发 `didPush`，例如刚启动的那一帧）→ 也算「在根路由上」：
    // 那正是「应用还停在首屏」的语义，而按「栈里只有一条」判会算成 false → 点「主页」会被
    // 误当成「要回主页」再去推一个首页（实测踩过）。
    final noStack = _stack.isEmpty;
    for (var i = _stack.length - 1; i >= 0; i--) {
      final claim = _claims[_stack[i]];
      if (claim != null) {
        return (claim: claim, onRoot: (i == 0 && _stack.length == 1) || noStack);
      }
    }
    return (claim: _last, onRoot: noStack);
  }

  /// 当前高亮所在的那条路由是不是**根路由**（首页）。
  ///
  /// 底栏的「点已选中的格子 = 空操作」按它判 —— 只看 `activeId` 会把
  /// 「在某个没有声明的二级页上，而 `_last` 恰好是首页」误判成「已经在首页」，
  /// 于是点「主页」**整个被吞掉**（实测踩过）。守卫 = `test/bottom_nav_test.dart`
  /// 的「没有声明的二级页上：点主页仍然回得去」。
  bool get activeIsRoot => _active.onRoot;

  /// 底栏同步自己的可见性（底栏在 build 里调；值没变什么都不做）。
  void setVisible(bool value) {
    if (_visible == value) return;
    _visible = value;
    notifyListeners();
  }

  /// 声明一条（[BottomNavClaimEntry.id] 与 `slot` 都为空 = 撤回）。
  void claim(BottomNavClaimEntry? next) {
    final owner = next?.owner;
    if (owner == null) return;
    if (next == null || (next.id == null && next.slot == null)) {
      release(owner);
      return;
    }
    final prev = _claims[owner];
    _claims[owner] = next;
    if (!_stack.contains(owner)) _stack.add(owner);
    if (next.id != null) _last = next;
    if (prev?.id == next.id && prev?.slot == next.slot) return;
    _notify();
  }

  /// 把这一发通知推到**当前帧 / dispose 阶段之外**（微任务里）再发。
  ///
  /// ⚠⚠ 为什么必须有它（2026-10-11 实测 · **这就是用户报的「底栏按不动」的元凶**）：
  /// 页面被 pop 时 `BottomNavClaim.dispose` 会 `release()` → `notifyListeners()`，
  /// 而 Riverpod 的守卫把「在 widget 生命周期里改 provider」判为非法（这里正是 `dispose`）：
  ///
  ///     Tried to modify a provider while the widget tree was building.
  ///
  /// 它**不是**一条无害的日志 —— 异常在 pop 途中抛出会打断当帧的构建 / 手势收尾，
  /// 表现就是「点了底栏没反应」。widget 测试照不出来（测试时序更宽松），
  /// 只有真机日志能看到。验收判据 = 真机日志里 `Tried to modify` **必须为 0**。
  bool _deferNotify = false;

  void _notify() {
    // 延后模式里合并进同一发（调用方负责补发）。
    if (_deferNotify) return;
    notifyListeners();
  }

  /// 在 [action] 执行期间压住通知，结束后补发一发（排在当前同步调用栈之后）。
  ///
  /// 用在「`dispose` 这类 Riverpod 明令禁止改 provider 的阶段」。
  void _withDeferredNotify(void Function() action) {
    final wasDeferring = _deferNotify;
    _deferNotify = true;
    try {
      action();
    } finally {
      _deferNotify = wasDeferring;
      if (!wasDeferring) {
        scheduleMicrotask(() {
          if (hasListeners) notifyListeners();
        });
      }
    }
  }

  /// 撤回某一条路由留下的声明（**可以安全地在 `dispose` 里调用**）。
  void release(Object owner) {
    // 没必要为「什么都没撤回」白排一发微任务。
    if (!_claims.containsKey(owner) && !_stack.contains(owner)) {
      if (_last?.owner == owner) _last = null;
      return;
    }
    _withDeferredNotify(() {
      final removed = _claims.remove(owner);
      _stack.remove(owner);
      if (_last?.owner == owner) _last = null;
      if (removed != null) _notify();
    });
  }

  /// 路由被 push。
  void didPush(Object route) {
    if (!_stack.contains(route)) _stack.add(route);
    // 新页面还没声明 → 不通知（`claim` 会通知）。
  }

  /// 路由被 pop（它自己的声明一并撤掉，高亮回到下面那一页）。
  void didPop(Object route) {
    final removed = _claims.remove(route);
    _stack.remove(route);
    if (removed == null) return;
    _notify();
  }

  /// 路由被 replace（换了一页，位置不变）。
  void didReplace(Object? oldRoute, Object? newRoute) {
    if (oldRoute == null) return;
    final had = _claims.remove(oldRoute);
    final index = _stack.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute != null) {
        _stack[index] = newRoute;
      } else {
        _stack.removeAt(index);
      }
    }
    if (had != null) _notify();
  }

  /// 清空（测试用）。
  @visibleForTesting
  void reset() {
    _claims.clear();
    _stack.clear();
    _last = null;
    _visible = false;
  }

  /// 栈快照（测试断言用）。
  @visibleForTesting
  List<Object> get stack => List<Object>.unmodifiable(_stack);
}

/// 全局单例（**非 autoDispose**：底栏跨页面常驻）。
final bottomNavControllerProvider = ChangeNotifierProvider<BottomNavController>(
  (ref) => BottomNavController(),
);

/// 把路由事件喂给 [bottomNavControllerProvider] —— 挂在 `MaterialApp.navigatorObservers`。
///
/// ⚠ 取 controller 用的是**组装根的 `ref`**（`main.dart` 里传进来），
/// 这样它不随任何页面的生命周期变化；也**不能**在这里 `ref.watch` ——
/// observer 是 `MaterialApp` 的构造参数，watch 会让整棵 app 跟着底栏重建。
class BottomNavRouteObserver extends NavigatorObserver {
  BottomNavRouteObserver(this._read);

  /// 唯一的实例（见 [forRoot] 的注释：`MaterialApp` 被重建会再造一个 observer，
  /// 多出来的 observer 会重复喂事件）。
  static BottomNavRouteObserver? _instance;

  /// 组装根用：拿到那**唯一**一个实例（首次调用时用 [ref] 造）。
  ///
  /// `main.dart` 的 `SmarterJxUFE.build` 每次都会跑，所以这里必须幂等 ——
  /// 直接 `BottomNavRouteObserver(() => …)` 会让每帧多一个 observer。
  ///
  /// ⚠ 参数类型是 `WidgetRef`（不是 `Ref`）：Riverpod 3 里两者是**并列**的接口，
  /// `WidgetRef` 并不实现 `Ref`；组装根手里只有前者。
  static BottomNavRouteObserver forRoot(WidgetRef ref) =>
      _instance ??= BottomNavRouteObserver(
        () => ref.read(bottomNavControllerProvider),
      );

  /// 清掉单例（**只给测试用**）。
  @visibleForTesting
  static void resetInstanceForTest() => _instance = null;

  final BottomNavController Function() _read;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _read().didPush(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _read().didPop(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _read().didReplace(oldRoute, newRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _read().didPop(route);
}
