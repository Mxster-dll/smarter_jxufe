import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';

/// Shared `Box<String>` JSON cache for curriculum side tables.
/// The namespace keeps existing rows stable and prevents the side tables from
/// colliding when they happen to share a box.
class CurriculumJsonCache {
  CurriculumJsonCache(this._box, {required String namespace})
    : _namespace = namespace;

  final Box<String> _box;
  final String _namespace;

  String keyString(int year, String collegeName, String majorName) =>
      '${_namespace}_${year}_${collegeName}_$majorName';

  Future<void> save<T extends Object>(
    int year,
    String collegeName,
    String majorName,
    T value,
    Map<String, dynamic> Function(T) encode,
  ) => _box.put(
    keyString(year, collegeName, majorName),
    json.encode(encode(value)),
  );

  T? get<T extends Object>(
    int year,
    String collegeName,
    String majorName,
    T Function(Map<String, dynamic>) decode,
  ) {
    final key = keyString(year, collegeName, majorName);
    final raw = _box.get(key);
    if (raw == null) return null;
    try {
      final value = json.decode(raw);
      if (value is! Map<String, dynamic>) return null;
      return decode(value);
    } catch (error) {
      appLog('[$_namespace] 缓存解析失败：$error');
      return null;
    }
  }

  Future<void> clearAll() => _box.clear();
}
