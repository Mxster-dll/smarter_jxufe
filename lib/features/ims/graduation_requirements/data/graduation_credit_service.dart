import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/grades_cache_reader.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/general_education_catalog.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/graduation_requirement.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';

class GraduationCreditReport {
  final GraduationCreditProgress progress;
  final GraduationRequirementsStatus? _requirementsFailure;

  const GraduationCreditReport({
    required this.progress,
    GraduationRequirementsStatus? requirementsFailure,
  }) : assert(requirementsFailure != GraduationRequirementsStatus.available &&
              requirementsFailure != GraduationRequirementsStatus.empty),
       _requirementsFailure = requirementsFailure;

  GraduationRequirementsStatus get requirementsStatus => _requirementsFailure ??
      (progress.hasElectives
          ? GraduationRequirementsStatus.available
          : GraduationRequirementsStatus.empty);

  CreditGap get gap => buildCreditGap(
    progress,
    requirementsError: _requirementsFailure != null,
  );

  /// 选课的逐门标签和缺口须用同一份报告；缺任何一项依据都不贴标签。
  ({CreditGap gap, CreditTargetResolver? targets}) get selectionCredit {
    final gap = this.gap;
    final targets = progress.targets;
    return (gap: gap, targets: gap.ready && (targets?.usable ?? false) ? targets : null);
  }
}

/// 共享用例：允许数据来源独立失败，保留还能算出的分项。
Future<GraduationCreditReport> loadGraduationCreditReport({
  required Future<List<GraduationRequirement>> Function() requirements,
  required Future<Curriculum?> Function() curriculum,
  required Future<PracticeCurriculum?> Function() practice,
  required Future<int?> Function() cohort,
  required Future<GeneralEducationCatalog> Function() catalog,
  required Future<List<TakenCourse>> Function() taken,
  required Future<List<TakenCourse>> Function() inProgress,
}) async {
  List<GraduationRequirement> rows = const [];
  GraduationRequirementsStatus? requirementsFailure;
  try {
    rows = await requirements();
  } on GraduationRequirementsReadException catch (e) {
    requirementsFailure = e.status;
  } catch (_) {
    requirementsFailure = GraduationRequirementsStatus.fetchFailed;
  }
  if (requirementsFailure != null && requirementsFailure != GraduationRequirementsStatus.cacheMiss) {
    appLog('[graduation_credits] 要求表不可用：${requirementsFailure.code}');
  }
  return GraduationCreditReport(
    progress: buildGraduationCreditProgress(
      requirements: rows,
      curriculum: await curriculum(),
      practice: await practice(),
      cohort: await cohort(),
      catalog: await catalog(),
      taken: await taken(),
      inProgress: await inProgress(),
    ),
    requirementsFailure: requirementsFailure,
  );
}

/// 优先取入学以来的正式查询；失败或空表时合并账号内的成绩缓存副本。
Future<List<TakenCourse>> loadGraduationTakenCourses({
  required int? cohort,
  required Future<GradesResult?> Function(GradesQueryParams) loadGrades,
  required Future<List<TakenCourse>> Function() loadCachedCourses,
}) async {
  if (cohort != null) {
    try {
      final result = await loadGrades(GradesQueryParams(
        enrollYear: '$cohort',
        timeLimit: TimeLimit.sinceEnrollment,
      ));
      if (result != null && result.grades.isNotEmpty) {
        return [for (final grade in result.grades) takenCourseFromGrade(grade)];
      }
    } catch (e) {
      appLog('[graduation_credits] 成绩查询失败，改读本地缓存：$e');
    }
  }
  try {
    return await loadCachedCourses();
  } catch (e) {
    appLog('[graduation_credits] 成绩缓存也不可读：$e');
    return const [];
  }
}

/// 只把当前账号课表中尚未获得学分的课程算作在修；同一门只算一次。
List<TakenCourse> graduationInProgressCourses(
  List<TakenCourse> taken,
  List<ScheduleEntry> entries,
) {
  final passedCodes = {for (final c in taken) if (c.earned > 0) c.code};
  final passedNames = {for (final c in taken) if (c.earned > 0) c.name};
  final byCourse = <String, TakenCourse>{};
  for (final entry in entries) {
    final code = entry.courseCode.trim();
    final name = entry.courseName.trim();
    if (name.isEmpty || passedNames.contains(name)) continue;
    if (code.isNotEmpty && passedCodes.contains(code)) continue;
    byCourse.putIfAbsent(code.isEmpty ? 'name:$name' : code, () => TakenCourse(
      code: code, name: name, credit: entry.credits, earned: 0, semester: '',
    ));
  }
  return byCourse.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}
