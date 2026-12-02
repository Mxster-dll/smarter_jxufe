import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_exclusions.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart';

enum GradeSortColumn {
  courseCode, courseName, credit, category, nature, examType, score,
  gradePoint, creditGradePoint, contribution, semester,
}

/// The grades screen's overview and contribution column, independent of UI.
/// This is not the official transcript GPA or the legacy CLI summary.
class GradesReport {
  GradesReport(
    Iterable<Grade> grades, {
    this.practice = PracticeCourseFilter.fallback,
    Map<String, String> retakeScores = const {},
    Map<String, CourseImportance>? importance,
  }) : _retakeScores = Map.unmodifiable(retakeScores),
       _importance = Map.unmodifiable(importance ?? const {}) {
    var count = 0;
    var credits = 0.0;
    var scoreCredits = 0.0;
    var pointCredits = 0.0;
    var hasRetake = false;
    final recommendationCourses = <RecommendationCourse>[];
    for (final grade in grades) {
      hasRetake = hasRetake || simulatedScore(grade) != null;
      if (_importance.isNotEmpty) {
        // 推免按原成绩和历史排除名单算；临时重修与培养方案实践表只影响课程加权。
        recommendationCourses.add(RecommendationCourse(
          courseCode: grade.courseCode,
          courseName: grade.courseName,
          score: double.tryParse(grade.score) ?? 0,
          credits: double.tryParse(grade.credit) ?? 0,
        ));
      }
      if (_excluded(grade)) continue;
      final credit = _number(grade.credit);
      final score = _score(grade);
      count++;
      credits += credit;
      scoreCredits += score * credit;
      if (score >= 60) pointCredits += credit * (score / 10 - 5);
    }
    courseCount = count;
    this.credits = credits;
    weightedAverage = credits > 0 ? scoreCredits / credits : 0;
    gpa = credits > 0 ? pointCredits / credits : 0;
    this.hasRetake = hasRetake;
    final weighted = recommendationWeightedResultOf(
      courses: recommendationCourses, importance: _importance,
    );
    recommendation = weighted.importanceAvailable && weighted.weighted.hasData
        ? weighted.weighted : null;
  }

  final PracticeCourseFilter practice;
  final Map<String, String> _retakeScores;
  final Map<String, CourseImportance> _importance;
  late final int courseCount;
  late final double credits;
  late final double weightedAverage;
  late final double gpa;
  late final bool hasRetake;
  late final RecommendationWeighted? recommendation;

  CourseImportance? courseImportance(Grade grade) => _importance[grade.courseCode];

  static bool isValidRetakeScore(String text) => double.tryParse(text)?.isFinite ?? false;

  String? simulatedScore(Grade grade) => _retakeScores[grade.courseCode];

  String displayScore(Grade grade) => simulatedScore(grade) ?? grade.score;

  bool _excluded(Grade grade) => practice.excludes(
    code: grade.courseCode, name: grade.courseName,
  );

  static double _number(String text) {
    final value = double.tryParse(text);
    return value != null && value.isFinite ? value : 0;
  }

  double _score(Grade grade) => _number(displayScore(grade));

  double? contribution(Grade grade) => _excluded(grade)
      ? null
      : (_score(grade) - weightedAverage) * _number(grade.credit);

  /// Ties keep the source order; courses excluded from contribution sink in
  /// both directions. With no sort, the source order is unchanged.
  List<Grade> sort(List<Grade> grades, GradeSortColumn? column, {bool ascending = true}) {
    if (column == null) return grades;
    Comparable<dynamic>? key(Grade grade) => switch (column) {
      GradeSortColumn.courseCode => grade.courseCode,
      GradeSortColumn.courseName => grade.courseName,
      GradeSortColumn.credit => _number(grade.credit),
      GradeSortColumn.category => grade.category,
      GradeSortColumn.nature => grade.nature,
      GradeSortColumn.examType => grade.examType,
      GradeSortColumn.score => _score(grade),
      GradeSortColumn.gradePoint => _number(grade.gradePoint),
      GradeSortColumn.creditGradePoint => _number(grade.creditGradePoint),
      GradeSortColumn.contribution => contribution(grade),
      GradeSortColumn.semester => grade.semester,
    };
    final keyed = [for (final (i, grade) in grades.indexed) (i, grade, key(grade))];
    keyed.sort((a, b) {
      final left = a.$3;
      final right = b.$3;
      if (left == null) return right == null ? a.$1.compareTo(b.$1) : 1;
      if (right == null) return -1;
      final cmp = left.compareTo(right);
      return cmp == 0 ? a.$1.compareTo(b.$1) : (ascending ? cmp : -cmp);
    });
    return [for (final item in keyed) item.$2];
  }
}
