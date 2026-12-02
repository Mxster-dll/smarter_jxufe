/// 分数估计 · 总加权平均汇总（列表页与课程详情页共用同一口径）。
///
/// 口径（与成绩页一致，勿在界面层各自实现）：
/// - **教务已出成绩全量计入**（按成绩页排除名单过滤后的全部课程，含往期学期）；
/// - 本模块课程与教务同名时由真实成绩计入，不重复；
/// - 未填期末 / 学分为 0 的课程不计入，但计入 [GeSummaryData.pendingCount]；
/// - 估计侧学分按**本专业培养方案优先**（[geEffectiveCredits]），未匹配回退课程自身学分。
library;

import '../domain/ge_engine.dart';
import '../domain/ge_models.dart';
import 'ge_curriculum.dart';
import 'ge_prior_grades.dart';

/// 汇总结果。
class GeSummaryData {
  /// 学分加权汇总（平均分、参与构成、逐课贡献）。
  final GeWeightedSummary summary;

  /// 本模块中「未计入合计」的课程数：未填期末，或学分为 0。
  final int pendingCount;

  /// 与输入课程同序的展示分数及其来源。
  final List<GeCourseScore> scores;

  /// 仅在指定且找到课程时返回，用于课程详情。
  final GeCourseWeightImpact? courseImpact;

  const GeSummaryData({required this.summary, required this.scores,
    this.pendingCount = 0, this.courseImpact});
}

enum GeScoreKind { grades, estimate, pending }
enum GeCreditsSource { grades, curriculum, course }
enum GePendingReason { noCredits, noFinal }
enum GeCourseWeightExclusion { actualGrade, noCredits, noFinal }

class GeCourseWeightImpact {
  final double? withCourseAverage;
  final double? withoutCourseAverage;
  final GeCourseWeightExclusion? exclusion;

  const GeCourseWeightImpact({required this.withCourseAverage,
    this.withoutCourseAverage, this.exclusion});

  double? get delta {
    final withCourse = withCourseAverage;
    final withoutCourse = withoutCourseAverage;
    return withCourse == null || withoutCourse == null
        ? null : withCourse - withoutCourse;
  }
}

class GeCourseScore {
  final GeScoreKind kind;
  final double? total;
  final GeCalc calculation;
  final double credits;
  final GeCreditsSource creditsSource;
  /// 培养方案匹配值；即使教务学分已覆盖加权值，详情仍要展示。
  final double? planCredits;
  final double contribution;
  final GePendingReason? pendingReason;

  const GeCourseScore({required this.kind, required this.total,
    required this.calculation, required this.credits,
    required this.creditsSource, this.planCredits, this.contribution = 0,
    this.pendingReason});

  double get score => total ?? calculation.dailyContrib;
}

/// 计算总加权平均（列表页顶部汇总卡 / 详情页汇总卡 / 未来他处一律走这里）。
GeSummaryData geSummarize({
  required List<GePriorGrade> prior,
  required List<GeCourse> courses,
  GeCurriculumIndex index = const GeCurriculumIndex.empty(),
  String? compareCourseId,
}) {
  final summary = geWeightedSummary(
    geMergeWeightItems(
      priorItems: [
        for (final p in prior)
          GeWeightItem(
            name: p.courseName,
            score: p.score,
            credits: p.credits,
            fromGrades: true,
          ),
      ],
      courses: [
        for (final c in courses)
          c.copyWith(credits: geEffectiveCredits(index, c).credits),
      ],
    ),
  );

  // 与 geMergeWeightItems 的排除条件保持一致（同名由教务成绩计入 → 不算未计入）。
  final byName = {for (final p in prior) p.courseName.trim(): p};
  final scores = [for (final c in courses) _scoreOf(c, byName[c.name.trim()], index, summary)];
  GeCourseWeightImpact? courseImpact;
  if (compareCourseId != null) {
    final courseIndex = courses.indexWhere((course) => course.id == compareCourseId);
    if (courseIndex >= 0) {
      final score = scores[courseIndex];
      final exclusion = switch (score.kind) {
        GeScoreKind.grades => GeCourseWeightExclusion.actualGrade,
        GeScoreKind.pending => score.pendingReason == GePendingReason.noCredits
            ? GeCourseWeightExclusion.noCredits : GeCourseWeightExclusion.noFinal,
        GeScoreKind.estimate => null,
      };
      courseImpact = GeCourseWeightImpact(
        withCourseAverage: summary.average,
        withoutCourseAverage: exclusion != null ? null : geSummarize(
          prior: prior,
          courses: [for (final course in courses) if (course.id != compareCourseId) course],
          index: index,
        ).summary.average,
        exclusion: exclusion,
      );
    }
  }
  return GeSummaryData(
    summary: summary,
    scores: List.unmodifiable(scores),
    pendingCount: scores.where((s) => s.kind == GeScoreKind.pending).length,
    courseImpact: courseImpact,
  );
}

GeCourseScore _scoreOf(GeCourse course, GePriorGrade? grade,
    GeCurriculumIndex index, GeWeightedSummary summary) {
  final calculation = geCalc(course);
  final effective = geEffectiveCredits(index, course);
  final planCredits = effective.fromCurriculum ? effective.credits : null;
  if (grade != null) {
    return GeCourseScore(kind: GeScoreKind.grades, total: grade.score,
      calculation: calculation, credits: grade.credits,
      creditsSource: GeCreditsSource.grades,
      planCredits: planCredits,
      contribution: summary.contribution(GeWeightItem(name: course.name,
        score: grade.score, credits: grade.credits, fromGrades: true)));
  }
  final credits = effective.credits;
  final source = effective.fromCurriculum ? GeCreditsSource.curriculum : GeCreditsSource.course;
  final total = geTotalWithFinal(calculation, course.finalScore);
  if (total == null || credits <= 0) {
    return GeCourseScore(kind: GeScoreKind.pending, total: null,
      calculation: calculation, credits: credits, creditsSource: source,
      planCredits: planCredits,
      pendingReason: credits <= 0 ? GePendingReason.noCredits : GePendingReason.noFinal);
  }
  return GeCourseScore(kind: GeScoreKind.estimate, total: total,
    calculation: calculation, credits: credits, creditsSource: source,
    planCredits: planCredits,
    contribution: summary.contribution(GeWeightItem(name: course.name,
      score: total, credits: credits)));
}
