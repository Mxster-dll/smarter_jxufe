import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';

void main() {
  late Directory dir;
  late Box<String> box;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('grades_best_cache_');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('grades');
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('prefers exact query, then since-enrollment, then first cached result', () async {
    const request = GradesQueryParams(enrollYear: '2024');
    const broad = GradesQueryParams(
      enrollYear: '2024',
      timeLimit: TimeLimit.sinceEnrollment,
    );
    final local = GradesLocalDataSource(box);
    final exactResult = GradesResult(grades: [
      Grade.fromMap({'courseName': 'exact'}),
    ]);
    final broadResult = GradesResult(grades: [
      Grade.fromMap({'courseName': 'broad'}),
    ]);
    await local.saveGrades(request, exactResult);
    await local.saveGrades(broad, broadResult);

    expect(local.getBestCachedGrades(request)?.result.grades.single.courseName, 'exact');

    await box.delete(GradesLocalDataSource.cacheKey(request));
    final hit = local.getBestCachedGrades(request);
    expect(hit?.key, GradesLocalDataSource.cacheKey(broad));
    expect(hit?.result.grades.single.courseName, 'broad');

    await box.delete(GradesLocalDataSource.cacheKey(broad));
    await box.put('grades|older-copy', jsonEncode(exactResult.toMap()));
    expect(local.getBestCachedGrades(request)?.key, 'grades|older-copy');
    expect(local.getBestCachedGrades(request)?.result.grades.single.courseName, 'exact');
  });

  test('returns null when no cached copy exists and rejects malformed selected data', () async {
    const request = GradesQueryParams(enrollYear: '2024');
    final local = GradesLocalDataSource(box);
    expect(local.getBestCachedGrades(request), isNull);

    await box.put('grades|corrupt', '{');
    expect(() => local.getBestCachedGrades(request), throwsFormatException);
  });
}
