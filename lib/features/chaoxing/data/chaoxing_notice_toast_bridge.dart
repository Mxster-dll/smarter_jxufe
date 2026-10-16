import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Flutter ↔ 原生的**桌面通知投递桥**（Windows：托盘图标 + 气泡通知）。
///
/// 通道 `smarter_jxufe/notice_toast`，原生实现 = `windows/runner/notice_toast.cpp`。
///
/// 为什么不用 `flutter_local_notifications` 的 Windows 实现：它的原生 `initialize()`
/// 要写注册表 `HKCU\Software\Classes\AppUserModelId\…` 再 `CoRegisterClassObject`
/// 注册本地 COM 激活器 —— 本仓实测两种失败形态：沙箱拦注册表写入时整个进程
/// `abort`（2026-10-07，§1.3），放开写入后卡死在下一步（2026-10-11 探针：
/// `init()` 永不返回、窗口永远不出现）。所以桌面走自研桥（本仓家法）。
///
/// Dart → 原生：
/// - `configure{enabled, tooltip}`：加/删托盘图标（「学习通推送」开着时存在，
///   与 Android 的常驻通知语义接近）；
/// - `notify{title, body}`：弹一条气泡（Win10/11 渲染成通知横幅并留在通知中心）。
///
/// 原生 → Dart：`clicked`（用户点了托盘图标）→ 宿主把窗口拉到前台后跳到学习通页。
///
/// 非 Windows 平台一律静默降级成空值（与 `HomeWidgetBridge` 同口径）。
class ChaoxingNoticeToastBridge {
  ChaoxingNoticeToastBridge._();

  static const MethodChannel channel = MethodChannel(
    'smarter_jxufe/notice_toast',
  );

  static const Duration _timeout = Duration(seconds: 5);

  static bool get isSupported => !kIsWeb && Platform.isWindows;

  /// 加/删托盘图标。返回**调用之后图标是否在托盘上**。
  static Future<bool> configure({
    required bool enabled,
    String tooltip = '智慧er江财 · 学习通推送已开启',
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('configure', {
            'enabled': enabled,
            'tooltip': tooltip,
          })
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[chaoxing_push] 托盘通知配置失败: $e');
      return false;
    }
  }

  /// 弹一条气泡。图标不在托盘上时原生返回 false（气泡依附于图标）。
  static Future<bool> notify({
    required String title,
    required String body,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await channel
          .invokeMethod<bool>('notify', {'title': title, 'body': body})
          .timeout(_timeout);
      return ok ?? false;
    } catch (e) {
      debugPrint('[chaoxing_push] 托盘通知发送失败: $e');
      return false;
    }
  }

  /// 注册「点了托盘图标」的回调（宿主在 `main.dart` 里接到路由上）。
  static void installClickHandler(Future<void> Function() onTap) {
    if (!isSupported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'clicked') return null;
      await onTap();
      return null;
    });
  }

  // ---------- 托盘图标的**租约**（2026-10-11 加） ----------
  //
  // 托盘图标是「有桌面通知需求」的可见指示，而**现在有两个功能要它**：
  // 学习通推送（§46）与「通知与预警」（§51）。谁都不能再直接
  // `configure(enabled: false)` —— 那会把对方的气泡一起掐掉（气泡依附于图标）。
  // 所以这里做引用计数：只有**最后一个释放者**才真的摘图标。
  //
  // ⚠ 原生侧一行不用改：`configure` 仍然是「加/删图标」那一个动作，
  // 租约是纯 Dart 的记账。

  /// 当前持有托盘图标的租约方（调试与守卫用）。
  static final Set<String> _trayOwners = <String>{};

  /// 图标**当前是否已经在托盘上**（= 记着上一次 `configure` 的结果）。
  ///
  /// ⚠⚠ 这不是优化，是**修 bug**（2026-10-16）：没有它时，[release] 在任何一次
  /// 「持有者清空」时都会去调 `configure(enabled: false)` —— 哪怕**从来没人建过图标**
  /// （开关本来就是关的 / 建图标那一步失败了）。那趟调用会 `invokeMethod(...).timeout(5s)`，
  /// 在 widget 测试的假异步区里平台通道永不返回 → 那条 5 秒定时器**永远不会被取消**，
  /// 收尾时被 `testWidgets` 抓住：
  /// `A Timer is still pending even after the widget tree was disposed`
  /// （实测栈：`_HomeWidgetSyncScopeState._syncAlerts` / `_syncChaoxingNoticePush`
  /// → 各自 runtime 的 `configure(all-off)` → `release` → `configure(false)`）。
  ///
  /// 真机上同样受益：这是白白多走的一趟平台通道 + 一次 5 秒等待。
  static bool _iconOnTray = false;

  /// 申请托盘图标（幂等）。返回**调用之后图标是否在托盘上**。
  ///
  /// [owner] 是租约方标识（`chaoxing` / `alerts`）；[tooltip] 只在真的新建图标时
  /// 有意义（后来者不会覆盖先到者的提示语）。
  static Future<bool> acquire(
    String owner, {
    String tooltip = '智慧er江财 · 通知已开启',
  }) async {
    if (!isSupported) return false;
    final first = _trayOwners.isEmpty;
    _trayOwners.add(owner);
    if (!first) return _iconOnTray; // 图标已经在托盘上，别用新的 tooltip 覆盖
    final ok = await configure(enabled: true, tooltip: tooltip);
    _iconOnTray = ok;
    return ok;
  }

  /// 释放租约；**最后一个**释放者才真的摘图标。
  static Future<void> release(String owner) async {
    if (!isSupported) return;
    _trayOwners.remove(owner);
    if (_trayOwners.isNotEmpty) return;
    // 没建过图标就没什么可摘的 —— 这一句同时挡掉「白白一趟平台通道 + 5 秒超时定时器」
    // （见 [_iconOnTray] 的注释：那是 widget 测试里 Pending timer 的来源）。
    if (!_iconOnTray) return;
    await configure(enabled: false);
    _iconOnTray = false;
  }

  /// 某个租约方是否在持有（设置页状态行用）。
  static bool holdsLease(String owner) => _trayOwners.contains(owner);

  /// 测试用：清空租约记账（静态状态会跨用例残留）。
  @visibleForTesting
  static void debugResetTrayLease() {
    _trayOwners.clear();
    _iconOnTray = false;
  }
}
