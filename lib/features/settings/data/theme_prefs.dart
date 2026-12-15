import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/design/theme_accent.dart';
import 'package:smarter_jxufe/features/settings/data/theme_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/settings/data/theme_storage.dart'
    show themeAccentPrefsKey, themeModePrefsKey, themePrefsBoxName;

/// 外观偏好 box 名（照 `lib/features/campus_address/data/my_campus_prefs.dart` 的口径：
/// Hive `Box<String>` + `ChangeNotifier` + `ChangeNotifierProvider`）。
/// 主题强调色 key：存 `ThemeAccent.name`（2026-10-11 自定义主题色新增）。
///
/// ⚠ 与 [_prefsKey] **同 box、不同 key**：两项都是"外观"（同一个 `ChangeNotifier`
/// 驱动 `MaterialApp` 的 theme/themeMode），分成两个 box 只会多一份打开失败处理。
/// 缺省 / 认不出 → 校红（= 改造前那条唯一取值），**不做迁移写盘**（见下）。
const String _prefsKey = themeModePrefsKey;

/// 外观偏好存储（深浅模式 + **主题强调色**）。
///
/// - **默认跟随系统 + 校红**；读不到 / 存的值认不出 / Hive 不可用 → 保持默认，绝不抛异常。
/// - `ensureLoaded()` 幂等（并发共享同一次读盘），可以在 `main()` 里预热一次、
///   之后由 provider 再调一次也不会重复读盘。
/// - 用 `ChangeNotifier` 而不是 `FutureProvider`：`MaterialApp` 直接 `watch` 它，
///   切换后立即重建整棵树，中间没有「先闪一次旧值」的空窗（§3 偏好存储口径）。
/// - 混入 [HivePrefsStore]：**外部写入**（云同步「从云端恢复」）也要反映到界面 ——
///   否则恢复只改了盘、内存不动（用户 2026-09-17 报的「设置不会变」）。
class ThemeModeStore extends HivePrefsStore {
  ThemeModeStore() : super(themePrefsBoxName, openBox: _openPrefsBox);

  // Standalone widgets and tests may initialize Hive without an app kernel.
  static Future<Box<String>> _openPrefsBox() =>
      AppKernel.current?.openThemePrefsBox() ??
      Hive.openBox<String>(themePrefsBoxName);

  ThemeMode _mode = ThemeMode.system;
  ThemeAccent _accent = kThemeAccentDefault;

  /// 当前外观模式。
  ThemeMode get mode => _mode;

  /// 当前主题强调色（默认 [kThemeAccentDefault] = 校红 = 改造前的取值）。
  ThemeAccent get accent => _accent;

  /// 从 box 重读（首载与外部写入共用）；值没变就不通知。
  ///
  /// ⚠ **这里不许写盘**（只读）：它同时是 box 监听器的回调，写盘会再把监听器叫起来；
  /// 另外本仓 Hive + 假异步测试环境下，`_load` 里出现一次 `box.put` 就会把每个建 store
  /// 的用例挂到超时（§44.1.10 实测）。改默认值**只改常量**，不做迁移。
  @override
  void readPrefs(String? Function(String key) get) {
    final nextMode = ThemeMode.values.byName(storedThemeModeName(get(_prefsKey)));
    final nextAccent = ThemeAccent.values.byName(
      storedThemeAccentName(get(themeAccentPrefsKey)),
    );
    if (nextMode == _mode && nextAccent == _accent) return;
    _mode = nextMode;
    _accent = nextAccent;
    notifyListeners();
  }

  /// 写入并立即通知。落盘尽力而为（失败不影响本次切换）。
  Future<void> save(ThemeMode next) async {
    await ensureLoaded();
    if (next == _mode) return;
    _mode = next;
    notifyListeners();
    await writePref(_prefsKey, next.name);
  }

  /// 写入主题强调色（**只接受 [ThemeAccent] 里的预设档** —— 用户 2026-10-11 拍板
  /// 「不允许任意取色」，所以这里没有 `Color` 入参）。落盘尽力而为。
  Future<void> saveAccent(ThemeAccent next) async {
    await ensureLoaded();
    if (next == _accent) return;
    _accent = next;
    notifyListeners();
    await writePref(themeAccentPrefsKey, next.name);
  }
}

/// `ThemeMode.name` → 枚举；空 / 认不出 → `null`（= 保持默认「跟随系统」）。
ThemeMode? themeModeFromName(String? name) {
  if (name == null) return null;
  for (final mode in ThemeMode.values) {
    if (mode.name == name) return mode;
  }
  return null;
}

/// 设置页「外观」节三档的标题（唯一出处）。
String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => themeModeOptionLabel('system'),
  ThemeMode.light => themeModeOptionLabel('light'),
  ThemeMode.dark => themeModeOptionLabel('dark'),
};

/// 三档的说明文案（唯一出处）。
String themeModeDescription(ThemeMode mode) => switch (mode) {
  ThemeMode.system => themeModeOptionDescription('system'),
  ThemeMode.light => themeModeOptionDescription('light'),
  ThemeMode.dark => themeModeOptionDescription('dark'),
};

/// 外观模式 provider。
///
/// `main()` 里已经预热过一次（`ensureLoaded()`），这里再调是幂等的 ——
/// 于是首帧就能拿到用户选定的模式，不会先浅后深地闪一下。
final themeModeStoreProvider = ChangeNotifierProvider<ThemeModeStore>((ref) {
  final store = ThemeModeStore();
  unawaited(store.ensureLoaded());
  return store;
});
