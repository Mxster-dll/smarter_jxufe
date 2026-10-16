/// 自定义背景的持久化（Hive `appBackgroundPrefs` 单 box、三个 key）。
///
/// 照 `home_layout_prefs.dart` / `theme_prefs.dart` 那一套：`Box<String>` +
/// `ChangeNotifier` + [BoxReloadWatcher]（外部写入 —— 云同步恢复 —— 也要反映到界面）。
/// **不用 `FutureProvider`**：那中间有异步空窗，铺了背景的用户下次启动会先闪一帧纯色。
///
/// ⚠ **`_load` / `_readFromBox` 里不许写盘**（只读）：本仓 Hive + 假异步测试环境下，
/// 只要 `_load()` 里出现一次 `box.put`/`box.delete`，每个建 store 的用例都会被挂到超时
/// （§44.1.10 实测整份文件从 1 秒变成逐例 12~30 秒超时）。改默认值就只改常量，别迁移。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/storage/box_reload_watcher.dart';
import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/glass.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';

/// 存储 box 名（与 `themePrefs` / `homePrefs` 等分开）。
const String appBackgroundPrefsBoxName = 'appBackgroundPrefs';

/// 全应用背景图的路径（**本机绝对路径**；缺省 = 不铺）。
const String backgroundAppImageKey = 'backgroundAppImage';

/// 开屏背景图的路径（缺省 = 跟随应用背景）。
const String backgroundSplashImageKey = 'backgroundSplashImage';

/// 遮罩不透明度的覆盖值（两位小数文本；缺省 = 跟随亮度默认档）。
const String backgroundOverlayAlphaKey = 'backgroundOverlayAlpha';

/// 背景图**自身的模糊强度**（整数文本 σ；缺省 `0` = 关）。
///
/// 用户 2026-10-11 追加：「背景图本身可以设置毛玻璃效果」。
/// 口径与夹取在 `lib/design/glass.dart`。
const String backgroundBlurKey = 'backgroundBlur';

/// 自定义背景偏好存储（内存缓存 + Hive 落盘；落盘尽力而为）。
class AppBackgroundStore extends ChangeNotifier with BoxReloadWatcher {
  BackgroundPrefs _prefs = BackgroundPrefs.none;
  Box<String>? _box;
  Future<void>? _loading;

  /// 三项偏好。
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
      _prefs.overlayAlphaFor(brightness);

  /// 开屏那一张的落点（三个状态的唯一判据，见 `splashBackgroundPlan`）。
  SplashBackgroundPlan get splashPlan => splashBackgroundPlan(_prefs);

  /// 首次读取落盘值（幂等：并发调用共用同一个 Future）。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final box = await Hive.openBox<String>(appBackgroundPrefsBoxName);
      _box = box;
      bindBoxReload(box, _readFromBox);
      _readFromBox(box);
    } catch (_) {
      // 存档不可用 / 损坏：保持默认（不铺背景），绝不抛异常。
    }
  }

  /// 从 box 重读（首载与外部写入共用）；三项都没变就不通知。
  ///
  /// ⚠ **这里不许写盘**（只读）：它同时是 box 监听器的回调，写盘会把监听器再叫起来。
  void _readFromBox(Box<String> box) {
    final next = BackgroundPrefs(
      appImagePath: parseBackgroundImagePath(box.get(backgroundAppImageKey)),
      splashImagePath: parseBackgroundImagePath(
        box.get(backgroundSplashImageKey),
      ),
      overlayAlpha: parseBackgroundOverlayAlpha(
        box.get(backgroundOverlayAlphaKey),
      ),
      // 认不出 / 没写过 → 0（关）。
      blur: parseGlassBlur(box.get(backgroundBlurKey)) ?? kBackgroundBlurDefault,
    );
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
    await _write(backgroundAppImageKey, next);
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
    await _write(backgroundSplashImageKey, next);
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
    await _write(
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
    await _write(backgroundBlurKey, formatGlassBlur(next));
  }

  /// 落盘一个 key（`value == null` = 删掉这个 key；失败 → 仅本次会话生效）。
  Future<void> _write(String key, String? value) async {
    final box = _box;
    if (box == null) return;
    try {
      if (value == null) {
        await box.delete(key);
      } else {
        await box.put(key, value);
      }
    } catch (_) {
      // 落盘失败不影响本次会话内的显示。
    }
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
