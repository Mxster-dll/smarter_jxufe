import 'package:smarter_jxufe/features/data_center/domain/dzj_peer.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';

/// 成绩页的课程加权（全部学年）排名口径，不用于其他加权类型。
class GradeRankings {
  GradeRankings(
    WeightedGrade? grade, {
    Map<String, int> peerCounts = const {},
    int? gradeCollegeCount,
  }) : classGroup = GradeRanking._(
         grade?.classRank ?? 0, peerCounts[DzjPeerDimension.classGroup.key], 46,
       ),
       major = GradeRanking._(
         grade?.majorRank ?? 0, peerCounts[DzjPeerDimension.major.key], 199,
       ),
       gradeCollege = GradeRanking._(grade?.gradeRank ?? 0, gradeCollegeCount, 7902);

  static final peerCountKeys = Set<String>.unmodifiable({
    DzjPeerDimension.classGroup.key,
    DzjPeerDimension.major.key,
  });

  final GradeRanking classGroup;
  final GradeRanking major;
  final GradeRanking gradeCollege;

  Iterable<GradeRanking> get entries => [classGroup, major, gradeCollege];
}

class GradeRanking {
  GradeRanking._(this.rank, int? count, int fallback)
    : usesFallback = count == null || count <= 0,
      total = count != null && count > 0 ? count : fallback;

  final int rank;
  final int total;
  final bool usesFallback;

  double get ratio => rank / total;
  String get percentText => (ratio * 100).toStringAsFixed(1);
}
