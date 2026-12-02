import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

/// 年级菜单保留教务历史范围，并补上当前账号的入学年。
List<int> curriculumCohortYears(int? enrollmentYear) => [
  if (enrollmentYear != null && (enrollmentYear < 2010 || enrollmentYear > 2025))
    enrollmentYear,
  for (var year = 2025; year >= 2010; year--) year,
];

class CurriculumKey {
  final int year;
  final College college;
  final Major major;

  CurriculumKey({
    required this.year,
    required this.college,
    required this.major,
  });
}
