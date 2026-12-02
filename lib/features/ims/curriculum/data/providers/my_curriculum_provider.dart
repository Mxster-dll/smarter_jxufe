/// 本专业课程链路：学籍 → 学院 → 专业 → 培养方案。
///
/// 定位规则由 [resolveMyPlanKey] 统一实现，实践环节、成绩、AI 与 CLI 共用。
library;

import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/college/data/providers/college_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/my_plan_lookup.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/curriculum_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/major/data/providers/major_repository_provider.dart';

/// 本机缓存的学籍（离线；没有就 null）。
final myStudentInfoProvider = FutureProvider<StudentInfo?>((ref) async {
  try {
    return await _readStudentInfo(ref);
  } catch (_) {
    return null;
  }
});

/// 本专业培养方案（拿不到就是 null）。
final myCurriculumProvider = FutureProvider<Curriculum?>((ref) async {
  try {
    final key = await ref.watch(myPlanKeyProvider.future);
    final result = await _loadCurriculumForKey(ref, key);
    return result?.fold((_) => null, (c) => c);
  } catch (_) {
    return null;
  }
});

/// 学籍上的入学年级（培养方案年份 / 通识课程库适用表都按它选）。
final myCohortProvider = FutureProvider<int?>((ref) async {
  final si = await ref.watch(myStudentInfoProvider.future);
  return int.tryParse(si?.enrollYear.trim() ?? '');
});

/// 「本专业」的定位三元组：入学年 + 学院 + 专业（都已按名字在教务列表里对上号）。
final myPlanKeyProvider = FutureProvider<CurriculumKey?>((ref) async {
  try {
    final student = await ref.watch(myStudentInfoProvider.future);
    return await _resolveKey(ref, student);
  } catch (_) {
    return null;
  }
});

/// 重新读当前学籍并查询培养方案，供各自可刷新的 provider 复用。
/// null = 未定位到专业；Left = 已定位，但取表失败。仓库装配异常照常抛出。
Future<Either<Failure, Curriculum>?> loadMyCurriculum(Ref ref) async {
  final student = await _readStudentInfo(ref);
  final key = await _resolveKey(ref, student);
  return _loadCurriculumForKey(ref, key);
}

Future<StudentInfo?> _readStudentInfo(Ref ref) async {
  final repo = await ref.watch(studentInfoRepositoryProvider.future);
  return repo.getCachedStudentInfo().fold((_) => null, (i) => i);
}

Future<CurriculumKey?> _resolveKey(Ref ref, StudentInfo? student) =>
    resolveMyPlanKey(
      student,
      loadColleges: () async {
        final repo = await ref.watch(collegeRepositoryProvider.future);
        return repo.getAllCollege();
      },
      loadMajors: (college, year) async {
        final repo = await ref.watch(majorRepositoryProvider.future);
        return repo.getAllMajorIn(college, year: year);
      },
    );

Future<Either<Failure, Curriculum>?> _loadCurriculumForKey(
  Ref ref,
  CurriculumKey? key,
) async {
  if (key == null) return null;
  final repo = await ref.watch(curriculumRepositoryProvider.future);
  return repo.getCurriculumIn(key.year, key.college, key.major);
}
