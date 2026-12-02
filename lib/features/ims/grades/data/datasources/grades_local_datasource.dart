import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';

/// 成绩的本地 Hive 缓存，以完整查询参数为键独立存储。
class GradesLocalDataSource {
  static const _keyPrefix = 'grades|';
  final Box<String> _box;

  GradesLocalDataSource(this._box);

  /// 根据查询参数生成唯一的缓存键。
  static String cacheKey(GradesQueryParams p) => _keyPrefix + [
    p.enrollYear,
    p.timeLimit.name,
    p.showRawGrade,
    p.selectMajor,
    p.selectMinor,
    p.selectWeiZhuan,
    p.onlyNotPassed,
    p.semesterXq ?? r'$null',
    p.academicYear ?? r'$null',
    p.academicYearNext ?? r'$null',
  ].join('|');

  /// 只列出成绩查询副本的键，按 Hive 原有顺序。
  Iterable<String> get cachedKeys =>
      _box.keys.whereType<String>().where((key) => key.startsWith(_keyPrefix));

  /// 解码成绩缓存 JSON；顶层形状错误或条目损坏时抛出解析异常。
  static GradesResult decodeCacheValue(String raw) {
    final decoded = json.decode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('顶层不是对象');
    }
    return GradesResult.fromMap(decoded);
  }

  static GradesResult? _decode(String raw) {
    try {
      return decodeCacheValue(raw);
    } on FormatException catch (e) {
      if (e.message == '顶层不是对象') return null;
      rethrow;
    }
  }

  /// 枚举所有副本的成绩行，不筛选、不去重。坏副本不影响后续读取；
  /// [onMalformed] 的 error 为 null 表示顶层不是 JSON 对象。
  Iterable<Grade> readCachedRows({
    void Function(String key, Object? error)? onMalformed,
  }) sync* {
    for (final key in cachedKeys) {
      final raw = _box.get(key);
      if (raw == null) continue;
      final GradesResult? result;
      try {
        result = _decode(raw);
      } catch (e) {
        onMalformed?.call(key, e);
        continue;
      }
      if (result == null) {
        onMalformed?.call(key, null);
        continue;
      }
      yield* result.grades;
    }
  }

  /// 保存成绩缓存。
  Future<void> saveGrades(
    GradesQueryParams params,
    GradesResult result,
  ) async => _box.put(cacheKey(params), json.encode(result.toMap()));

  /// 读取缓存，无数据时返回 null。
  GradesResult? getCachedGrades(GradesQueryParams params) {
    final raw = _box.get(cacheKey(params));
    if (raw == null) return null;
    try {
      return _decode(raw);
    } catch (_) {
      return null;
    }
  }

  /// 在同一份成绩缓存中优先读精确查询，其次入学以来，
  /// 最后退回任意已存副本。返回实际命中的 key，供调用方标注数据来源。
  ({GradesResult result, String key, bool exactMatch})? getBestCachedGrades(
    GradesQueryParams params, {
    bool exact = false,
  }) {
    final keys = cachedKeys.toList();
    final exactKey = cacheKey(params);
    String? picked;
    if (keys.contains(exactKey)) {
      picked = exactKey;
    } else if (!exact) {
      picked = keys
          .where((key) => key.contains('|sinceEnrollment|'))
          .firstOrNull;
      picked ??= keys.isEmpty ? null : keys.first;
    }
    if (picked == null) return null;
    final raw = _box.get(picked);
    if (raw == null || raw.isEmpty) return null;
    return (result: decodeCacheValue(raw), key: picked, exactMatch: picked == exactKey);
  }

  /// 清除所有成绩缓存。
  Future<void> clearAll() => _box.clear();

  /// 清除指定参数的缓存。
  Future<void> clear(GradesQueryParams params) => _box.delete(cacheKey(params));

  // ──────────── 调试用方法 ────────────

  /// [DEBUG] 直接写入 JSON 字符串到指定参数键的缓存中。
  /// 用于测试 diff 检测：先加载真实数据建立缓存，再调用此方法注入修改后的数据，
  /// 然后触发 forceRefresh 即可看到 SnackBar 提示。
  Future<void> debugInjectRaw(GradesQueryParams params, String json) async =>
      _box.put(cacheKey(params), json);

  /// [DEBUG] 读取指定参数键的原始缓存 JSON，方便复制后修改再注入。
  String? debugReadRaw(GradesQueryParams params) => _box.get(cacheKey(params));
}
