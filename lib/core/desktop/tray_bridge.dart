import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 桌面**系统托盘**的唯一 Dart 入口（Windows）。
///
/// 通道 `smarter_jxufe/tray`，原生实现 = `windows/runner/tray_icon.cpp`；口径与
/// 拍板记录见 `docs/agents/57-系统托盘.md`。
///
/// 用户 2026-11-07：「我希望应用可以在系统托盘显示」+ 同日拍板：
/// - 图标**常显**（应用一启动就在，与「学习通推送 / 通知与预警」两个开关解耦）；
/// - ✕ 的行为是设置项 `closeToTray`（默认 = 收进托盘后台继续跑）；
/// - 最小化**不收托盘**（保持系统正常最小化到任务栏）；
/// - 右键菜单 = 显示主窗口 / 隐藏到托盘 / 退出（菜单全在原生侧，不加一趟 Dart）；
/// - 单击 / 双击图标只是「还原并置前」；跳页由**点气泡**触发。
///
/// ⚠ 为什么不再有「托盘图标租约」（2026-10-11 的 `acquire` / `release`）：
/// 那套记账解决的是「两个功能抢同一个临时图标，谁先关谁把对方的气泡掐掉」。图标
/// 常显之后这个问题消失了 —— 图标不归任何功能所有，气泡只是「尽力而为」的投递。
/// 顺带也去掉了老代码里那趟「没建过图标也可能发 `configure(enabled:false)`」的
/// 平台往返：它在 widget 测试的假异步区里会留下一个永不取消的 5 秒定时器，收尾时
/// 被判 `A Timer is still pending`（2026-10-16 实测）。现在**开关通知不会碰托盘通道
/// 一下** —— 图标本来就在。
///
/// 非 Windows 平台一律静默降级成空值（与 `HomeWidgetBridge` 同口径）。
class DesktopTrayBridge {
  DesktopTrayBridge._();

  static const MethodChannel channel = MethodChannel('smarter_jxufe/tray');

  static const Duration _timeout = Duration(seconds: 5);

  static bool get isSupported => !kIsWeb && Platform.isWindows;

  /// 与标题栏关闭或托盘「退出」走同一条原生路径。
  /// A null reply leaves the outcome unknown after dispatch.
  static Future<bool?> requestWindowClose({
    required bool quit,
    required String responsePath,
  }) async {
    if (!isSupported) return null;
    try {
      final queued = await channel
          .invokeMethod<bool>(quit ? 'quit' : 'closeWindow', {
            'responsePath': responsePath,
          })
          .timeout(_timeout);
      if (queued != true) debugPrint('[tray] Windows 未接受关闭请求');
      return queued;
    } catch (e) {
      debugPrint('[tray] 关闭请求未确认: $e');
      return null;
    }
  }

  /// 把「✕ 是否收进托盘」告诉原生。返回是否确认应用了请求值。
  ///
  /// 原生默认也是 `true`（收进托盘），所以这条调用失败不影响默认行为 ——
  /// 只是把用户的选择带过去。
  static Future<bool> setCloseToTray({required bool enabled}) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('setCloseToTray', {'enabled': enabled})
          .timeout(_timeout);
      // 原生返回生效后的值，false 也是有效确认（关闭收托盘）。
      return ok == enabled;
    } catch (e) {
      debugPrint('[tray] 关闭行为同步失败: $e');
      return false;
    }
  }

  /// 弹一条托盘气泡（Win10/11 上系统渲染成通知横幅并留在通知中心）。
  ///
  /// [route] = 点气泡之后跳哪一页（`HomeWidgetLauncher.openRoute` 那套路由 id）；
  /// 留空 = 只把窗口拉到前台。返回 false 表示系统没接受这条气泡（托盘被策略挡住 /
  /// 资源管理器没在跑），调用方据此**不要**写「已提醒 N 条」。
  static Future<bool> notify({
    required String title,
    required String body,
    String? route,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('notify', {
            'title': title,
            'body': body,
            if (route != null && route.isNotEmpty) 'route': route,
          })
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[tray] 气泡发送失败: $e');
      return false;
    }
  }

  /// 注册「用户点了气泡」的回调：宿主在 `main.dart` 里接到路由表上。
  ///
  /// ⚠ 只是「点气泡」——点托盘图标本身不再触发任何 Dart 动作（窗口由原生拉起来）。
  static void installBalloonClickHandler(Future<void> Function(String route) onTap) {
    if (!isSupported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'balloonClicked') return null;
      final args = call.arguments;
      final route = args is Map ? args['route'] : null;
      if (route is String && route.isNotEmpty) {
        await onTap(route);
      }
      return null;
    });
  }
}
