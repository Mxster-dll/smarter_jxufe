import 'package:dartz/dartz.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

/// 定位本专业。学籍、学院或专业缺失时立即停止，不继续请求下一层。
/// GUI 和 CLI 各自装配仓库，但共用这里的入学年与精确名称匹配口径。
Future<CurriculumKey?> resolveMyPlanKey(
  StudentInfo? student, {
  required Future<Either<Failure, List<College>>> Function() loadColleges,
  required Future<Either<Failure, List<Major>>> Function(College, int) loadMajors,
}) async {
  if (student == null ||
      student.college.trim().isEmpty ||
      student.major.trim().isEmpty) {
    return null;
  }
  final year = int.tryParse(student.enrollYear.trim());
  if (year == null) return null;

  final colleges = (await loadColleges()).fold((_) => null, (rows) => rows);
  if (colleges == null) return null;
  for (final college in colleges) {
    if (college.name != student.college) continue;

    final majors = (await loadMajors(college, year)).fold(
      (_) => null,
      (rows) => rows,
    );
    if (majors == null) return null;
    for (final major in majors) {
      if (major.name == student.major) {
        return CurriculumKey(year: year, college: college, major: major);
      }
    }
    return null;
  }
  return null;
}
