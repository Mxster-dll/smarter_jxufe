import 'dart:convert';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';

/// One JSON object with value equality. Missing or invalid data keeps the
/// current value; an explicit preview value disables Hive entirely.
abstract class HiveJsonPrefsStore<T extends Object> extends HivePrefsStore {
  HiveJsonPrefsStore(
    super.boxName,
    this._key, {
    required T defaults,
    required T Function(Map<String, dynamic>) decode,
    required Map<String, dynamic> Function(T) encode,
    bool persist = true,
    super.openBox,
    T? initial,
  }) : _value = initial ?? defaults,
       _decode = decode,
       _encode = encode,
       super(persist: persist && initial == null, watchKey: _key);

  final String _key;
  final T Function(Map<String, dynamic>) _decode;
  final Map<String, dynamic> Function(T) _encode;
  T _value;

  T get value => _value;

  @override
  void readPrefs(String? Function(String key) get) {
    final raw = get(_key);
    if (raw == null || raw.isEmpty) return;
    final T next;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      next = _decode(decoded);
    } catch (_) {
      return; // A malformed external write must not erase the current value.
    }
    _apply(next);
  }

  /// Updates listeners immediately; writes to Hive if it has opened.
  Future<void> save(T next) async {
    if (!_apply(next)) return;
    await writePref(_key, jsonEncode(_encode(next)));
  }

  bool _apply(T next) {
    if (next == _value) return false;
    _value = next;
    notifyListeners();
    return true;
  }
}
