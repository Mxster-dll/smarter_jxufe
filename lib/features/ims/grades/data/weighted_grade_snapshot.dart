import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';

String weightedGradeSnapshotKey(String account, int typeId) => '$account:$typeId';

/// Only save the displayed aggregate and ranks, never the upstream HTML.
final weightedGradeSnapshotStore = CardSnapshotStore<WeightedGrade>(
  boxName: 'weightedGradeSnapshots',
  version: 1,
  maxAge: const Duration(hours: 24),
  encode: (grade) => {
    'grade': grade.grade,
    'classRank': grade.classRank,
    'majorRank': grade.majorRank,
    'gradeRank': grade.gradeRank,
  },
  decode: (json) {
    final grade = json['grade'];
    final classRank = json['classRank'];
    final majorRank = json['majorRank'];
    final gradeRank = json['gradeRank'];
    if (grade is! String || !isWeightedGradeScore(grade) ||
        classRank is! int || classRank < 0 ||
        majorRank is! int || majorRank < 0 ||
        gradeRank is! int || gradeRank < 0) {
      return null;
    }
    return WeightedGrade(
      grade: grade,
      classRank: classRank,
      majorRank: majorRank,
      gradeRank: gradeRank,
    );
  },
);

bool isWeightedGradeScore(String grade) {
  final score = double.tryParse(grade);
  return score != null && score.isFinite && score >= 0;
}
