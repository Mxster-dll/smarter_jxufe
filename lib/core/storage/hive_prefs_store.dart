import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/storage/box_reload_watcher.dart';

/// Lifecycle for best-effort, app-wide preferences backed by a string box.
/// Subclasses own keys, defaults, parsing and in-memory values.
abstract class HivePrefsStore extends ChangeNotifier with BoxReloadWatcher {
  HivePrefsStore(
    this._boxName, {
    bool persist = true,
    String? watchKey,
    Future<Box<String>> Function()? openBox,
  }) : _persist = persist,
       _watchKey = watchKey,
       _openBox = openBox;

  final String _boxName;
  final bool _persist;
  final String? _watchKey;
  final Future<Box<String>> Function()? _openBox;
  Box<String>? _box;
  Future<void>? _loading;
  bool _disposed = false;

  /// Whether loading has been requested (or the store is memory-only).
  /// Await [ensureLoaded] to wait for the initial read to finish.
  bool get isLoaded => !_persist || _loading != null;

  /// Startup and providers can await the same initial read. On failure, the
  /// store stays usable in memory for the rest of its lifetime.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    if (!_persist || _disposed) return;
    try {
      final box = await (_openBox?.call() ?? Hive.openBox<String>(_boxName));
      if (_disposed) return;
      _box = box;
      bindBoxReload(box, (box) => readPrefs(box.get), key: _watchKey);
      readPrefs(box.get);
    } catch (_) {
      // An unavailable box or unreadable data must not block startup.
    }
  }

  /// Read only: called for the initial load and for external writes, such as
  /// cloud restore. Subclasses notify listeners only when values change.
  @protected
  void readPrefs(String? Function(String key) get);

  /// Call after applying the new value in memory. Null deletes the saved key.
  @protected
  Future<void> writePref(String key, String? value) async {
    final box = _box;
    if (box == null || _disposed) return;
    try {
      if (value == null) {
        await box.delete(key);
      } else {
        await box.put(key, value);
      }
    } catch (_) {
      // A failed write does not undo the in-memory preference.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _box = null;
    super.dispose();
  }
}
