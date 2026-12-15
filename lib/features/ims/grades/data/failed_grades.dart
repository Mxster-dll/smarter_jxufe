import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/failed_grade.dart';

FailedGradesSnapshot readFailedGrades(Box<String>? box) {
  if (box == null) {
    return const FailedGradesSnapshot(available: false, records: []);
  }

  final source = GradesLocalDataSource(box);
  var available = false;
  final records = <FailedGrade>[];
  for (final key in source.cachedKeys) {
    final raw = box.get(key);
    if (raw == null) continue;
    try {
      final result = GradesLocalDataSource.decodeCacheValue(raw);
      available = true;
      for (final grade in result.grades) {
        final name = grade.courseName.trim();
        if (name.isEmpty) continue;
        final credit = double.tryParse(grade.credit.trim()) ?? 0;
        if (!isFailedGrade(grade)) continue;
        records.add(
          FailedGrade(
            code: grade.courseCode.trim(),
            name: name,
            credit: credit,
            score: double.tryParse(grade.score.trim()),
            semester: grade.semester,
          ),
        );
      }
    } catch (error) {
      if (error is FormatException && error.message == '顶层不是对象') {
        continue;
      }
      appLog('[failed_grades] 成绩缓存副本解析失败 <$key>：$error');
    }
  }
  records.sort((a, b) => b.semester.compareTo(a.semester));
  return FailedGradesSnapshot(
    available: available,
    records: List.unmodifiable(records),
  );
}
