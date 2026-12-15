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
import 'package:smarter_jxufe/features/library_sync/domain/libsp_session_snapshot.dart';

export 'package:smarter_jxufe/features/library_sync/domain/libsp_session_snapshot.dart'
    show LibspSyncStatus;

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

  LibspDirtyWatcher? _watcher;
  String? _watchedAccount;
  int _accountRevision = 0;
  bool _disposed = false;
  bool _applyingRestore = false;
  Timer? _debounceTimer;
  bool _operationPending = false;

  LibspSyncStatus _status = LibspSyncStatus.idle;
  String? _message;
  LibspSessionOutcome? _outcome;
  bool _dirty = false;

  LibspSyncStatus get status => _status;

  /// 最近一次同步的结果文案（成功/失败都有）。
  String? get message => _message;

  bool get busy => _operationPending;

  LibspSessionSnapshot? get sessionSnapshot {
    final account = _watchedAccount;
    if (_disposed || account == null) return null;
    return LibspSessionSnapshot(
      hasAccount: account.isNotEmpty,
      busy: busy,
      status: status,
      outcome: busy ? null : _outcome,
    );
  }

  /// 本机有改动尚未上传（防抖窗口内）。
  bool get dirty => _dirty;

  /// 账号变化时立即废弃旧事件和防抖，保留已开始操作的互斥直到其结束。
  Future<void> watchAccount(String account) async {
    final selected = account.trim();
    if (_disposed || _watchedAccount == selected) return;
    _watchedAccount = selected;
    final revision = ++_accountRevision;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    final previous = _watcher;
    _watcher = null;
    unawaited(previous?.dispose());
    final changed = _dirty || _status != LibspSyncStatus.idle;
    _dirty = false;
    _status = LibspSyncStatus.idle;
    _message = null;
    _outcome = null;
    if (changed) notifyListeners();
    if (selected.isEmpty || !_isCurrent(selected, revision)) return;
    final watcher = LibspDirtyWatcher(account: selected, onDirty: () {
      if (_isCurrent(selected, revision)) markDirty();
    });
    _watcher = watcher;
    await watcher.start();
  }

  bool _isCurrent(String account, int revision) => !_disposed &&
      revision == _accountRevision && _account().trim() == account;

  void _requireCurrent(String account, int revision) {
    if (!_isCurrent(account, revision)) throw StateError('账号已变更，已停止同步');
  }

  /// 标记「本机有改动」（由 [LibspDirtyWatcher] 在 Hive box 变化时调用）。
  ///
  /// 行为：开一个 [debounce] 窗口，窗口内再改只会**顺延**（Q12 的防抖）；
  /// 窗口到点才真的上传，而且上传仍要过 `LibspSyncGate`（60s + 每日上限）。
  void markDirty() {
    if (_disposed || _applyingRestore) return;
    final account = _account().trim();
    if (account.isEmpty) return;
    final revision = _accountRevision;
    final wasDirty = _dirty;
    _dirty = true;
    if (!wasDirty) notifyListeners();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      if (_isCurrent(account, revision)) unawaited(syncNow(auto: true));
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    unawaited(_watcher?.dispose());
    super.dispose();
  }

  /// 同步（[auto] = 自动触发：未开启 / 闸门未过则直接返回）。
  Future<void> syncNow({bool auto = false}) async {
    if (_disposed || busy) return;
    final account = _account().trim();
    if (account.isEmpty) return;
    final revision = _accountRevision;
    void requireCurrent() => _requireCurrent(account, revision);
    _operationPending = true;
    var started = false;
    Future<LibspSyncService> begin(String selected) {
      requireCurrent();
      started = true;
      _status = LibspSyncStatus.running;
      _message = null;
      _outcome = null;
      notifyListeners();
      return _service(selected);
    }
    try {
      final storage = await _prefs.storage;
      if (!_isCurrent(account, revision)) return;
      final outcome = auto
          ? (await storage.uploadAutomatically(
              service: begin,
              account: () async => account,
              clock: _clock,
              uploadGate: _gate,
              beforeRemoteWrite: requireCurrent,
            )).outcome
          : await storage.upload(
              service: () => begin(account),
              account: account,
              clock: _clock,
              uploadGate: _gate,
              beforeRemoteWrite: requireCurrent,
            );
      if (outcome == null || !_isCurrent(account, revision)) return;
      if (outcome.ok) {
        _dirty = false;
        _status = LibspSyncStatus.ok;
        _message = outcome.summary;
        _outcome = LibspSessionOutcome.uploaded;
      } else {
        _status = LibspSyncStatus.failed;
        _message = outcome.message ?? '同步失败';
        _outcome = LibspSessionOutcome.uploadFailed;
      }
    } catch (e) {
      if (_isCurrent(account, revision)) {
        started = true;
        _status = LibspSyncStatus.failed;
        _message = '同步失败：$e';
        _outcome = LibspSessionOutcome.uploadFailed;
      }
    } finally {
      _operationPending = false;
      if (!_disposed && (started || revision != _accountRevision)) notifyListeners();
    }
  }

  /// 只读预览云端最新一版。读取失败抛出，不与没有快照混淆。
  Future<({String account, LibspCloudSummary summary})?> preview() async {
    final account = _account().trim();
    final revision = _accountRevision;
    _requireCurrent(account, revision);
    try {
      final service = await _service(account);
      final summary = await service.latestSummary();
      _requireCurrent(account, revision);
      return summary == null ? null : (account: account, summary: summary);
    } catch (_) {
      if (_isCurrent(account, revision) && !busy) {
        _status = LibspSyncStatus.failed;
        _message = kLibspRestorePreviewFailed;
        _outcome = LibspSessionOutcome.restorePreviewFailed;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// 从云端恢复：**先留档本机现状**，留档失败就不动本机（Q6）。
  Future<bool> restoreFromCloud({
    required String expectedAccount,
    required String expectedSnapshotId,
  }) async {
    if (_disposed || busy) return false;
    final account = _account().trim();
    if (account.isEmpty || account != expectedAccount) {
      _status = LibspSyncStatus.failed;
      _message = '账号已变更，未恢复云端数据，请重新预览。';
      _outcome = LibspSessionOutcome.restoreAccountChanged;
      notifyListeners();
      return false;
    }
    final revision = _accountRevision;
    void requireCurrent() => _requireCurrent(account, revision);
    _operationPending = true;
    _status = LibspSyncStatus.running;
    notifyListeners();
    try {
      final service = await _service(account);
      requireCurrent();
      final result = await service.restoreLatest(
        account: account,
        expectedSnapshotId: expectedSnapshotId,
        clock: _clock,
        beforeRemoteWrite: requireCurrent,
        // 同一控制器在换号后仍会忽略已开始写盘的恢复事件。
        aroundApply: (apply) async {
          requireCurrent();
          _applyingRestore = true;
          try {
            final watcher = _watcher;
            if (watcher == null) {
              await apply();
            } else {
              await watcher.pauseWhile(apply);
            }
          } finally {
            _applyingRestore = false;
          }
        },
      );
      if (!_isCurrent(account, revision)) return false;
      final failure = switch (result.blocked) {
        LibspRestoreBlock.noSnapshot => '云端没有完整的快照可恢复',
        LibspRestoreBlock.snapshotChanged => '云端快照已变化，请重新预览后再恢复',
        LibspRestoreBlock.backupFailed => '恢复前留档失败，已中止（本机数据未被改动）',
        null => null,
      };
      if (failure != null) {
        _status = LibspSyncStatus.failed;
        _message = failure;
        _outcome = LibspSessionOutcome.restoreBlocked;
        return false;
      }
      _dirty = false;
      _status = LibspSyncStatus.ok;
      _message = kLibspSyncRestoredMessage;
      _outcome = LibspSessionOutcome.restored;
      _notifyRestored();
      return true;
    } catch (e) {
      if (_isCurrent(account, revision)) {
        _status = LibspSyncStatus.failed;
        _message = '恢复失败：$e';
        _outcome = LibspSessionOutcome.restoreFailed;
      }
      return false;
    } finally {
      _operationPending = false;
      if (!_disposed) notifyListeners();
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
    if (_disposed || busy) return null;
    final account = _account().trim();
    if (account.isEmpty || account != expectedAccount) {
      _status = LibspSyncStatus.failed;
      _message = '账号已变更，未清除云端数据，请重新确认。';
      _outcome = LibspSessionOutcome.clearAccountChanged;
      notifyListeners();
      return null;
    }
    final revision = _accountRevision;
    void requireCurrent() => _requireCurrent(account, revision);
    _operationPending = true;
    _status = LibspSyncStatus.running;
    notifyListeners();
    var attempts = 0;
    try {
      final service = await _service(account);
      final storage = await _prefs.storage;
      requireCurrent();
      final result = await storage.clearCloud(
        service,
        account: account,
        beforeRemoteWrite: () {
          requireCurrent();
          attempts++;
        },
      );
      if (!_isCurrent(account, revision)) return null;
      if (result.clean) _dirty = false;
      _status = result.clean
          ? LibspSyncStatus.ok
          : LibspSyncStatus.failed;
      _message = result.summary;
      _outcome = result.clean ? LibspSessionOutcome.cleared : LibspSessionOutcome.clearIncomplete;
      return result;
    } catch (error) {
      if (_isCurrent(account, revision)) {
        _status = LibspSyncStatus.failed;
        _message = libspClearFailureMessage(error, attempts: attempts);
        _outcome = LibspSessionOutcome.clearFailed;
      }
      return null;
    } finally {
      _operationPending = false;
      if (!_disposed) notifyListeners();
    }
  }
}
