/// 体测「估分」（预想分数）持久化 —— Hive 单 key JSON + ChangeNotifier。
///
/// 口径：
/// - **按「账号 + 学年 + 项目」各存一份**：换账号 / 换学年互不影响；
/// - 一次存**两条**：用户填的原始成绩（`raw`）与由此得到的单项得分（`score`）
///   —— 两个输入框是对偶的，存一份就够复原弹层里的两个值；
/// - 实测成绩永远以接口为准，估分只是「覆盖显示 + 参与总评试算」，
///   清掉估分立刻回到实测值。
///
/// 存档损坏 / 字段不认识一律当「没有估分」，绝不让旧数据把页面打崩。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import '../domain/tice_standard.dart';
import 'tice_estimate_storage.dart';

export 'tice_estimate_storage.dart';

String _entryKey(String stuNum, int year, TiceItemKind kind) =>
    ticeEstimateEntryKey(stuNum, year, kind);

/// 估分存储（内存缓存 + Hive 落盘；落盘失败只影响下次打开）。
class TiceEstimateStore extends ChangeNotifier {
  final Map<String, TiceEstimate> _entries = {};

  Box<String>? _box;

  Future<void>? _loading;

  bool _loaded = false;

  /// 存档是否读完（页面据此决定要不要等）。读失败也算读完。
  bool get loaded => _loaded;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final box = await Hive.openBox<String>(ticeEstimateBoxName);
      _box = box;
      final raw = box.get(ticeEstimateStateKey);
      _entries.addAll(ticeEstimatesFromJson(raw));
    } catch (_) {
      // 存档不可用 / 损坏 → 当成「没有任何估分」。
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// 取某一项的估分（没有 → null）。
  TiceEstimate? of(String stuNum, int year, TiceItemKind kind) =>
      _entries[_entryKey(stuNum, year, kind)];

  /// 某一学年里所有估分项。
  Map<TiceItemKind, TiceEstimate> forYear(String stuNum, int year) {
    final prefix = '$stuNum|$year|';
    final out = <TiceItemKind, TiceEstimate>{};
    for (final entry in _entries.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final name = entry.key.substring(prefix.length);
      for (final kind in TiceItemKind.values) {
        if (kind.name == name) out[kind] = entry.value;
      }
    }
    return out;
  }

  /// 某一学年是否动过估分。
  bool hasAnyFor(String stuNum, int year) =>
      _entries.keys.any((k) => k.startsWith('$stuNum|$year|'));

  /// 写入 / 覆盖一项估分。
  Future<void> put(
    String stuNum,
    int year,
    TiceItemKind kind,
    TiceEstimate estimate,
  ) async {
    await ensureLoaded();
    final key = _entryKey(stuNum, year, kind);
    if (estimate.isEmpty) {
      _entries.remove(key);
    } else {
      _entries[key] = estimate;
    }
    notifyListeners();
    await _persist();
  }

  /// 清掉一项估分（回到实测值）。
  Future<void> remove(String stuNum, int year, TiceItemKind kind) async {
    await ensureLoaded();
    if (_entries.remove(_entryKey(stuNum, year, kind)) == null) return;
    notifyListeners();
    await _persist();
  }

  /// 清掉某一学年的全部估分。
  Future<void> removeYear(String stuNum, int year) async {
    await ensureLoaded();
    final prefix = '$stuNum|$year|';
    final before = _entries.length;
    _entries.removeWhere((k, _) => k.startsWith(prefix));
    if (_entries.length == before) return;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final box = _box;
    if (box == null) return;
    try {
      await box.put(
        ticeEstimateStateKey,
        ticeEstimatesToJson(_entries),
      );
    } catch (_) {
      // 落盘失败不影响本次显示（下次改动会再写一遍）。
    }
  }
}

final ticeEstimateStoreProvider = ChangeNotifierProvider<TiceEstimateStore>((
  ref,
) {
  final store = TiceEstimateStore();
  unawaited(store.ensureLoaded());
  return store;
});
