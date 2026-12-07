/// 移动端底部导航栏的配置（中心条目 + 左右两颗圆钮）—— 落 Hive `bottomNavPrefs`。
///
/// 2026-10-11 立（用户：「然后每一项都可以设置，但是加起来至多 6 项，左右圆钮无项时，
/// 隐藏不显示」）。与校历 / 校区 / 入馆教育偏好同构：Hive `Box<String>` 单 key +
/// `ChangeNotifier` + `ChangeNotifierProvider` —— 设置页一改，底栏下一帧即生效
/// （不用 `FutureProvider`：异步空窗会让底栏先按默认值画一次再跳）。
///
/// **落盘的只有 id**（不落 label / 图标）：改名、换图标不会让用户已选的配置失效。
/// 未登记的 id（条目被删）在读盘时直接丢掉 —— 旧数据永远不会让底栏崩。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/box_reload_watcher.dart';
import 'package:smarter_jxufe/core/storage/open_string_box_quietly.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs_storage.dart';

const Duration _boxOpenTimeout = Duration(seconds: 5);

/// 底栏配置存储（落盘尽力而为：Hive 打不开也只影响本次会话的记忆）。
class BottomNavPrefsStore extends ChangeNotifier with BoxReloadWatcher {
  /// [skipPersistence] = 完全不碰 Hive（**只给测试用**）。
  ///
  /// 为什么要这个开关：纯 `test()`（非 `testWidgets`）跑在**假异步** zone 里，
  /// 定时器不推进，而 Hive 在没有 `Hive.init` 时 `openBox` 返回的是**永不完成**的
  /// future → 连 `.timeout()` 都不会触发，用例直接挂到 30s 超时（实测踩过）。
  BottomNavPrefsStore({bool skipPersistence = false})
    : _persistenceDisabled = skipPersistence || disablePersistence;

  /// **全局关掉落盘**（只给测试用：`setUp` 里置 true）。
  ///
  /// ⚠ 为什么需要「全局」这一档：`bottomNavPrefsProvider` 一被读到就会
  /// `ensureLoaded()` → `Hive.openBox`。**只要 Hive 还没 `init`**，那条兜底
  /// `.timeout(5s)` 就会在假异步 zone 里留下一个 **Pending timer**，而
  /// `testWidgets` 收尾会因此判红 —— 失败信息指向的是**完全不相干的用例**
  /// （实测一次全量跑连累 `widget_test.dart` / `settings_calendar_section_test.dart`
  /// 等 8 例，报的全是「Pending timers」）。置 true 之后一个 Hive 调用都不发、
  /// 一个定时器都不挂。
  /// 需要落盘行为的用例（本文件的偏好解析那组）自己 `Hive.init` 并把它置回 false。
  static bool disablePersistence = false;

  final bool _persistenceDisabled;

  BottomNavConfig _config = BottomNavConfig.defaults;
  Box<String>? _box;
  Future<void>? _loading;
  bool _disposed = false;

  BottomNavConfig get config => _config;

  /// 懒加载（幂等；组装根在 `runApp` 前预热一次，首帧就是用户选的那套）。
  Future<void> ensureLoaded() =>
      _loading ??= _persistenceDisabled ? Future<void>.value() : _load();

  Future<void> _load() async {
    final box = await openStringBoxQuietly(
      bottomNavPrefsBoxName,
      timeout: _boxOpenTimeout,
      openBox: AppKernel.instance.openBottomNavPrefsBox,
    );
    if (box == null || _disposed) return;
    _box = box;
    bindBoxReload(box, _readFromBox, key: bottomNavItemsKey);
    _readFromBox(box);
  }

  void _readFromBox(Box<String> box) => _apply(box.get(bottomNavItemsKey));

  /// 用整份配置覆盖（设置页改完调它）。
  Future<void> save(BottomNavConfig next) async {
    if (next == _config) return;
    _config = next.normalized();
    notifyListeners();
    if (_persistenceDisabled) return;
    final box = _box ?? await openStringBoxQuietly(
      bottomNavPrefsBoxName,
      timeout: _boxOpenTimeout,
      openBox: AppKernel.instance.openBottomNavPrefsBox,
    );
    if (box == null || _disposed) return;
    _box = box;
    try {
      await box.put(bottomNavItemsKey, _config.encode());
    } catch (_) {
      // 落盘失败仅本次生效。
    }
  }

  /// 设置中心条目（超过上限直接截断）。
  Future<void> saveItems(List<String> items) =>
      save(_config.copyWith(items: List<String>.unmodifiable(items)));

  /// 设置某一颗圆钮（null = 不显示）。
  Future<void> saveSide(BottomNavSide side, String? id) => save(
    side == BottomNavSide.left
        ? _config.copyWith(left: id)
        : _config.copyWith(right: id),
  );

  /// 读盘结果落到内存（值没变就不通知）。
  void _apply(String? raw) {
    final next = BottomNavConfig.decode(raw);
    if (next == _config) return;
    _config = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 底栏配置控制器（设置页写入、底栏读取）。
///
/// **非 autoDispose**：底栏挂在 `MaterialApp.builder` 上，页面来回切不该把配置读丢。
final bottomNavPrefsProvider = ChangeNotifierProvider<BottomNavPrefsStore>((ref) {
  final store = BottomNavPrefsStore();
  unawaited(store.ensureLoaded());
  return store;
});
