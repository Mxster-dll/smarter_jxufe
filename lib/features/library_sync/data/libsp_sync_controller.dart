/// 图书馆订阅词云同步 · 编排层（界面只跟它打交道）。
///
/// 责任边界：**它管状态与闸门，不管协议**（协议在 `libsp_sync_service.dart`），
/// 也**不弹任何对话框**（确认与展示在 presentation 层）。依赖全部注入 → 可单测。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:smarter_jxufe/features/library_sync/data/libsp_dirty_watch.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';

/// 控制器状态。
enum LibspSyncStatus { idle, running, ok, failed }

/// 同步控制器。
class LibspSyncController extends ChangeNotifier {
  LibspSyncController({
    required Future<LibspSyncService> Function(String account) service,
    required LibspSyncPrefsStore prefs,
    required LibspSyncGate gate,
    required String Function() account,
    DateTime Function()? clock,
    this.debounce = libspMinUploadInterval,
    this.onRestored,
  }) : _service = service,
       _prefs = prefs,
       _gate = gate,
       _account = account,
       _clock = clock ?? DateTime.now;

  final Future<LibspSyncService> Function(String account) _service;
  final LibspSyncPrefsStore _prefs;
  final LibspSyncGate _gate;
  final String Function() _account;
  final DateTime Function() _clock;

  /// 恢复成功后的回调（装配层用它叫醒「把数据读进自己 State」的页面）。
  ///
  /// 为什么需要：偏好 store 自己订阅了 box（`BoxReloadWatcher`），写盘即跟上；
  /// 而分数估计 / 综测这类页面是**把数据读进 State** 的，恢复写盘它们不会自己知道，
  /// 靠这个回调 bump 一个版本号让它们重读。
  final void Function()? onRestored;

  /// 变更后的防抖窗口（默认 60s，与 `LibspSyncGate.minInterval` 同源）。
  final Duration debounce;

  /// 由装配层注入的「本机有改动」监听器；恢复期间用它抑制自写事件。
  LibspDirtyWatcher? dirtyWatcher;

  Timer? _debounceTimer;
  bool _uploadPending = false;

  LibspSyncStatus _status = LibspSyncStatus.idle;
  String? _message;
  bool _dirty = false;

  LibspSyncStatus get status => _status;

  /// 最近一次同步的结果文案（成功/失败都有）。
  String? get message => _message;

  bool get busy => _status == LibspSyncStatus.running || _uploadPending;

  /// 本机有改动尚未上传（防抖窗口内）。
  bool get dirty => _dirty;

  /// 标记「本机有改动」（由 [LibspDirtyWatcher] 在 Hive box 变化时调用）。
  ///
  /// 行为：开一个 [debounce] 窗口，窗口内再改只会**顺延**（Q12 的防抖）；
  /// 窗口到点才真的上传，而且上传仍要过 `LibspSyncGate`（60s + 每日上限）。
  void markDirty() {
    final wasDirty = _dirty;
    _dirty = true;
    if (!wasDirty) notifyListeners();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      unawaited(syncNow(auto: true));
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  /// 同步（[auto] = 自动触发：未开启 / 闸门未过则直接返回）。
  Future<void> syncNow({bool auto = false}) async {
    if (busy) return;
    final account = _account();
    if (auto && account.isEmpty) return;
    _uploadPending = true;
    var showResult = false;
    Future<LibspSyncService> begin(String selected) {
      _status = LibspSyncStatus.running;
      _message = null;
      notifyListeners();
      return _service(selected);
    }
    try {
      final storage = await _prefs.storage;
      final outcome = auto
          ? (await storage.uploadAutomatically(
              service: begin,
              account: () async => account,
              clock: _clock,
              uploadGate: _gate,
            )).outcome
          : await storage.upload(
              service: () => begin(account),
              account: account,
              clock: _clock,
              uploadGate: _gate,
            );
      if (outcome == null) return;
      showResult = true;
      if (outcome.ok) {
        _dirty = false;
        _status = LibspSyncStatus.ok;
        _message = outcome.summary;
      } else {
        _status = LibspSyncStatus.failed;
        _message = outcome.message ?? '同步失败';
      }
    } catch (e) {
      showResult = true;
      _status = LibspSyncStatus.failed;
      _message = '同步失败：$e';
    } finally {
      _uploadPending = false;
      if (showResult) notifyListeners();
    }
  }

  /// 只读预览云端最新一版。读取失败抛出，不与没有快照混淆。
  Future<LibspCloudSummary?> preview() async {
    try {
      final service = await _service(_account());
      return await service.latestSummary();
    } catch (_) {
      if (!busy) {
        _status = LibspSyncStatus.failed;
        _message = kLibspRestorePreviewFailed;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// 从云端恢复：**先留档本机现状**，留档失败就不动本机（Q6）。
  Future<bool> restoreFromCloud({required String expectedSnapshotId}) async {
    if (busy) return false;
    _status = LibspSyncStatus.running;
    notifyListeners();
    try {
      final account = _account();
      final service = await _service(account);
      final watcher = dirtyWatcher;
      final result = await service.restoreLatest(
        account: account,
        expectedSnapshotId: expectedSnapshotId,
        clock: _clock,
        // 暂停本机监听，避免恢复时的自写触发回传。
        aroundApply: watcher == null ? null : (apply) => watcher.pauseWhile(apply),
      );
      final failure = switch (result.blocked) {
        LibspRestoreBlock.noSnapshot => '云端没有完整的快照可恢复',
        LibspRestoreBlock.snapshotChanged => '云端快照已变化，请重新预览后再恢复',
        LibspRestoreBlock.backupFailed => '恢复前留档失败，已中止（本机数据未被改动）',
        null => null,
      };
      if (failure != null) {
        _status = LibspSyncStatus.failed;
        _message = failure;
        notifyListeners();
        return false;
      }
      _dirty = false;
      _status = LibspSyncStatus.ok;
      _message = '已从云端恢复';
      _notifyRestored();
      notifyListeners();
      return true;
    } catch (e) {
      _status = LibspSyncStatus.failed;
      _message = '恢复失败：$e';
      notifyListeners();
      return false;
    }
  }

  /// 叫醒页面重读；回调自己抛异常不影响「恢复成功」这个事实。
  void _notifyRestored() {
    final callback = onRestored;
    if (callback == null) return;
    try {
      callback();
    } catch (e) {
      debugPrint('[libsp] onRestored 回调异常：$e');
    }
  }

  /// 清除云端数据（按结构全删 + 对账）。
  Future<LibspClearResult?> clearCloud({required String expectedAccount}) async {
    if (busy) return null;
    final account = _account().trim();
    if (account.isEmpty || account != expectedAccount) {
      _status = LibspSyncStatus.failed;
      _message = '账号已变更，未清除云端数据，请重新确认。';
      notifyListeners();
      return null;
    }
    _status = LibspSyncStatus.running;
    notifyListeners();
    var attempts = 0;
    try {
      final service = await _service(account);
      final result = await (await _prefs.storage).clearCloud(
        service,
        account: account,
        beforeRemoteWrite: () { attempts++; },
      );
      if (result.clean) _dirty = false;
      _status = result.clean
          ? LibspSyncStatus.ok
          : LibspSyncStatus.failed;
      _message = result.clean
          ? '已清除云端的 ${result.deleted} 条同步数据'
          : '清除未完成：仍有 ${result.remaining} 条残留，请重试';
      notifyListeners();
      return result;
    } catch (error) {
      _status = LibspSyncStatus.failed;
      _message = libspClearFailureMessage(error, attempts: attempts);
      notifyListeners();
      return null;
    }
  }
}
