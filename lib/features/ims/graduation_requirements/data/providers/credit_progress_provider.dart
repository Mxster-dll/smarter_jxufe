/// Riverpod 适配：保留 GUI 的刷新依赖，计算与降级由共享用例负责。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/my_curriculum_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/my_practice_curriculum_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/grades_box_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/presentation/grades_screen.dart'
    show gradesProvider;
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/grades_cache_reader.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/providers/general_education_catalog_provider.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/presentation/graduation_requirements_screen.dart'
    show graduationRequirementsProvider;
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

export 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart'
    show GraduationCreditReport;

final currentSchoolTermProvider = Provider<({int xn, int xq})>(
  (ref) => currentSchoolTerm(
    DateTime.now(),
    terms: ref.watch(offlineSemesterTermsProvider),
  ),
);

final graduationTakenCoursesProvider = FutureProvider<List<TakenCourse>>((ref) async {
  return loadGraduationTakenCourses(
    cohort: await ref.watch(myCohortProvider.future),
    loadGrades: (params) => ref.watch(gradesProvider(params).future),
    loadCachedCourses: () async => takenCoursesFromGradesBox(
      await ref.watch(gradesBoxProvider.future),
    ),
  );
});

final graduationInProgressProvider = FutureProvider<List<TakenCourse>>((ref) async {
  final account = ref.watch(currentAccountProvider);
  final term = ref.watch(currentSchoolTermProvider);
  final taken = await ref.watch(graduationTakenCoursesProvider.future);
  return AppKernel.instance.graduationInProgress(
    account: account, term: term, taken: taken,
  );
});

final graduationCreditReportProvider = FutureProvider<GraduationCreditReport>((ref) {
  return loadGraduationCreditReport(
    requirements: () => ref.watch(graduationRequirementsProvider.future),
    curriculum: () => ref.watch(myCurriculumProvider.future),
    practice: () => ref.watch(myPracticeCurriculumProvider.future),
    cohort: () => ref.watch(myCohortProvider.future),
    catalog: () => ref.watch(generalEducationCatalogProvider.future),
    taken: () => ref.watch(graduationTakenCoursesProvider.future),
    inProgress: () => ref.watch(graduationInProgressProvider.future),
  );
});
