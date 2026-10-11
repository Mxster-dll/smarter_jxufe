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
/// 1. **`_load()` 里绝不写盘**（§44.1.10 踩过）：迁移要在 `_load` 里写盘，而 Hive +
///    假异步测试环境会把每个建 store 的用例挂到超时。**改默认值只改常量、不许写迁移。**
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
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/storage/box_reload_watcher.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/domain/entities/classroom_aliases.dart';

/// 存储 box 名（与 `myCampusPrefs`、`librarySyncPrefs` 等分开）。
const classroomAliasesBoxName = 'classroomAliases';

/// 单 key（值为别名表的 JSON 数组；「表为空」= 该 key 不存在或空数组）。
const _tableKey = 'table';

/// 教室别名表存储（内存缓存 + Hive 落盘）。
///
/// 混入 [BoxReloadWatcher]：**外部写入**（云同步「从云端恢复」、多窗口）也要反映到界面。
class ClassroomAliasStore extends ChangeNotifier with BoxReloadWatcher {
  ClassroomAliasTable _table = const ClassroomAliasTable.empty();
  Box<String>? _box;
  Future<void>? _loading;

  /// 当前表（永不为 null；空表 = 什么都没登记）。
  ClassroomAliasTable get table => _table;

  /// 首次读取落盘值（幂等：并发调用共用同一个 Future）。
  ///
  /// ⚠ **只读不写** —— 见文件头第 1 条纪律。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final box = await Hive.openBox<String>(classroomAliasesBoxName);
      _box = box;
      bindBoxReload(box, _readFromBox);
      _readFromBox(box);
    } catch (_) {
      // 存档不可用 / 损坏：保持空表。绝不抛。
    }
  }

  /// 从 box 重读（首载与外部写入共用）。
  ///
  /// **值没变就不通知**（照 `MyCampusStore._readFromBox` 的口径）—— 否则每次
  /// `box.watch()` 事件都会白刷一遍界面。判据用 `toJson()` 的 **jsonEncode 字符串**：
  /// 表很小（几十条量级），一次编码比逐条比字段更省心，且天然覆盖「别名键顺序变了」
  /// 这种内容相同的情况。
  void _readFromBox(Box<String> box) {
    final raw = box.get(_tableKey);
    ClassroomAliasTable parsed;
    String parsedJson;
    try {
      final decoded = raw == null ? null : jsonDecode(raw);
      parsed = ClassroomAliasTable.fromJson(decoded);
      parsedJson = jsonEncode(parsed.toJson());
    } catch (_) {
      // JSON 坏了 → 当作空表（`fromJson` 本身已逐条容错，这里兜的是 jsonDecode 抛）。
      parsed = const ClassroomAliasTable.empty();
      parsedJson = '[]';
    }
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
  }) async {
    await ensureLoaded();
    return _commit(_table.upsert(room: room, alias: alias, source: source));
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

  /// 把整表**恢复成 [snapshot]**（撤销用：界面在登记前存一份，点「撤销」时送回来）。
  ///
  /// ⚠ 这是**整表替换**、不是增量回滚 —— 只适合「刚刚那一次操作」的撤销。
  /// 若期间有别的写入（另一处登记 / 外部存档变化），恢复会把它们一起抹掉。
  /// 目前写入点只有本页的登记动作，所以这样够用；将来写入点变多要改成按键回滚。
  Future<bool> restore(ClassroomAliasTable snapshot) async {
    await ensureLoaded();
    return _commit(snapshot);
  }

  /// 写内存 + 通知 + 落盘（一处收口，避免两条路各写一遍）。
  Future<bool> _commit(ClassroomAliasTable next) async {
    if (identical(next, _table)) return false;
    final json = jsonEncode(next.toJson());
    _table = next;
    _lastJson = json;
    notifyListeners();
    final box = _box;
    if (box == null) return true; // 存储不可用 → 仅本次会话生效
    try {
      if (next.isEmpty) {
        await box.delete(_tableKey);
      } else {
        await box.put(_tableKey, json);
      }
    } catch (_) {
      // 落盘失败不影响本次会话内的显示。
    }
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
