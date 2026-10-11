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
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/design/bottom_nav_destinations.dart';

/// 偏好 box 名。
const String bottomNavPrefsBoxName = 'bottomNavPrefs';

/// 中心条目 key（存 JSON 数组字符串）。
const String bottomNavItemsKey = 'items';

/// 两颗圆钮 key（JSON 对象 `{"left": id|null, "right": id|null}`）。
const String bottomNavSidesKey = 'sides';

/// 底栏配置（不可变值对象）。
@immutable
class BottomNavConfig {
  const BottomNavConfig({
    required this.items,
    this.left,
    this.right,
  });

  /// 中心导航条里的 id（有序，最多 [kBottomNavMaxItems] 条）。
  final List<String> items;

  /// 左侧圆钮的 id（null = 不显示）。
  final String? left;

  /// 右侧圆钮的 id（null = 不显示）。
  final String? right;

  /// 用户 2026-10-11 指定的默认：中间 主页 / 成绩 / 智慧江财，左 AI 助手、右 设置。
  static BottomNavConfig get defaults => BottomNavConfig(
    items: List<String>.unmodifiable(kBottomNavDefaultItems),
    left: kBottomNavDefaultSide(BottomNavSide.left),
    right: kBottomNavDefaultSide(BottomNavSide.right),
  );

  BottomNavConfig copyWith({
    List<String>? items,
    Object? left = _unset,
    Object? right = _unset,
  }) => BottomNavConfig(
    items: items ?? this.items,
    left: left == _unset ? this.left : left as String?,
    right: right == _unset ? this.right : right as String?,
  );

  static const Object _unset = Object();

  /// 容错解析：缺字段 / 类型不对 / id 已下线一律退回默认或丢掉那一条，**绝不抛**。
  factory BottomNavConfig.decode(String? raw) {
    final fallback = defaults;
    if (raw == null || raw.isEmpty) return fallback;
    Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (_) {
      return fallback;
    }
    if (parsed is! Map) return fallback;
    final map = parsed;

    // 中心条目：保持落盘顺序、去掉未登记的 id、截断到上限。
    final items = <String>[];
    final rawItems = map[bottomNavItemsKey];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is! String) continue;
        if (bottomNavDestinationById(e) == null) continue;
        if (items.contains(e)) continue;
        if (items.length >= kBottomNavMaxItems) break;
        items.add(e);
      }
    } else {
      items.addAll(fallback.items);
    }

    String? side(Object? v) {
      if (v is! String) return null;
      return bottomNavDestinationById(v) == null ? null : v;
    }

    final rawSides = map[bottomNavSidesKey];
    final sides = rawSides is Map ? rawSides : const <String, Object?>{};
    return BottomNavConfig(
      items: List<String>.unmodifiable(items),
      left: sides.containsKey('left') ? side(sides['left']) : fallback.left,
      right: sides.containsKey('right') ? side(sides['right']) : fallback.right,
    );
  }

  /// 落盘用（只写 id）。
  String encode() => jsonEncode(<String, Object?>{
    bottomNavItemsKey: items,
    bottomNavSidesKey: <String, Object?>{'left': left, 'right': right},
  });

  @override
  bool operator ==(Object other) =>
      other is BottomNavConfig &&
      listEquals(other.items, items) &&
      other.left == left &&
      other.right == right;

  @override
  int get hashCode => Object.hash(Object.hashAll(items), left, right);
}

/// 底栏配置存储（落盘尽力而为：Hive 打不开也只影响本次会话的记忆）。
class BottomNavPrefsStore extends ChangeNotifier {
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

  BottomNavConfig get config => _config;

  /// 懒加载（幂等；组装根在 `runApp` 前预热一次，首帧就是用户选的那套）。
  Future<void> ensureLoaded() =>
      _loading ??= _persistenceDisabled ? Future<void>.value() : _load();

