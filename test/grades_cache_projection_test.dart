import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/failed_grades.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/failed_grades_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/grades_cache_reader.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_prior_grades.dart';

Grade _grade(String code, String name, String earned, String score, String term) =>
    Grade.fromMap({
      'courseCode': code,
      'courseName': name,
      'credit': '2',
      'earnedCredit': earned,
      'score': score,
      'semester': term,
    });

void main() {
  late Directory dir;
  late Box<String> box;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('grades_cache_projection_');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('grades');
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('同一缓存保留各自的实践、重修和挂科口径', () async {
    const params = GradesQueryParams(enrollYear: '2025');
    final local = GradesLocalDataSource(box);
    final original = GradesResult(grades: [
      _grade('C1', '课程甲', '2', '91', '251'),
      _grade('C2', '军事训练', '2', '优秀', '251'),
      _grade('', ' 课程乙 ', '2', '良好', '251'),
      _grade('C3', ' ', '0', '52', '251'),
    ]);
    await local.saveGrades(params, original);
    expect(
      GradesLocalDataSource.cacheKey(params),
      r'grades|2025|semester|false|true|true|true|false|$null|$null|$null',
    );
    expect(local.getCachedGrades(params)?.toMap(), original.toMap());

    final latest = GradesResult(grades: [
      _grade(' C1 ', '课程甲', '0', '56', '252'),
    ]);
    final raw = jsonEncode(latest.toMap());
    await box.put('grades|252', raw);
    await box.put('grades|overlap', raw);
    await box.put(1, raw);
    await box.put('review|252', raw);

    final estimate = {for (final c in gePriorGradesFromBox(box)) c.courseCode: c};
    expect(estimate.keys, unorderedEquals(['C1', '课程乙']));
    expect(estimate['C1']!.score, 56);
    expect(estimate['课程乙']!.score, 0);

    final taken = {for (final c in takenCoursesFromGradesBox(box)) c.name: c};
    expect(taken.keys, unorderedEquals(['课程甲', '课程乙', '军事训练']));
    expect(taken['课程甲']!.earned, 2);
    expect(taken['课程甲']!.semester, '251');
    expect(taken['课程乙']!.code, isEmpty);
    expect(taken['课程乙']!.score, isNull);

    final failed = failedGradesFromBox(box);
    expect(failed.map((g) => (g.code, g.semester)), [('C1', '252'), ('C1', '252')]);
    expect(readFailedGrades(box).available, isTrue);
  });

  test('挂科快照区分确认无挂科与无可用缓存', () async {
    await box.put('grades|valid-empty', jsonEncode(const GradesResult(grades: []).toMap()));
    expect(readFailedGrades(box).available, isTrue);
    expect(readFailedGrades(box).records, isEmpty);
    expect(readFailedGrades(null).available, isFalse);

    await box.clear();
    await box.put('grades|broken', '{');
    expect(readFailedGrades(box).available, isFalse);
  });

  test('跳过坏副本，保留原来的日志计数和缺箱行为', () async {
    await box.put('grades|broken', '{');
    await box.put('grades|wrongShape', '[]');
    await box.put('grades|wrongRow', '{"grades":[42]}');
    await box.put('grades|good', jsonEncode(GradesResult(grades: [
      _grade('C1', '课程甲', '0', '50', '251'),
    ]).toMap()));

    final logs = <String>[];
    final original = debugPrint;
    final originalAppLog = appLogHandler;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    appLogHandler = logs.add;
    try {
      expect(gePriorGradesFromBox(box).single.courseName, '课程甲');
      expect(takenCoursesFromGradesBox(box).single.name, '课程甲');
      expect(failedGradesFromBox(box).single.name, '课程甲');
      expect(gePriorGradesFromBox(null), isEmpty);
      expect(takenCoursesFromGradesBox(null), isEmpty);
      expect(failedGradesFromBox(null), isEmpty);
    } finally {
      debugPrint = original;
      appLogHandler = originalAppLog;
    }
    for (final tag in ['score_estimate', 'graduation_credits', 'failed_grades']) {
      final errors = logs.where((line) => line.startsWith('[$tag] 成绩缓存副本解析失败'));
      expect(errors, hasLength(2));
      expect(errors.any((line) => line.contains('grades|broken')), isTrue);
      expect(errors.any((line) => line.contains('grades|wrongRow')), isTrue);
    }
    expect(logs.any((line) => line.contains('3 份副本解析失败')), isTrue);
  });
}
