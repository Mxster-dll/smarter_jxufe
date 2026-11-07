import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';

/// 体测页要用的学籍信息（一次取齐，别为了三个字段拉三遍学生信息）。
class TiceStudentProfile {
  const TiceStudentProfile({
    required this.stuNum,
    this.enrollYear,
    this.sex,
    this.studyYears = 4,
  });

  /// 体测库的学号（= 教务的 7 位学号，不是登录账号）。
  final String stuNum;

  /// 入学年份（`rxnj`）；取不到 → null（页面回退固定窗口）。
  final int? enrollYear;

  /// 性别（`xb`）；取不到 → null（表按男生算，界面另行说明）。
  final TiceSex? sex;

  /// 学制年数（`xz`）；取不到按 4 年。
  final int studyYears;
}

/// 解析体测页要用的学籍信息。
///
/// 登录账号（一卡通/统一身份号）≠ 体测库学号：优先取教务学生信息中的
/// 7 位学号（登录成功时已拉取缓存），不可用时回退登录账号，均无则返回空串。
Future<TiceStudentProfile> resolveTiceProfile(WidgetRef ref) async {
  var stuNum = '';
  int? enrollYear;
  TiceSex? sex;
  var studyYears = 4;
  try {
    final repo = await ref.read(studentInfoRepositoryProvider.future);
    final result = await repo.getStudentInfo(forceRefresh: false);
    result.fold((_) {}, (info) {
      stuNum = info.studentId.trim();
      final year = int.tryParse(info.enrollYear.trim());
      if (year != null && year > 0) enrollYear = year;
      sex = TiceSex.parse(info.gender);
      final years = int.tryParse(info.studyYears.trim());
      if (years != null && years >= 3 && years <= 8) studyYears = years;
    });
  } catch (_) {
    // 学生信息不可用（未登录 IMS 等）→ 走兜底
  }
  if (stuNum.isEmpty) stuNum = ref.read(currentAccountProvider);
  return TiceStudentProfile(
    stuNum: stuNum,
    enrollYear: enrollYear,
    sex: sex,
    studyYears: studyYears,
  );
}

/// 解析体测查询用的学号（兼容旧调用点）。
Future<String> resolveTiceStuNum(WidgetRef ref) async =>
    (await resolveTiceProfile(ref)).stuNum;

/// 解析体测可查起始学年（入学年份，教务字段 rxnj），解析失败返回 null。
///
/// 体测只在入学后存在，年度切换条应从入学年显示到今年，而非固定窗口。
Future<int?> resolveTiceEnrollYear(WidgetRef ref) async =>
    (await resolveTiceProfile(ref)).enrollYear;
