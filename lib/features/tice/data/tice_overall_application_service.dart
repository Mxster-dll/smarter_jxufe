/// Shared GUI/CLI read and projection for the four-year fitness graduation score.
library;

import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/tice_item_readings.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_overall.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_student_profile.dart';

typedef TiceEstimateScoresReader = Future<Map<TiceItemKind, double>> Function(
  String studentNumber,
  int year,
);

/// The four test years shown by the GUI: first three study years plus the
/// graduation year. Missing enrolment year follows the GUI's current-year fallback.
List<int> ticeOverallRunYears({
  required int? enrollYear,
  required int studyYears,
  required int currentYear,
}) {
  if (enrollYear == null) {
    return [currentYear - 3, currentYear - 2, currentYear - 1, currentYear];
  }
  final fourth = enrollYear + studyYears - 1;
  return [
    enrollYear,
    enrollYear + 1,
    enrollYear + 2,
    fourth < enrollYear + 3 ? enrollYear + 3 : fourth,
  ];
}

int ticeDefaultTestYear(List<int> runYears, int currentYear) =>
    currentYear <= runYears.last ? currentYear : runYears.last;

class TiceOverallReadResult {
  const TiceOverallReadResult({
    required this.years,
    required this.results,
    required this.overall,
  });

  final List<int> years;
  final Map<int, TiceResult> results;
  final TiceOverall overall;

  String? get notice {
    for (final result in results.values) {
      if (result.isNotice) return result.message;
    }
    return null;
  }
}

class TiceOverallApplicationService {
  const TiceOverallApplicationService({
    required Future<Map<int, TiceResult>> Function(List<int> years) readResults,
    required TiceEstimateScoresReader readEstimateScores,
  }) : _readResults = readResults,
       _readEstimateScores = readEstimateScores;

  final Future<Map<int, TiceResult>> Function(List<int> years) _readResults;
  final TiceEstimateScoresReader _readEstimateScores;

  Future<TiceOverallReadResult> read({
    required TiceStudentProfile profile,
    required int currentYear,
  }) async {
    final years = ticeOverallRunYears(
      enrollYear: profile.enrollYear,
      studyYears: profile.studyYears,
      currentYear: currentYear,
    );
    final results = await _readResults(years);
    final runs = <TiceScoreRun>[];
    for (final year in years) {
      final actual = ticeYearResultOf(results, year);
      final estimates = await _readEstimateScores(profile.stuNum, year);
      runs.add(
        ticeScoreRunFromResult(year: year, actual: actual, estimates: estimates),
      );
    }
    return TiceOverallReadResult(
      years: List.unmodifiable(years),
      results: Map.unmodifiable(results),
      overall: TiceOverall(runs: List.unmodifiable(runs)),
    );
  }
}

/// The latest request can return several years in one response. When a year
/// was not queried separately, only an exact match from that batch counts.
TiceYearResult? ticeYearResultOf(Map<int, TiceResult> results, int year) {
  final direct = results[year];
  final exact = direct?.ok == true ? direct!.resultForYear(year) : null;
  if (exact != null) return exact;
  for (final result in results.values) {
    if (!result.ok || identical(result, direct)) continue;
    final row = result.resultForYear(year);
    if (row != null) return row;
  }
  return null;
}

TiceScoreRun ticeScoreRunFromResult({
  required int year,
  required TiceYearResult? actual,
  required Map<TiceItemKind, double> estimates,
}) {
  final actualByKind = <TiceItemKind, TiceItem>{};
  for (final item in actual?.items ?? const <TiceItem>[]) {
    final kind = ticeItemKindOf(code: item.code, name: item.name);
    if (kind != null) actualByKind[kind] = item;
  }
  final scores = <TiceItemKind, double>{};
  for (final kind in TiceItemKind.values) {
    final estimated = estimates[kind];
    final actualScore = parseTiceScore(actualByKind[kind]?.score ?? '');
    final score = estimated ?? actualScore;
    if (score != null && score.isFinite) scores[kind] = score;
  }
  return TiceScoreRun(
    year: year,
    actualTotal: actual?.totalScore,
    actualGrade: actual?.totalGrade ?? '',
    projectedTotal: ticeWeightedTotal(scores),
    scoredItems: scores.length,
    estimatedItems: estimates.values.where((score) => score.isFinite).length,
  );
}
