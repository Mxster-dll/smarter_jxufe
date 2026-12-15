import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';

/// The grade details page, distinct from the home page's grade card.
class TsgxsGradeDisplay {
  const TsgxsGradeDisplay(this.report);

  static const title = '我的成绩';
  static const currentTitle = '本次成绩';
  static const columns = ['考试时间', '闯关用时', '分数'];

  final TsgxsGradeReport report;

  bool get isEmpty => report.cardState == TsgxsGradeCardState.empty;
  String? get emptyMessage => isEmpty ? '暂无成绩记录' : null;
  String? get currentEmptyMessage =>
      !isEmpty && report.current == null ? '暂无本次成绩' : null;
  String? get historyTitle => report.history.isEmpty ? null : '考试记录';
  String? get notice =>
      isEmpty ? null : '成绩由平台按最高分保留;未通过考试不出现在排行榜中。';

  static List<String> cells(TsgxsGrade grade) =>
      [grade.examTime, grade.elapsed, grade.score];
}
