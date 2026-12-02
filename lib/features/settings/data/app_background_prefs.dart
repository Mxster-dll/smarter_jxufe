/// 自定义背景的持久化（Hive `appBackgroundPrefs` 单 box、四个 key）。
///
/// 照 `home_layout_prefs.dart` / `theme_prefs.dart` 那一套：`Box<String>` +
/// `ChangeNotifier` + [HivePrefsStore]（外部写入 —— 云同步恢复 —— 也要反映到界面）。
/// **不用 `FutureProvider`**：那中间有异步空窗，铺了背景的用户下次启动会先闪一帧纯色。
///
/// ⚠ **首载 / `readPrefs` 里不许写盘**（只读）：本仓 Hive + 假异步测试环境下，
/// 只要 `_load()` 里出现一次 `box.put`/`box.delete`，每个建 store 的用例都会被挂到超时
/// （§44.1.10 实测整份文件从 1 秒变成逐例 12~30 秒超时）。改默认值就只改常量，别迁移。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/design/glass_values.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_storage.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/settings/data/app_background_storage.dart'
    show appBackgroundPrefsBoxName, backgroundAppImageKey, backgroundBlurKey,
        backgroundOverlayAlphaKey, backgroundSplashImageKey;

/// 自定义背景偏好存储（内存缓存 + Hive 落盘；落盘尽力而为）。
class AppBackgroundStore extends HivePrefsStore {
  AppBackgroundStore() : super(appBackgroundPrefsBoxName, openBox: _openBox);

  static Future<Box<String>> _openBox() =>
      AppKernel.current?.openAppBackgroundPrefsBox() ??
      Hive.openBox<String>(appBackgroundPrefsBoxName);

  BackgroundPrefs _prefs = BackgroundPrefs.none;

  /// 四项偏好。
  BackgroundPrefs get prefs => _prefs;

  /// 全应用背景图（null = 不铺）。
  String? get appImagePath => _prefs.appImagePath;

  /// 开屏背景图（null = 跟随应用背景）。
  String? get splashImagePath => _prefs.splashImagePath;

  /// 遮罩覆盖值（null = 跟随亮度默认档）。
  double? get overlayAlpha => _prefs.overlayAlpha;

  /// 背景图模糊强度（σ；0 = 关）。
  double get blur => _prefs.blur;

  /// 铺了全应用背景图（决定主题要不要套透明页面底补丁）。
  bool get hasAppImage => _prefs.hasAppImage;

  /// 两张里至少设了一张（决定遮罩滑杆是否可用）。
  bool get hasAnyImage => _prefs.hasAnyImage;

  /// 当前亮度下**实际用**的遮罩不透明度。
  double overlayAlphaFor(Brightness brightness) =>
      _prefs.overlayAlphaFor(dark: brightness == Brightness.dark);

  /// 开屏那一张的落点（三个状态的唯一判据，见 `splashBackgroundPlan`）。
  SplashBackgroundPlan get splashPlan => splashBackgroundPlan(_prefs);

  /// 从 box 重读（首载与外部写入共用）；四项都没变就不通知。
  ///
  /// ⚠ **这里不许写盘**（只读）：它同时是 box 监听器的回调，写盘会把监听器再叫起来。
  @override
  void readPrefs(String? Function(String key) get) {
    final next = readBackgroundPrefs(get);
    if (next == _prefs) return;
    _prefs = next;
    notifyListeners();
  }

  /// 写入全应用背景图（`null` = 清除）。绝不抛异常。
  Future<void> saveAppImage(String? path) async {
    await ensureLoaded();
    final next = parseBackgroundImagePath(path);
    if (next == _prefs.appImagePath) return;
    _prefs = BackgroundPrefs(
      appImagePath: next,
      splashImagePath: _prefs.splashImagePath,
      overlayAlpha: _prefs.overlayAlpha,
      blur: _prefs.blur,
    );
    notifyListeners();
    await writePref(backgroundAppImageKey, next);
  }

  /// 写入开屏背景图（`null` = 清除 = 跟随应用背景）。绝不抛异常。
  Future<void> saveSplashImage(String? path) async {
    await ensureLoaded();
    final next = parseBackgroundImagePath(path);
    if (next == _prefs.splashImagePath) return;
    _prefs = BackgroundPrefs(
      appImagePath: _prefs.appImagePath,
      splashImagePath: next,
      overlayAlpha: _prefs.overlayAlpha,
      blur: _prefs.blur,
    );
    notifyListeners();
    await writePref(backgroundSplashImageKey, next);
  }

  /// 写入遮罩不透明度覆盖值（**`null` = 恢复默认档**）。越界一律夹回，绝不抛异常。
  Future<void> saveOverlayAlpha(double? alpha) async {
    await ensureLoaded();
    final next = alpha == null ? null : clampAppBackgroundOverlay(alpha);
    if (next == _prefs.overlayAlpha) return;
    _prefs = BackgroundPrefs(
      appImagePath: _prefs.appImagePath,
      splashImagePath: _prefs.splashImagePath,
      overlayAlpha: next,
      blur: _prefs.blur,
    );
    notifyListeners();
    await writePref(
      backgroundOverlayAlphaKey,
      next == null ? null : formatBackgroundOverlayAlpha(next),
    );
  }

  /// 写入背景图模糊强度（越界一律夹回、吸整数档）。绝不抛异常。
  Future<void> saveBlur(double sigma) async {
    await ensureLoaded();
    final next = snapGlassBlur(sigma);
    if (next == _prefs.blur) return;
    _prefs = BackgroundPrefs(
      appImagePath: _prefs.appImagePath,
      splashImagePath: _prefs.splashImagePath,
      overlayAlpha: _prefs.overlayAlpha,
      blur: next,
    );
    notifyListeners();
    await writePref(backgroundBlurKey, formatGlassBlur(next));
  }
}

/// 自定义背景偏好（改动即时通知 —— `MaterialApp` 直接 watch 它）。
///
/// 实例由本 provider 持有/释放（`ChangeNotifierProvider` 会 dispose 它）。
/// `main()` 里还会**预热一次**（首帧就要按用户的背景画，否则会先闪一帧纯色）。
final appBackgroundStoreProvider = ChangeNotifierProvider<AppBackgroundStore>((
  ref,
) {
  final store = AppBackgroundStore();
  unawaited(store.ensureLoaded());
  return store;
});
