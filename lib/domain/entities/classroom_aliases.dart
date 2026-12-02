/// 教室别名表 —— 「同一间教室的不同名字」的**登记表**（2026-10-11 第二轮立）。
///
/// ## 它解决什么
///
/// 同一间教室在三个来源里名字不一样（`蛟三教3101` / `蛟三教3101[40][一般教室]` /
/// 报表描述块），仓库现有口径是 `classroomInfoNamed` 的**两级回落**（归一化全等 →
/// 互相包含）。回落是「现场猜」，猜不中就返回 null；本表是**「用户登一次就记住」**：
/// 猜不中的那一次由用户确认，之后永远命中，**不再猜**。
///
/// 先例 = `competition_award/domain/award_coefficient.dart` 的 `AwardCoefficientTable`
/// （`{entries, factorFor, entryFor, affects, upsert, remove}`）与
/// `recommendation/domain/bonus_catalog.dart` 的 `BonusCatalog` —— 都是
/// **「纯数据 + 纯逻辑的领域表」**，本件照同一套路。
///
/// ## 口径（改动前先读）
///
/// - **主键 = 归一键 `matchKey`，不是教室码**。教室码**可空**（用户 2026-10-11 拍板
///   「占用不进实体」，于是从学生课表来的教室天然没有码）。用 `code` 当主键会让
///   「课表里的那间教室」根本查不进表。三来源都有名字 → 都有归一键。
/// - **表里存实体快照**（用户 2026-10-11 拍板「连实体一起记」）：记住之后**离线**也
///   显示得出容量 / 类型 / 教室码。
/// - ⚠ **快照只是兜底**：有活的教室清单时**以活的为准**（教务改了容量不能被旧快照骗）。
///   `resolve` 只负责答「是哪一间」，不负责答「现在容量多少」。
/// - **不自动猜**：本表只装「用户确认过」的对照。自动的两级回落照旧在
///   `classroomInfoNamed` 里，两者**分工不重叠**。
/// - 归一化后为空的键一律**拒绝写入**（空白名 / 只有 `[码]` 前缀的名字进不来），
///   否则 `''` 会成为所有人的别名，把所有教室认成同一间。
library;

import 'classroom.dart';

/// 一条别名记录：把 [aliasKey] 认到实体 [room] 上。
///
/// [source] 只用于界面说明「这条是谁给的」（如 `用户登记` / `课表`），
/// **不参与匹配**。
class ClassroomAlias {
  /// 别名（**已归一化**的键，即 [ClassroomInfo.matchKey] 的形状）。
  final String aliasKey;

  /// 该别名指向的教室（实体快照）。
  final ClassroomInfo room;

  /// 来源标记（界面用，不参与匹配）；空串 = 未标。
  final String source;

  const ClassroomAlias({
    required this.aliasKey,
    required this.room,
    this.source = '',
  });

  Map<String, dynamic> toJson() => {
    'aliasKey': aliasKey,
    'room': {
      'code': room.code,
      'name': room.name,
      'capacity': room.capacity,
      'kind': room.kind,
    },
    'source': source,
  };

  /// 容错解析（§3：损坏 / 缺字段一律容错，绝不让旧数据导致崩溃）。
  ///
  /// 别名键为空、或教室名为空 → 返回 `null`（由调用方跳过）。
  static ClassroomAlias? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final aliasKey = raw['aliasKey'];
    if (aliasKey is! String || aliasKey.isEmpty) return null;
    final roomRaw = raw['room'];
    if (roomRaw is! Map) return null;
    final name = roomRaw['name'];
    if (name is! String || name.isEmpty) return null;
    num? numOf(Object? v) => v is num ? v : null;
    return ClassroomAlias(
      aliasKey: aliasKey,
      room: ClassroomInfo(
        code: roomRaw['code'] is String ? roomRaw['code'] as String : '',
        name: name,
        capacity: numOf(roomRaw['capacity'])?.toInt() ?? 0,
        kind: roomRaw['kind'] is String ? roomRaw['kind'] as String : '',
      ),
      source: raw['source'] is String ? raw['source'] as String : '',
    );
  }

  @override
  String toString() => 'ClassroomAlias($aliasKey → ${room.name})';
}

