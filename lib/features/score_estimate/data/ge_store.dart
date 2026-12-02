/// 分数估计 · Hive 本地存储（整表读写，单 key JSON）。
library;

import 'dart:convert';

import 'package:hive/hive.dart';

import '../domain/ge_models.dart';

const geBoxName = 'score_estimate';
const _kCourses = 'courses';

class GeStore {
  final Box<String> box;

  const GeStore(this.box);

  static final _pendingWrites = Expando<Future<void>>();

  Future<List<GeCourse>> loadCourses({bool strict = false}) async =>
      _readCourses(strict: strict);

  List<GeCourse> _readCourses({bool strict = false}) {
    final raw = box.get(_kCourses);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List ||
          (strict && decoded.any((c) => c is! Map<String, dynamic>))) {
        if (strict) throw const FormatException('Invalid course ledger');
        return [];
      }
      return [
        for (final c in decoded)
          if (c is Map<String, dynamic>) GeCourse.fromJson(c),
      ];
    } catch (_) {
      if (strict) rethrow;
      return [];
    }
  }

  Future<void> saveCourses(List<GeCourse> list) =>
      _enqueue(() => _writeCourses(list));

  /// Edit the latest ledger, sharing a write queue across stores for this box.
  /// The callback is synchronous so reads/imports can happen before entering it.
  Future<T> editCourses<T>(T Function(List<GeCourse>) edit) => _enqueue(() async {
    final before = _readCourses();
    final next = [...before];
    final result = edit(next);
    if (before.length != next.length ||
        Iterable<int>.generate(next.length).any((i) => !identical(before[i], next[i]))) {
      await _writeCourses(next);
    }
    return result;
  });

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final pending = (_pendingWrites[box] ?? Future<void>.value())
        .then((_) => operation());
    _pendingWrites[box] = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> _writeCourses(List<GeCourse> list) =>
      box.put(_kCourses, jsonEncode([for (final c in list) c.toJson()]));
}
