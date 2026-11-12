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
///
/// **单学年总分不是「七项固定权重、缺的项算 0」**（用户 2026-11-09：
/// 「不是固定比例计算最终成绩，而是当前成绩的加权，例如 a 0.15、b 0.25、c 0.6，
/// 只出了 a、b 时应该算 a×0.15/0.4 + b×0.25/0.4，而不是 a×0.15 + b×0.25」）
/// —— 分母只算**当前有成绩的项**的权重之和，见 [TiceScoreRun.usesProjection]。
library;

import 'tice_standard.dart';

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

  /// 一学年应有几项（7）。
  static int get itemCount => TiceItemKind.values.length;

  /// 这一学年七项都拿到分了没有。
  bool get isComplete => scoredItems >= itemCount;

  /// 还差几项（0 = 齐了）。
  int get missingItems => itemCount - scoredItems;

  /// 用哪个分参与总评。
  ///
  /// 1. 有估分 → 按估分（`projectedTotal` 本来就是「当前有成绩的项归一」）；
  /// 2. 没有官方总分 → 按当前项归一（当年还没出成绩、只估了几项）；
  /// 3. 官方总分是按**七项固定权重**算的（缺测的项按 0 计入）→ **只有七项都测了
  ///    才认它**；少一项就按当前有成绩的项归一，否则总分会被缺测项拖低
  ///    （用户 2026-11-09 拍板：`a×0.15/0.4 + b×0.25/0.4`，不是 `a×0.15 + b×0.25`）。
  bool get usesProjection =>
      projectedTotal != null &&
      (estimatedItems > 0 || actualTotal == null || !isComplete);

  /// 参与总评的那一个分数。
  double? get effective => usesProjection ? projectedTotal : actualTotal;

  /// 界面上标在分数后面的来源小字。
  String get sourceLabel {
    if (effective == null) return '未测';
    if (!usesProjection) return '实测';
    return estimatedItems > 0 ? '估分' : '折算';
  }

  /// 折算说明（只在「有实测分、但缺项导致按当前项归一」时给）。
  String? get partialHint {
    if (!usesProjection || !isPartial) return null;
    return '按已测 $scoredItems/$itemCount 项折算';
  }

  /// 有实测分但没测齐。
  bool get isPartial => hasActual && !isComplete;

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

  /// 每一次的**权重**：前三次各 1/6（三个加起来 = 50%），第四次 1/2。
  ///
  /// 用户 2026-11-11：「我们的前三个学年不是各 1/6 么，第四个学期 1/2，那么就应该
  /// 把已经出了的学年按权重加权，然后除以总权重」—— 四次全出时权重和正好 1，
  /// 回到「前三次平均 × 50% + 第四次 × 50%」；缺几次就只按已出的那几次归一，
  /// 不再因为「第四次还没测」而整张总评显示不出来。
  static int _weightUnitsAt(int index) => index < 3 ? 1 : 3;

  static double weightAt(int index) => _weightUnitsAt(index) / 6;

  /// 所有未测学年的共同最低目标分（0.1 分精度，最终总评须严格 > 50）。
  ///
  /// 已有有效成绩固定，剩余各年均取同一个目标。使用与总评同源的 1:1:1:3
  /// 整数权重求最终总评，不按「当前已出成绩的归一总评」倒推。
  /// null = 已无未测学年；结果可大于 100（需要附加分），不可钳到 100 冒充可达。
  /// 该目标仅供显示，不写入估分或 effective，也不参与当前总评。
  double? get remainingTargetScore {
    var knownSum = 0.0;
    var remainingUnits = 0;
    var totalUnits = 0;
    for (var i = 0; i < runs.length; i++) {
      final units = _weightUnitsAt(i);
      totalUnits += units;
      final value = runs[i].effective;
      if (value == null) {
        remainingUnits += units;
      } else {
        knownSum += value * units;
      }
    }
    if (remainingUnits == 0) return null;
    final requiredSum = ticeOverallPassLine * totalUnits;
    // 消除恰好 50 分时浮点求和的微小误差，避免把等于误认为超过。
    const epsilon = 1e-9;
    if (knownSum > requiredSum + epsilon) return 0;
    var tenths = ((requiredSum - knownSum) * 10 / remainingUnits).floor() + 1;
    if (tenths < 0) tenths = 0;
    while (knownSum + tenths / 10 * remainingUnits <= requiredSum + epsilon) {
      tenths++;
    }
    return tenths / 10;
  }

  /// 前三次里有成绩的年次。
  List<TiceScoreRun> get countedFirstThree =>
      firstThree.where((r) => r.effective != null).toList();

  /// 四次里有成绩的年次。
  List<TiceScoreRun> get countedRuns =>
      runs.where((r) => r.effective != null).toList();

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

  /// 四次都出成绩了没有（决定要不要标「按已出 N/4 次折算」）。
  bool get hasAllRuns =>
      runs.isNotEmpty && countedRuns.length >= runs.length;

  /// 总评 = **已出学年按各自权重加权，再除以这些权重的和**。
  ///
  /// 四次全出 → 与 `前三次平均 × 50% + 第四次 × 50%` 是同一个数（权重和 = 1）；
  /// 只出了两次 → `(s1×1/6 + s2×1/6) / (1/6 + 1/6)`；一次都没出 → null。
  double? get overall {
    var sum = 0.0;
    var weight = 0.0;
    for (var i = 0; i < runs.length; i++) {
      final value = runs[i].effective;
      if (value == null) continue;
      final w = weightAt(i);
      sum += value * w;
      weight += w;
    }
    if (weight <= 0) return null;
    return sum / weight;
  }

  /// 是否达线（< 50 分不发毕业证书）。
  bool get passed => overall != null && overall! >= ticeOverallPassLine;

  /// 折算说明：四次没出齐时告诉用户「这个总评是几次折出来的」。
  String? get coverageHint {
    if (runs.isEmpty || hasAllRuns) return null;
    return '按已出 ${countedRuns.length}/${runs.length} 次折算';
  }

  /// 还缺哪几次（用于界面提示）。
  String get missingHint {
    final missing = <String>[];
    for (var i = 0; i < runs.length; i++) {
      if (runs[i].effective == null) missing.add('第 ${i + 1} 次');
    }
    return missing.join('、');
  }
}