bool _sameAlias(ClassroomAlias? a, ClassroomAlias? b) =>
    identical(a, b) ||
    (a != null && b != null &&
        a.aliasKey == b.aliasKey && a.source == b.source &&
        a.room.code == b.room.code && a.room.name == b.room.name &&
        a.room.capacity == b.room.capacity && a.room.kind == b.room.kind);

typedef ClassroomAliasRegistration = ({
  ClassroomAliasTable table,
  ClassroomAliasUndo? undo,
});

/// Only the entries changed by one registration, not a snapshot of the table.
class ClassroomAliasUndo {
  final List<({ClassroomAlias? before, ClassroomAlias after})> _changes;

  ClassroomAliasUndo._(this._changes);

  List<Map<String, Object?>> toJson() => [
    for (final change in _changes)
      {'before': change.before?.toJson(), 'after': change.after.toJson()},
  ];

  static ClassroomAliasUndo? fromJson(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > 2) return null;
    ClassroomAlias? parseEntry(Object? value) {
      if (value is! Map || value['source'] is! String) return null;
      final room = value['room'];
      if (room is! Map || room['code'] is! String ||
          room['kind'] is! String || room['capacity'] is! int) {
        return null;
      }
      return ClassroomAlias.fromJson(value);
    }

    final changes = <({ClassroomAlias? before, ClassroomAlias after})>[];
    final keys = <String>{};
    for (final item in raw) {
      if (item is! Map || !item.containsKey('before')) return null;
      final before = parseEntry(item['before']);
      final after = parseEntry(item['after']);
      if (after == null ||
          !keys.add(after.aliasKey) ||
          (item['before'] != null && before?.aliasKey != after.aliasKey) ||
          _sameAlias(before, after)) {
        return null;
      }
      changes.add((before: before, after: after));
    }
    return ClassroomAliasUndo._(changes);
  }

  /// Null means at least one affected entry has changed since registration.
  /// Check all entries before reverting any, and leave other entries alone.
  ClassroomAliasTable? applyTo(ClassroomAliasTable current) {
    for (final change in _changes) {
      if (!_sameAlias(current._byKey[change.after.aliasKey], change.after)) {
        return null;
      }
    }
    final byKey = Map<String, ClassroomAlias>.of(current._byKey);
    for (final change in _changes) {
      final key = change.after.aliasKey;
      final before = change.before;
      if (before == null) {
        byKey.remove(key);
      } else {
        byKey[key] = before;
      }
    }
    return ClassroomAliasTable._(byKey);
  }
}

/// 教室别名表（**纯数据 + 纯逻辑，零 IO**）。
///
/// 落盘在 feature 侧（`public_query/data/` 的 store，Hive `Box<String>` 单 key JSON），
/// 本件只负责「记住 / 忘掉 / 查得到」。
class ClassroomAliasTable {
  /// 键 = 别名（或实体自身的归一键），值 = 该键指向的教室。
  ///
  /// `final` 字典 + 内部只在构造与 `upsert` / `remove` 时替换 —— 外部拿不到可变引用。
  final Map<String, ClassroomAlias> _byKey;

  const ClassroomAliasTable._(this._byKey);

  /// 空表。
  const ClassroomAliasTable.empty() : _byKey = const {};

  /// 由一批记录构造（**后写覆盖先写**；同键只留最后一条）。
  ///
  /// ⚠ 两条**必须都**挡：别名键为空、**或教室名为空** → 丢弃。
  /// 只挡前者会与 `fromJson` 的口径**不一致**（那边两条都挡），
  /// 于是「内存里造的表」与「从盘上读回来的表」条数不一样 —— 落盘再读回就少一条。
  factory ClassroomAliasTable(Iterable<ClassroomAlias> entries) {
    final byKey = <String, ClassroomAlias>{};
    for (final e in entries) {
      if (e.aliasKey.isEmpty || e.room.name.isEmpty) continue;
      byKey[e.aliasKey] = e;
    }
    return ClassroomAliasTable._(byKey);
  }

  /// 全部记录（**保序 = 插入序**，供界面列台账）。
  List<ClassroomAlias> get entries => List.unmodifiable(_byKey.values);

