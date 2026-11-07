/// 体测**总评成绩**（毕业口径）—— 纯 Dart，无 Flutter 依赖。
///
/// 口径（用户 2026-11-07 拍板）：
/// - 总评 = **前三个学年成绩的平均分 × 50% + 第四学年（毕业当年）成绩 × 50%**；
/// - 前三次平均是**逐次累积**的 —— 每测出一次就多算一个进平均（缺考的年次不计入，
///   不是按 0 分补位）；
/// - 总评 **< 50 分不颁发毕业证书**。
///
/// 「第四学年」= 入学年 + 学制 − 1（四年制 → 大四那年；学制取不到时按 4 年算），
/// 前三个学年 = 入学后第 1 / 2 / 3 学年。
library;

/// 毕业总评的及格线（< 50 分不发毕业证）。
const double ticeOverallPassLine = 50;

/// 单次（单学年）体测成绩。
class TiceScoreRun {
  const TiceScoreRun({
    required this.year,
    this.actualTotal,
    this.actualGrade = '',
    this.projectedTotal,
    this.scoredItems = 0,
    this.estimatedItems = 0,
  });

  /// 测试学年（起始年，如 2025 = 2025-2026 学年）。
  final int year;

  /// 接口给的官方总分（该学年有成绩时才有）。
  final double? actualTotal;

  final String actualGrade;

  /// 由分项得分按权重合出来的总分（含估分覆盖）。
  final double? projectedTotal;

  /// 有分数的项数（实测 + 估分，0~7）。
  final int scoredItems;

  /// 其中来自用户估分的项数。
  final int estimatedItems;

  bool get hasActual => actualTotal != null;

  bool get hasEstimate => estimatedItems > 0;

  /// 有估分就按估分算（用户要的是「如果这样考会怎样」），否则用官方总分。
  bool get usesProjection =>
      projectedTotal != null && (estimatedItems > 0 || actualTotal == null);

  /// 参与总评的那一个分数。
  double? get effective => usesProjection ? projectedTotal : actualTotal;

  /// 界面上标在分数后面的来源小字。
  String get sourceLabel {
    if (effective == null) return '未测';
    return usesProjection ? '估分' : '实测';
  }

  /// 半估分状态：既有实测数据、又被用户改过预想分数。
  bool get isMixed => usesProjection && hasActual;
}

/// 四次体测 + 总评。
class TiceOverall {
  const TiceOverall({required this.runs});

  /// 四次成绩，按学年升序：前三个学年 + 第四次（毕业当年）。
  final List<TiceScoreRun> runs;

  /// 前三次（最多三个学年）。
  List<TiceScoreRun> get firstThree =>
      runs.length <= 3 ? runs : runs.take(3).toList();

  /// 第四次（毕业当年）。
  TiceScoreRun? get fourth => runs.length > 3 ? runs[3] : null;

  /// 前三次里有成绩的年次。
  List<TiceScoreRun> get countedFirstThree =>
      firstThree.where((r) => r.effective != null).toList();

  /// 前三次平均（缺的年次不计入；一次都没有 → null）。
  double? get firstThreeAverage {
    final values = countedFirstThree
        .map((r) => r.effective)
        .whereType<double>()
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  /// 第四次的分数。
  double? get fourthScore => fourth?.effective;

  /// 总评 = 前三次平均 × 50% + 第四次 × 50%；缺任何一边 → null（显示「待测」）。
  double? get overall {
    final avg = firstThreeAverage;
    final last = fourthScore;
    if (avg == null || last == null) return null;
    return avg * 0.5 + last * 0.5;
  }

  /// 是否达线（< 50 分不发毕业证书）。
  bool get passed => overall != null && overall! >= ticeOverallPassLine;

  /// 还缺哪几次（用于界面提示）。
  String get missingHint {
    final missing = <String>[];
    for (var i = 0; i < firstThree.length; i++) {
      if (firstThree[i].effective == null) missing.add('第 ${i + 1} 次');
    }
    if (fourth == null) {
      missing.add('第 4 次');
    } else if (fourthScore == null) {
      missing.add('第 4 次');
    }
    return missing.join('、');
  }
}
