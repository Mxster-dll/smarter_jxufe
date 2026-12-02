/// 入馆教育答题模式偏好（全局设置页维护，业务页面只读）。
///
/// 用户 2026-09-11 裁定：「公共模式 / 后门模式的切换不应该显示在任何页面，
/// 只能显示在设置页」。故模式是**账号无关的全局偏好**，持久化在 Hive
/// `tsgxsPrefs` box 的单 key `answerMode`（存 [TsgxsAnswerMode.name]）。
///
/// 与校历 / 校区偏好同构：`ChangeNotifier` + `ChangeNotifierProvider`，
/// 页面读同一个控制器实例 → 设置页一改，答题页下一帧即生效
/// （不用 `FutureProvider`：中间有异步空窗，页面会先闪一次旧模式）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/box_reload_watcher.dart';
import 'package:smarter_jxufe/core/storage/open_string_box_quietly.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs_storage_keys.dart';

export 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs_storage_keys.dart';

/// 入馆教育偏好存储（落盘尽力而为：Hive 打不开也不影响本次会话）。
///
/// 混入 [BoxReloadWatcher]：**外部写入**（云同步「从云端恢复」）也要反映到界面。
class TsgxsExamPrefsStore extends ChangeNotifier with BoxReloadWatcher {
  TsgxsAnswerMode _mode = TsgxsAnswerMode.normal;
  Box<String>? _box;
  Future<void>? _loading;

  /// 当前答题模式（默认公共模式）。
  TsgxsAnswerMode get mode => _mode;

  /// 是否后门模式（便捷判断）。
  bool get isBackdoor => _mode == TsgxsAnswerMode.backdoor;

  /// 懒加载偏好（多次调用只跑一次）。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final box = await openStringBoxQuietly(tsgxsPrefsBoxName);
    if (box == null) return;
    _attach(box);
    _readFromBox(box);
  }

  /// 记住 box 并（仅一次）订阅它的写入事件。
  ///
  /// `save()` 也可能先拿到 box（`_load` 还没跑完），两条路都走这里 → 不会重复订阅。
  void _attach(Box<String> box) {
    if (identical(_box, box)) return;
    _box = box;
    bindBoxReload(box, _readFromBox);
  }

  /// 从 box 重读（首载与外部写入共用）；值没变就不通知。
  void _readFromBox(Box<String> box) {
    final parsed = TsgxsAnswerMode.fromName(box.get(tsgxsAnswerModeKey));
    if (parsed == null || parsed == _mode) return;
    _mode = parsed;
    notifyListeners();
  }

  /// 切换并落盘。
  Future<void> save(TsgxsAnswerMode next) async {
    if (next == _mode) return;
    _mode = next;
    notifyListeners();
    final box = _box ?? await openStringBoxQuietly(tsgxsPrefsBoxName);
    if (box == null) return;
    _attach(box);
    try {
      await box.put(tsgxsAnswerModeKey, next.name);
    } catch (_) {
      // 落盘失败仅本次生效。
    }
  }
}

/// 入馆教育偏好控制器（设置页写入、答题页读取）。
final tsgxsExamPrefsProvider = ChangeNotifierProvider<TsgxsExamPrefsStore>((
  ref,
) {
  final store = TsgxsExamPrefsStore();
  unawaited(store.ensureLoaded());
  return store;
});