  Future<void> _load() async {
    final box = await _openBoxQuietly(skipTimeout: _persistenceDisabled);
    if (box == null) return;
    _box = box;
    _apply(box.get(bottomNavItemsKey));
  }

  /// 用整份配置覆盖（设置页改完调它）。
  Future<void> save(BottomNavConfig next) async {
    if (next == _config) return;
    _config = _clamp(next);
    notifyListeners();
    if (_persistenceDisabled && _box == null) return;
    final box =
        _box ?? await _openBoxQuietly(skipTimeout: _persistenceDisabled);
    if (box == null) return;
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

  /// 兜底一次（`save` 的入口也过它）：上限 + 去重 + 未登记的丢掉。
  BottomNavConfig _clamp(BottomNavConfig input) {
    final items = <String>[];
    for (final id in input.items) {
      if (bottomNavDestinationById(id) == null) continue;
      if (items.contains(id)) continue;
      if (items.length >= kBottomNavMaxItems) break;
      items.add(id);
    }
    String? side(String? id) =>
        id != null && bottomNavDestinationById(id) != null ? id : null;
    return BottomNavConfig(
      items: List<String>.unmodifiable(items),
      left: side(input.left),
      right: side(input.right),
    );
  }
}

/// 安静地打开偏好 box：Hive 不可用（未初始化，如 widget 测试）时返回 null。
///
/// ⚠ **两条防线，都是实测踩出来的**（2026-10-11）：
/// 1. **不能直接 `await Hive.openBox`**：没有 `Hive.init` 时它不是抛异常，而是返回一条
///    **永不完成**的 future（`hive_impl.dart:_openBox` → `_manager.open(name, null, …)`
///    挂住）→ 调用方（乃至整个测试）挂到超时。所以先同步探 `isBoxOpen`，再用
///    `.timeout` 兜一层「初始化到一半」的情形。
/// 2. 失败路径会留下一条**无人监听**的 future → zone 级未处理异常（widget 测试直接判红），
///    故整体包在 `runZonedGuarded` 里（与 `tsgxs_prefs.dart` 同因同法）。
///
/// [skipTimeout] = 不加那层 5 秒超时（**只给「已经 `Hive.init` 过」的测试用**）。
///
/// ⚠ 那层超时的代价：它会给那条 future 挂一个真定时器，在**假异步**的 widget 测试
/// 里若 Hive 没 `init` 就会变成 **Pending timer** → `testWidgets` 收尾判红。
/// 所以测试侧一律走 [BottomNavPrefsStore.disablePersistence]（连 Hive 都不碰）。
Future<Box<String>?> _openBoxQuietly({bool skipTimeout = false}) async {
  Box<String>? box;
  // ⚠ 超时裹**整块**，不要写成 `Hive.openBox(...).timeout(...)`：后者会给那条
  // future 挂一个定时器，实测在 widget 测试里会被 `testWidgets` 收尾的
  // 「Pending timers」检查抓住判红。
  Future<void> body() async {
    if (Hive.isBoxOpen(bottomNavPrefsBoxName)) {
      box = Hive.box<String>(bottomNavPrefsBoxName);
      return;
    }
    box = await Hive.openBox<String>(bottomNavPrefsBoxName);
  }

  try {
    await runZonedGuarded<Future<void>>(
      () => skipTimeout
          ? body()
          : body().timeout(const Duration(seconds: 5)),
      (_, _) {
        // 吞掉上面那条副作用异常；结果由 box 是否为 null 表达。
      },
    );
  } catch (_) {
    return null;
  }
  return box;
}

/// 底栏配置控制器（设置页写入、底栏读取）。
///
/// **非 autoDispose**：底栏挂在 `MaterialApp.builder` 上，页面来回切不该把配置读丢。
final bottomNavPrefsProvider = ChangeNotifierProvider<BottomNavPrefsStore>((ref) {
  final store = BottomNavPrefsStore();
  unawaited(store.ensureLoaded());
  return store;
});
