import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';

/// 学籍到体测档案的唯一映射。登录号和教务体测学号不是同一字段。
class TiceStudentProfile {
  const TiceStudentProfile({
    required this.stuNum,
    this.enrollYear,
    this.sex,
    this.studyYears = 4,
  });

  factory TiceStudentProfile.fromStudentInfo(StudentInfo info) {
    final year = int.tryParse(info.enrollYear.trim());
    final years = int.tryParse(info.studyYears.trim());
    return TiceStudentProfile(
      stuNum: info.studentId.trim(),
      enrollYear: year != null && year > 0 ? year : null,
      sex: TiceSex.parse(info.gender),
      studyYears: years != null && years >= 3 && years <= 8 ? years : 4,
    );
  }

  final String stuNum;
  final int? enrollYear;
  final TiceSex? sex;
  final int studyYears;
}
