/// 移动端底部导航栏的**宿主** —— 挂在 `MaterialApp.builder` 上（在 Navigator 之上）。
///
/// 2026-10-11 立。三件事：
/// 1. **决定显不显示**（`bottomNavVisibleFor`：窄屏 + 主页不是侧栏布局）；
/// 2. 把 [BottomNavController] 经 [BottomNavScope] 递下去（页面据此声明「我在这一格」）；
/// 3. 把配置（`bottomNavPrefsProvider`）里的 id 解析成 [BottomNavBar] 要的
///    [BottomNavItem]（**未注册 / 已下线的 id 直接不画**，绝不画一个点不动的格子）。
///
/// ⚠ 为什么挂这里而不是每个页面的 `Scaffold.bottomNavigationBar`：
/// 底栏要**浮在内容之上**（毛玻璃要吃到背后的内容），而且要在**所有**页面上都在场
/// —— 挂 builder 是唯一一处「所有路由的外面」（`window_title_bar.dart` 同理）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_actions.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_controller.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/design/bottom_nav_bar.dart';
import 'package:smarter_jxufe/design/bottom_nav_destinations.dart';
import 'package:smarter_jxufe/design/bottom_nav_theme.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';

/// 底栏此刻该不该显示 —— **唯一实现在 `bottom_nav_bar.dart`**（页面要按它同步算留白）。
///
/// 判据两层（用户 2026-10-11 选了「宽窄屏门控：窄屏才出」）：
/// 1. **窗口窄于 [Breakpoints.sidebarLayout]** —— 与 `pane_chrome.dart` 判「窄屏顶栏」
///    用的是同一条线（用户 2026-10-10：「电脑端窄屏显示时，也要使用和移动端一样的
///    策略」），桌面把窗口拖窄就能看到底栏；
/// 2. **主页没有在用侧栏视图** —— 侧栏自带一整套左侧导航（含底部固定区），
///    再叠一条底部导航等于两套导航同屏。侧栏只在「桌面 + 用户选了侧栏 +
///    宽于 [homeSidebarMinWidth]」时成立，所以跨过 600 这条线时底栏与主页换形态**同时**发生。
///
/// 宿主（这里）**多一层**：它读得到 `homeLayoutStoreProvider`，所以能把
/// [homeUsesSidebar] 算准（页面那边只能保守估，见 `bottomNavReservedInset` 的注释）。
class BottomNavHost extends ConsumerWidget {
  const BottomNavHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(bottomNavControllerProvider);
    final config = ref.watch(bottomNavPrefsProvider).config;
    final layoutStore = ref.watch(homeLayoutStoreProvider);

    final media = MediaQuery.of(context);
    final desktop = bottomNavDesktopPlatform(context);
    final usesSidebar = homeUsesSidebarLayout(
      layout: layoutStore.layout,
      desktop: desktop,
      width: media.size.width,
    );
    final visible = bottomNavVisibleFor(
      desktop: desktop,
      width: media.size.width,
      homeUsesSidebar: usesSidebar,
    );

    // 同步给 controller —— ⚠ **必须 post-frame**（实测踩过）：在 build 里直接
    // `notifyListeners()` 会命中 Riverpod 的守卫
    // 「Tried to modify a provider while the widget tree was building」。
    // 值没变就什么都不做（不会每帧排队一个回调，也不会打环）。
    _syncController(
      context,
      controller,
      visible,
      visible ? bottomNavOverlapHeight(media.viewPadding.bottom) : 0,
    );

    return BottomNavScope(
      controller: controller,
      child: Stack(
        children: [
          Positioned.fill(child: child),
          if (visible)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BottomNavBar(
                centerItems: _resolve(config.items),
                leftItem: _resolveOne(config.left),
                rightItem: _resolveOne(config.right),
                activeId: controller.activeId,
                activeSlot: controller.activeSlot,
                // 页面可以要求换材质（当前只有「底栏下方是平台视图」这一种：
                // WebView 之上 `BackdropFilter` 会渲染成黑，见 `BottomNavMaterial.solid`）。
                material: controller.materialOverride ?? BottomNavMaterial.glass,
                onTap: (id) => _open(controller, id),
              ),
            ),
        ],
      ),
    );
  }

  /// 把「显不显示 / 遮住多高」补报给 controller（**post-frame**，值没变就跳过）。
  ///
  /// 为什么不能当场报：底栏的 controller 是 Riverpod provider，在 build 期间
  /// `notifyListeners()` 会被守卫拦下（"Tried to modify a provider while the widget
  /// tree was building"）。延后一帧只会让页面底部留白晚一帧生效，肉眼不可见。
  void _syncController(
    BuildContext context,
    BottomNavController controller,
    bool visible,
    double inset,
  ) {
    if (controller.visible == visible && controller.bottomInset == inset) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      controller
        ..setVisible(visible)
        ..setBottomInset(inset);
    });
  }

  /// 把配置里的 id 解析成可画的条目（未注册 / 已下线的 id 直接丢掉）。
  List<BottomNavItem> _resolve(List<String> ids) {
    final out = <BottomNavItem>[];
    for (final id in ids) {
      final item = _resolveOne(id);
      if (item != null) out.add(item);
    }
    return out;
  }

  BottomNavItem? _resolveOne(String? id) {
    if (id == null) return null;
    final destination = bottomNavDestinationById(id);
    if (destination == null) return null;
    final buildable = switch (destination.kind) {
      BottomNavKind.service => serviceScreenBuilder(id) != null,
      BottomNavKind.action => bottomNavActionBuilders[id] != null,
    };
    if (!buildable) return null;
    return BottomNavItem(
      id: id,
      label: destination.label,
      icon: destination.icon,
    );
  }

  /// 点了一条：按 [BottomNavKind] 分派，并先把「从哪颗圆钮进来的」记给页面。
  void _open(BottomNavController controller, String id) {
    final destination = bottomNavDestinationById(id);
    if (destination == null) return;
    // 已经在这一格上 → 什么都不做（与侧栏「点已选中的服务是空操作」同口径）。
    //
    // ⚠ 判据必须是 [BottomNavController.activeIsRoot]，**不能**只看 `activeId == id`：
    // `activeId` 会回落到「最近一次有内容的声明」，哪怕人已经站在别的页面上
    // （尤其是那些**没有声明**的页面：IMS 菜单 / 校历 / 课程详情…），它也可能
    // 仍然是 `'home'` → 点「主页」会被误判成「已经在这一格上」而**整个吞掉**
    // （实测踩过：成绩 → 智慧江财 → 主页，最后那一下毫无反应）。
    // 只有「声明挂在根路由上」才是真的「我就在这一格」。
    if (controller.activeIsRoot && controller.activeId == id) return;
    controller.setOriginSlot(destination.defaultSide?.name);
    if (destination.kind == BottomNavKind.action) {
      openBottomNavAction(id);
      return;
    }
    if (id == kServiceHome) {
      // 主页恒是「回根」：清栈回主页，而不是再压一层（否则点几次主页就压几层）。
      resetServiceScreenById(kServiceHome);
      return;
    }
    openServiceScreenById(id);
  }
}
