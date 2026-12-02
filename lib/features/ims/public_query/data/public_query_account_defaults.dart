import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

/// Only project the fields used to match public-query options.
PublicQueryAccountProfile publicQueryProfileFromCache(
  StudentInfo? info, {
  required String campusName,
}) => PublicQueryAccountProfile(
  enrollYear: info?.enrollYear ?? '',
  college: info?.college ?? '',
  major: info?.major ?? '',
  className: info?.className ?? '',
  campusName: campusName,
);

/// Resolve the GUI's account defaults from the same selector options in both
/// frontends. A class code must be paired with the campus that returned it.
Future<PublicQueryAccountDefaults> loadPublicQueryAccountDefaults({
  required PublicQueryAccountProfile profile,
  required PublicQueryTerm? term,
  required int fallbackYear,
  required Future<List<PublicQueryOption>> Function() loadCampuses,
  required Future<List<PublicQueryOption>> Function(String grade) loadColleges,
  required Future<List<PublicQueryOption>> Function(String grade, String college)
      loadMajors,
  Future<List<PublicQueryOption>> Function(PublicQueryRequest request)? loadClasses,
}) async {
  if (profile.isEmpty) return PublicQueryAccountDefaults.empty;

  final baseYear = term?.xn ?? fallbackYear;
  final grade = publicQueryGradeOf(profile.enrollYear, baseYear);
  final campuses = await loadCampuses();
  final colleges = await loadColleges(grade);
  final college = matchPublicQueryOption(colleges, profile.college);
  final majors = college == null
      ? const <PublicQueryOption>[]
      : await loadMajors(grade, college.code);
  final defaults = resolvePublicQueryAccountDefaults(
    profile: profile,
    baseYear: baseYear,
    campuses: campuses,
    colleges: colleges,
    majors: majors,
  );
  final className = normalizePublicQueryName(profile.className);
  if (loadClasses == null || term == null || className.isEmpty) return defaults;

  final preferredCampus = defaults.campus;
  for (final campus in [
    ?preferredCampus,
    ...campuses.where((option) => option.code != preferredCampus?.code),
    null,
  ]) {
    final classes = await loadClasses(PublicQueryRequest(
      kind: PublicQueryKind.klass,
      term: term,
      campusCode: campus?.code ?? '',
      departmentCode: defaults.college?.code ?? '',
      majorCode: defaults.major?.code ?? '',
      grade: grade,
      trainLevel: kPublicQueryDefaultTrainLevel,
    ));
    final matches = classes.where((option) => option.code.trim().isNotEmpty &&
        normalizePublicQueryName(option.displayName) == className);
    // Similar names are fine as search suggestions, not as an account's class.
    final klass = matches.firstOrNull;
    if (klass != null && matches.every((option) => option.code == klass.code)) {
      // If the match required an unfiltered list, leave the campus unset.
      return PublicQueryAccountDefaults(
        grade: grade,
        campus: campus,
        college: defaults.college,
        major: defaults.major,
        klass: klass,
      );
    }
  }
  return defaults;
}