  bool get isEmpty => _byKey.isEmpty;
  bool get isNotEmpty => _byKey.isNotEmpty;
  int get length => _byKey.length;

  /// 从 JSON 列表还原（**逐条容错**：坏记录跳过，不整表报废）。
  static ClassroomAliasTable fromJson(Object? raw) {
    if (raw is! List) return const ClassroomAliasTable.empty();
    final out = <ClassroomAlias>[];
    for (final item in raw) {
      final e = ClassroomAlias.fromJson(item);
      if (e != null) out.add(e);
    }
    return ClassroomAliasTable(out);
  }

  /// 整表序列化（落盘用）。
  List<Map<String, dynamic>> toJson() => [
    for (final e in _byKey.values) e.toJson(),
  ];

  /// 把 [alias]（原始名字，**不必预先归一化**）认到 [room] 上。
  ///
  /// 同时登记两个键，这是**关键**：
  /// 1. `room.matchKey`（实体自己的名字）→ 让「拿教室去查」也能命中；
  /// 2. `alias` 的归一键 → 让「拿别名去查」命中。
  ///
  /// 归一化后为空的**一律不写**（见文件头「不自动猜」那条）。
  ClassroomAliasTable upsert({
    required ClassroomInfo room,
    required String alias,
    String source = '',
  }) {
    final byKey = Map<String, ClassroomAlias>.from(_byKey);
    final roomKey = room.matchKey;
    if (roomKey.isNotEmpty) {
      byKey[roomKey] = ClassroomAlias(
        aliasKey: roomKey,
        room: room,
        source: source,
      );
    }
    final aliasKey = normalizePublicQueryName(alias);
    if (aliasKey.isNotEmpty) {
      byKey[aliasKey] = ClassroomAlias(
        aliasKey: aliasKey,
        room: room,
        source: source,
      );
    }
    return ClassroomAliasTable._(byKey);
  }

  ClassroomAliasRegistration register({
    required ClassroomInfo room,
    required String alias,
    String source = '',
  }) {
    final next = upsert(room: room, alias: alias, source: source);
    final changes = <({ClassroomAlias? before, ClassroomAlias after})>[];
    for (final key in {room.matchKey, normalizePublicQueryName(alias)}) {
      final before = _byKey[key];
      final after = next._byKey[key];
      if (after != null && !_sameAlias(before, after)) {
        changes.add((before: before, after: after));
      }
    }
    return changes.isEmpty
        ? (table: this, undo: null)
        : (table: next, undo: ClassroomAliasUndo._(changes));
  }

  /// 忘掉一个键（[key] 原始名字，内部归一化）。
  ///
  /// ⚠ 只删这一个键 —— 同一间教室的别的别名照旧留着。
  /// 想整间删掉，用 [removeRoom]。
  ClassroomAliasTable remove(String key) {
    final k = normalizePublicQueryName(key);
    if (k.isEmpty || !_byKey.containsKey(k)) return this;
    final byKey = Map<String, ClassroomAlias>.from(_byKey)..remove(k);
    return ClassroomAliasTable._(byKey);
  }

  /// 忘掉一整间教室（它名下**所有**别名一起删）。
  ClassroomAliasTable removeRoom(ClassroomInfo room) {
    final byKey = <String, ClassroomAlias>{};
    for (final e in _byKey.values) {
      if (e.room == room) continue;
      byKey[e.aliasKey] = e;
    }
    return byKey.length == _byKey.length
        ? this
        : ClassroomAliasTable._(byKey);
  }

  /// 按名字查实体（[name] 原始名字，内部归一化）；**查不到返回 `null`**。
  ///
  /// ⚠ 这是**精确命中别名**，不做互相包含 —— 与 `ClassroomInfo ==` 同一口径
  /// （见 `classroom.dart` 的「`==` 刻意不做互相包含」那条）。
  /// 模糊的那一档归 `classroomInfoNamed`。「不猜」是刻意的：
  /// 本表一旦猜错，用户登记的对照就形同虚设。
  ClassroomInfo? resolve(String name) {
    final k = normalizePublicQueryName(name);
    if (k.isEmpty) return null;
    return _byKey[k]?.room;
  }

  @override
  String toString() => 'ClassroomAliasTable(${_byKey.length} 键)';
}
