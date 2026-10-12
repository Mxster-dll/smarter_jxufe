/// 侧栏**开合状态**的共享层（2026-10-11 立 · 手机端抽屉那一轮）。
///
/// ## ⚠ 为什么必须提到共享层
///
/// 用户 2026-10-11：「手机端的展开/收起按钮放到**导航栏**里」+「左右位置时显示为**抽屉**」。
/// 而在手机上，**按钮在顶栏、被开合的那个侧栏在首页的内容层** —— 两处不在同一棵子树里：
/// - 顶栏由 `home_screen` 的 `Scaffold.appBar` 画（窄屏 `paneAppBar` 的排布）；
/// - 侧栏/抽屉在 `Scaffold.body` 里。
///
/// 若状态还留在 `_HomeScreenState` 里，顶栏那枚按钮**根本改不动**它。
/// 所以把"用户手动表态"这一位挪到这里，两处 `watch` 同一份。
///
/// ## 语义（与改造前**逐值一致**，只是搬了家）
///
/// `_manual == null` → **跟随自动**（宽度窄于 `homeSidebarAutoCollapseWidth` 900
/// 且设置页开关为开 → 收起）；`true` / `false` = 用户点过按钮的表态，压过自动。
/// 实际是否收起 = `_manual ?? auto`（推导仍在 `home_screen` 里，因为"自动"那半依赖
/// 当前宽度与设置页开关，是本 State 的既有职责）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 侧栏开合状态。
///
/// ⚠ 用 `ChangeNotifier` + `ChangeNotifierProvider`（不是 `StateProvider`）：
/// 与全仓偏好 store 同一套路（`my_campus_prefs` / `home_layout_prefs` / `bottom_nav_prefs`），
/// 且将来若要落盘（记住用户上次的收起态）只在这一个文件里加，调用点一行都不用改。
class SidebarVisibilityController extends ChangeNotifier {
  /// `null` = 跟随自动；`true` = 用户要收起；`false` = 用户要展开。
  bool? _manual;

  /// 用户手动表态的那一位（`null` = 没表过态）。
  bool? get manual => _manual;

  /// 按"当下实际状态"翻转（[currentlyCollapsed] 由调用方算好传进来）。
  ///
  /// ⚠ **必须传当下实际值**，不能让本件自己算：外面捕获的旧值会让
  /// "点展开后再也收不起来"（这是改造前就踩过一次的老坑，注释在 `home_screen` 的
  /// `_buildSidebarToggle` 里）。
  void toggle({required bool currentlyCollapsed}) {
    final next = !currentlyCollapsed;
    if (_manual == next) return;
    _manual = next;
    notifyListeners();
  }

  /// 直接设成"收起 / 展开"（点抽屉遮罩收起时用 —— 那不是"翻转"而是明确的收起）。
  void setCollapsed(bool collapsed) {
    if (_manual == collapsed) return;
    _manual = collapsed;
    notifyListeners();
  }

  /// 回到"跟随自动"（测试与"重置偏好"用）。
  void followAuto() {
    if (_manual == null) return;
    _manual = null;
    notifyListeners();
  }
}

/// 全局唯一实例（`main.dart` 不必注册：Riverpod 按需创建）。
final sidebarVisibilityProvider =
    ChangeNotifierProvider<SidebarVisibilityController>(
      (ref) => SidebarVisibilityController(),
    );
