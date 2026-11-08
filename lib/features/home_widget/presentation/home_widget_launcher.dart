import 'package:flutter/material.dart';

import 'package:smarter_jxufe/core/navigation/navigator_key.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/volunteer_hours_screen.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_screen.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_bridge.dart';
import 'package:smarter_jxufe/features/ims/menu/domain/ims_tab.dart';
import 'package:smarter_jxufe/features/ims/splash/presentation/ims_splash_screen.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_screen.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_screen.dart';

/// 「点桌面小组件 / 点学习通通知 → 打开 App 对应页面」的路由处理。
///
/// 冷启动：原生把目标路由写进本地存储，[consumePendingRoute] 取一次并清空；
/// 热启动（App 已在后台）：原生通过通道回调 `routeChanged`，[install] 注册的
/// 处理器直接跳转（MainActivity 为 singleTop，走 onNewIntent）。
///
/// ⚠ **三个原生来源共用这一份路由表**：桌面小组件（`MetricWidgetRenderer` 写入
/// `dashboard` / `electricity` / `grades`）、学习通通知（`NoticePushBridge` 写入
/// `chaoxing`）、通知与预警（`AlertsBridge.postNotice` 写入
/// `electricity` / `netfee` / `grades` / `tice` / `volunteer` —— 映射的唯一出处是
/// `alertRouteOf`）。新增路由值必须同时改这里与对应的原生写入点，
/// 否则点了没反应（未知路由是静默 no-op，不会报错）。
class HomeWidgetLauncher {
  HomeWidgetLauncher._();

  /// 打开路由对应的页面；未知路由不做任何事。
  static Future<void> openRoute(String route) async {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    final Widget? screen = switch (route) {
      'electricity' => const ElectricityScreen(),
      'grades' => ImsSplashScreen(initialTab: ImsTab.grade),
      // 学习通通知点开 → 学习通主页（通知、作业、签到都在这一页的区块里）。
      'chaoxing' => const ChaoxingScreen(),
      // 网费预警点开 → 校园网页（余额 / 计费周期 / 充值都在那一页）。
      'netfee' => const NetFeeScreen(),
      // 体测预警点开 → 体测页（总评 / 各学年 / 估分都在那一页）。
      'tice' => const TiceScreen(),
      // 志愿时长预警点开 → 志愿活动时长统计页。
      'volunteer' => const VolunteerHoursScreen(),
      // 仪表盘小组件点开就是首页（冷启动本来就落在首页，热启动只需把 App 唤到前台）。
      'dashboard' => null,
      _ => null,
    };
    if (screen == null) return;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  /// 冷启动时消费一次待处理路由（无则什么都不做）。
  static Future<void> consumePendingRoute() async {
    final route = await HomeWidgetBridge.consumeLaunchRoute();
    if (route == null || route.isEmpty) return;
    await openRoute(route);
  }

  /// 注册原生回调：App 已在运行时被小组件唤起 → 立即跳转。
  static void install() => HomeWidgetBridge.installRouteHandler(openRoute);
}
