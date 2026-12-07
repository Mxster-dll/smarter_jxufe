import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/settings/data/window_bar_prefs_storage.dart'
    show WindowButtonsStyle, windowBarPrefsBoxName, windowButtonsOnLeft,
        windowButtonsStyleFromName;

/// 窗口标题栏（自绘三键）与托盘的几项设置 —— 用户 2026-10-09 原话：
/// 「设置里可以调关于此标题栏的两项：① 交换左侧应用 logo 与右侧三键的位置，变成
/// 左侧三键，右侧 logo；② 允许选择 win 风格三键与 mac 风格」。
///
/// 2026-11-07 追加第三项 `closeToTray`（用户拍板 ②C：**做成设置项**，默认 = 收进
/// 托盘后台继续跑；最小化不收托盘）：托盘图标本身**常显**，与这个开关无关。
///
/// 读不到 / 值认不出 / Hive 不可用 → 一律保持默认（`windows` + 不交换 + 收进托盘），
/// 绝不抛异常。与主题一样在 `main()` 里**预热**：标题栏是第一帧就画的东西，异步读盘
/// 会让它先按默认值画一次再跳一下。
class WindowBarPrefsStore extends HivePrefsStore {
  WindowBarPrefsStore({Future<bool> Function(bool)? applyCloseToTray})
    : _applyCloseToTray = applyCloseToTray,
      super(windowBarPrefsBoxName, openBox: _openPrefsBox);

  final Future<bool> Function(bool)? _applyCloseToTray;
  Future<bool> _traySync = Future.value(false);
  bool? _confirmedCloseToTray;

  // Standalone widgets/tests can still use Hive without a running app kernel.
  static Future<Box<String>> _openPrefsBox() =>
      AppKernel.current?.openWindowBarPrefsBox() ??
      Hive.openBox<String>(windowBarPrefsBoxName);

  WindowButtonsStyle _style = WindowButtonsStyle.windows;
  bool _swapSides = false;
  bool _closeToTray = true;

  /// 三键风格（默认 Windows —— 这是 Windows 桌面应用）。
  WindowButtonsStyle get style => _style;

  /// 是否交换：默认 false（Windows 惯例：logo 在左、三键在右）。
  bool get swapSides => _swapSides;

  /// 点 ✕ 是否收进系统托盘（默认 **true**）。
  ///
  /// 用户 2026-11-07 选的是「做成设置项」，默认值按推荐取「收进托盘」：桌面客户端
  /// 的常态是关掉窗口仍要收通知（学习通推送 / 通知与预警都靠它），✕ 直接杀进程会
  /// 让那些后台检查静默停掉，用户还以为开着。要彻底退出有两条明路：托盘右键菜单的
  /// 「退出」，或把这个开关关掉。
  bool get closeToTray => _closeToTray;

  /// 最终位置：三键在不在左边。
  bool get buttonsOnLeft =>
      windowButtonsOnLeft(style: _style, swapSides: _swapSides);

  /// 从 box 重读（首载与外部写入共用）；值没变就不通知。
  @override
  void readPrefs(String? Function(String key) get) {
    final next = readWindowBarPrefs(get, fallbackStyle: _style);
    if (next.style == _style &&
        next.swapSides == _swapSides &&
        next.closeToTray == _closeToTray) {
      return;
    }
    _style = next.style;
    _swapSides = next.swapSides;
    final closeBehaviorChanged = _closeToTray != next.closeToTray;
    _closeToTray = next.closeToTray;
    if (closeBehaviorChanged) unawaited(syncCloseToTray(_closeToTray));
    notifyListeners();
  }

  /// 改三键风格。
  Future<void> saveStyle(WindowButtonsStyle next) async {
    await ensureLoaded();
    if (next == _style) return;
    _style = next;
    notifyListeners();
    await writePref(windowButtonsStyleKey, next.name);
  }

  /// 改「交换 logo / 三键位置」。
  Future<void> saveSwapSides(bool next) async {
    await ensureLoaded();
    if (next == _swapSides) return;
    _swapSides = next;
    notifyListeners();
    await writePref(windowSwapSidesKey, next.toString());
  }

  /// 改「点 ✕ 收进托盘」。
  ///
  Future<void> saveCloseToTray(bool next) async {
    await ensureLoaded();
    final applied = syncCloseToTray(next);
    if (next == _closeToTray) {
      await applied;
      return;
    }
    _closeToTray = next;
    notifyListeners();
    await writePref(windowCloseToTrayKey, next.toString());
    await applied;
  }

  /// Synchronize the runner at startup and after preference changes. The live
  /// settings host also awaits this before acknowledging a CLI write.
  Future<bool> syncCloseToTray(bool enabled) {
    final apply = _applyCloseToTray;
    if (apply == null) return Future.value(false);
    return _traySync = _traySync.then((_) async {
      if (_confirmedCloseToTray == enabled) return true;
      _confirmedCloseToTray = null;
      try {
        if (!await apply(enabled)) return false;
      } catch (_) {
        return false;
      }
      _confirmedCloseToTray = enabled;
      return true;
    });
  }
}

/// 设置页里三键风格的标题（唯一出处）。
String windowButtonsStyleLabel(WindowButtonsStyle style) => switch (style) {
  WindowButtonsStyle.windows => 'Windows 风格',
  WindowButtonsStyle.mac => 'macOS 风格',
};

/// 设置页里三键风格的说明（唯一出处）。
String windowButtonsStyleDescription(WindowButtonsStyle style) =>
    switch (style) {
      WindowButtonsStyle.windows => '右上角三个矩形按钮，悬停高亮、关闭键变红',
      WindowButtonsStyle.mac => '三个圆形指示灯（红 / 黄 / 绿），默认排在左边',
    };

/// 窗口标题栏偏好 provider；`main()` 已预热，这里再调是幂等的。
final windowBarPrefsProvider = ChangeNotifierProvider<WindowBarPrefsStore>((
  ref,
) {
  final store = WindowBarPrefsStore();
  unawaited(store.ensureLoaded());
  return store;
});
