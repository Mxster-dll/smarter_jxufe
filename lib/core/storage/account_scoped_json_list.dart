import 'dart:async';
import 'dart:convert';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';

import 'account_scoped_box.dart';

class AccountScopedListWriteException extends AppException {
  const AccountScopedListWriteException(super.message);
}

/// Persistence for an ordered JSON array in an account-scoped box.
/// Missing or unreadable tables are empty; a decoder can skip an entry with null.
class AccountScopedJsonList<T extends Object> {
  const AccountScopedJsonList(
    this._boxName,
    this._key, {
    required T? Function(Object?) decode,
    required Object Function(T) encode,
  }) : _decode = decode,
       _encode = encode;

  final String _boxName;
  final String _key;
  final T? Function(Object?) _decode;
  final Object Function(T) _encode;

  static final _updates = <(String, String), Future<void>>{};

  static AccountScopedJsonList<String> strings(String boxName, String key) =>
      AccountScopedJsonList<String>(
        boxName,
        key,
        decode: (value) => value is String ? value : null,
        encode: (value) => value,
      );

  Future<List<T>> read(String? account) async {
    try {
      final box = await openAccountScopedBox(_boxName, account);
      return _readValues(box.get(_key));
    } catch (e) {
      appLog('[$_boxName/$_key] 读取失败：$e');
      return const <Never>[];
    }
  }

  List<T> _readValues(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <Never>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Expected an array');
    return [
      for (final entry in decoded)
        if (_decode(entry) case final T item) item,
    ];
  }

  /// Apply a delta to the latest values. Return null from [edit] for a no-op.
  /// Unlike the legacy whole-list write, a failed save is never reported as OK.
  Future<({List<T> values, bool changed})> update(
    String? account,
    Iterable<T>? Function(List<T>) edit,
  ) async {
    final key = (accountScopedBoxName(_boxName, account).toLowerCase(), _key);
    final previous = _updates[key];
    final done = Completer<void>();
    _updates[key] = done.future;
    try {
      if (previous != null) await previous;
      final box = await openAccountScopedBox(_boxName, account);
      final before = List<T>.unmodifiable(_readValues(box.get(_key)));
      final edited = edit(before);
      if (edited == null) return (values: before, changed: false);
      final values = List<T>.unmodifiable(edited);
      await box.put(_key, jsonEncode([for (final value in values) _encode(value)]));
      return (values: values, changed: true);
    } on FormatException {
      throw const AccountScopedListWriteException('本地账本格式异常，未写入。');
    } catch (_) {
      throw const AccountScopedListWriteException('本地账本保存失败。');
    } finally {
      done.complete();
      if (identical(_updates[key], done.future)) _updates.remove(key);
    }
  }

  Future<void> write(String? account, Iterable<T> values) async {
    try {
      final box = await openAccountScopedBox(_boxName, account);
      await box.put(_key, jsonEncode([for (final value in values) _encode(value)]));
    } catch (e) {
      appLog('[$_boxName/$_key] 保存失败：$e');
    }
  }
}

extension AccountScopedJsonMembership on AccountScopedJsonList<String> {
  Future<({Set<String> ids, bool changed})> setMembership(
    String? account, String id, {required bool present}
  ) async {
    final result = await update(account, (values) {
      final ids = values.toSet();
      final changed = present ? ids.add(id) : ids.remove(id);
      return changed ? ids : null;
    });
    return (ids: Set.unmodifiable(result.values), changed: result.changed);
  }
}
