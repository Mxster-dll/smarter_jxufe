import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart';

/// Flutter adapter for the same Hive state the CLI reads and writes.
class LibspSyncPrefsStore extends ChangeNotifier {
  LibspSyncPrefsStore({Future<LibspSyncStorage> Function()? open})
    : _open = open ?? _openDefault;

  static Future<LibspSyncStorage> _openDefault() async =>
      LibspSyncStorage(await Hive.openBox<String>(libspSyncPrefsBoxName));

  final Future<LibspSyncStorage> Function() _open;
  Future<LibspSyncStorage>? _storage;
  Future<void>? _loading;
  StreamSubscription<LibspSyncState>? _subscription;
  bool _disposed = false;
  LibspSyncState _state = const LibspSyncState();

  Future<LibspSyncStorage> get storage => _storage ??= _open();
  LibspSyncState get state => _state;
  bool get enabled => _state.enabled;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final shared = await storage;
      if (_disposed) return;
      _subscription = shared.watch().listen(_show);
      _show(shared.read());
    } catch (_) {
      // An unavailable box must not block the settings screen.
    }
  }

  void _show(LibspSyncState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    final shared = await storage;
    await shared.setEnabled(value);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

final libspSyncGateProvider = Provider<LibspSyncGate>(
  (ref) => LibspSyncStorage.gate,
);

final libspSyncPrefsProvider = ChangeNotifierProvider<LibspSyncPrefsStore>((ref) {
  final store = LibspSyncPrefsStore(open: AppKernel.instance.libspSyncStorage);
  unawaited(store.ensureLoaded());
  return store;
});
