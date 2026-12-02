import 'dart:convert';

import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';

/// 偏好 box 名。
const String bottomNavPrefsBoxName = 'bottomNavPrefs';

/// Hive key for the entire configuration JSON object.
const String bottomNavItemsKey = 'items';

/// JSON field for the two side slots.
const String bottomNavSidesKey = 'sides';

/// 底栏配置（不可变值对象）。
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
    final rawItems = map[bottomNavItemsKey];
    final rawSides = map[bottomNavSidesKey];
    final sides = rawSides is Map ? rawSides : const <String, Object?>{};
    return BottomNavConfig(
      items: rawItems is List ? _validItems(rawItems) : fallback.items,
      left: sides.containsKey('left') ? _validId(sides['left']) : fallback.left,
      right: sides.containsKey('right') ? _validId(sides['right']) : fallback.right,
    );
  }

  /// 设置页保存与旧存档读取共用条目校验，保留中心条目的落盘顺序。
  BottomNavConfig normalized() => BottomNavConfig(
    items: _validItems(items),
    left: _validId(left),
    right: _validId(right),
  );

  static List<String> _validItems(List<Object?> raw) {
    final items = <String>[];
    for (final item in raw) {
      final id = _validId(item);
      if (id == null || items.contains(id)) continue;
      items.add(id);
      if (items.length == kBottomNavMaxItems) break;
    }
    return List<String>.unmodifiable(items);
  }

  static String? _validId(Object? id) =>
      id is String && bottomNavDestinationById(id) != null ? id : null;

  /// 落盘用（只写 id）。
  Map<String, Object?> toJson() => {
    bottomNavItemsKey: items,
    bottomNavSidesKey: <String, Object?>{'left': left, 'right': right},
  };

  String encode() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      other is BottomNavConfig &&
      other.items.length == items.length &&
      Iterable<int>.generate(items.length).every((i) => items[i] == other.items[i]) &&
      other.left == left &&
      other.right == right;

  @override
  int get hashCode => Object.hash(Object.hashAll(items), left, right);
}
