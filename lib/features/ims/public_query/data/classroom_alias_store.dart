/// 教室别名表的持久化（Hive `classroomAliases` 单 key JSON）。
///
/// ## 为什么在 feature 侧而不是 `lib/domain/`
///
/// 实体层（`lib/domain/`）只放**纯模型 + 纯逻辑**，不许碰 IO。
/// 表本身的「记住 / 忘掉 / 查得到」在 `lib/domain/entities/classroom_aliases.dart`；
/// 落盘（Hive / box / provider）在这一层。照 `MyCampusStore` 与
/// `AwardCoefficientTable` 的两层分工。
///
/// ## 两条必须照办的纪律
///
/// 1. **加载调用的 `readPrefs()` 里绝不写盘**（§44.1.10 踩过）：迁移要在加载时写盘，
///    而 Hive + 假异步测试环境会把每个建 store 的用例挂到超时。**改默认值只改常量、
///    不许写迁移。**
/// 2. **落盘是尽力而为**：Hive 打开失败只影响持久化，不影响本次会话内的行为，
///    绝不抛异常（`MyCampusStore` 同款）。
///
/// ## 云同步
///
/// **本轮刻意不进** `kLibspSyncedPrefBoxes`（云同步白名单，见
/// `features/library_sync/data/libsp_payload.dart`）。理由：那是**用户自建数据**，
/// 条数无上限，而云同步有 ~4KB 信封预算、且明示文案要逐项列出同步了什么；
/// 别名表还带着教室快照（容量/类型），进白名单就要一并改明示与守卫台账。
/// ⇒ 已登记进 `kLibspExcludedBoxes` 并写明理由。要改成同步，改那两处白名单即可。
///
/// ⚠ 用 [ChangeNotifier] 而非 AsyncNotifier：登记之后要**立刻**反映到
/// 「找空闲教室」页（无需重新拉数据），与 `my_campus_prefs.dart` 同款。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_storage.dart';

export 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_storage.dart'
    show classroomAliasesBoxName, classroomAliasUserSource;

/// 教室别名表存储（内存缓存 + Hive 落盘）。
///
/// 复用 [HivePrefsStore] 的 box 生命周期与外部写入重载（云同步「从云端恢复」、
/// 多窗口）也要反映到界面。
class ClassroomAliasStore extends HivePrefsStore {
  ClassroomAliasStore() : super(classroomAliasesBoxName);

  ClassroomAliasTable _table = const ClassroomAliasTable.empty();

  /// 当前表（永不为 null；空表 = 什么都没登记）。
  ClassroomAliasTable get table => _table;

  /// 从 box 重读（首载与外部写入共用）。
  ///
  /// **值没变就不通知**（照 `MyCampusStore._readFromBox` 的口径）—— 否则每次
  /// `box.watch()` 事件都会白刷一遍界面。判据用 `toJson()` 的 **jsonEncode 字符串**：
  /// 表很小（几十条量级），一次编码比逐条比字段更省心，且天然覆盖「别名键顺序变了」
  /// 这种内容相同的情况。
  @override
  void readPrefs(String? Function(String key) get) {
    final parsed = decodeClassroomAliases(get(classroomAliasesTableKey));
    final parsedJson = encodeClassroomAliases(parsed);
    if (parsedJson == _lastJson) return;
    _lastJson = parsedJson;
    _table = parsed;
    notifyListeners();
  }

  /// 上一次读进来的 JSON（判「值没变」用）；`null` = 还没读过。
  String? _lastJson;

  /// 登记：「[alias] 就是 [room] 这间教室」。返回是否发生了变化。
  Future<bool> remember({
    required ClassroomInfo room,
    required String alias,
    String source = '',
  }) async => (await register(room: room, alias: alias, source: source)) != null;

  Future<ClassroomAliasUndo?> register({
    required ClassroomInfo room,
    required String alias,
    String source = '',
  }) async {
    await ensureLoaded();
    final registration = _table.register(room: room, alias: alias, source: source);
    await _commit(registration.table);
    return registration.undo;
  }

  /// 忘掉一个键（只删这一个别名）。
  Future<bool> forget(String key) async {
    await ensureLoaded();
    return _commit(_table.remove(key));
  }

  /// 忘掉一整间教室（它名下所有别名一起删）。
  Future<bool> forgetRoom(ClassroomInfo room) async {
    await ensureLoaded();
    return _commit(_table.removeRoom(room));
  }

  /// 清空整表。
  Future<bool> clear() async {
    await ensureLoaded();
    return _commit(const ClassroomAliasTable.empty());
  }

  /// 只撤销本次登记改动的键；返回 false 表示有冲突，未写入。
  Future<bool> undoRegistration(ClassroomAliasUndo undo) async {
    await ensureLoaded();
    final next = undo.applyTo(_table);
    return next != null && await _commit(next);
  }

  /// 写内存 + 通知 + 落盘（一处收口，避免两条路各写一遍）。
  Future<bool> _commit(ClassroomAliasTable next) async {
    if (identical(next, _table)) return false;
    final json = encodeClassroomAliases(next);
    _table = next;
    _lastJson = json;
    notifyListeners();
    await writePref(classroomAliasesTableKey, next.isEmpty ? null : json);
    return true;
  }
}

/// 教室别名表（改动即时通知，页面直接 watch）。
///
/// 实例由本 provider 持有/释放（`ChangeNotifierProvider` 会 dispose 它，
/// 故 [ClassroomAliasStore] 不做全局单例）。
///
/// ⚠ 本 provider **不注册任何自动写入**：往表里写只有两个来源 ——
/// 用户显式登记、以及外部存档变化（[BoxReloadWatcher]）。
final classroomAliasStoreProvider =
    ChangeNotifierProvider<ClassroomAliasStore>((ref) {
      final store = ClassroomAliasStore();
      unawaited(store.ensureLoaded());
      return store;
    });
