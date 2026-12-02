/// 分数估计 · 各分项占总评的比例，GUI 和 CLI 共用。
import 'ge_format.dart';
import 'ge_models.dart';

/// 分段类型。
enum GeRatioSegmentKind {
  /// 平时分的一个分项（按分值上限切分平时段）。
  part,

  /// 期末成绩。
  finalScore,
}

/// 构成占比条里的一段。
class GeRatioSegment {
  /// 标注文字，如「考勤 5」「期末 70%」。
  final String label;

  /// 占整条宽度的比例（0~1）；各段之和恒为 1。
  final double fraction;

  final GeRatioSegmentKind kind;

  /// 对应 [GeCourse.parts] 的下标；期末段与「待配置」段为 -1。
  final int partIndex;

  /// 平时占比 > 0 但没有可用分项（未配置，或各分项分值上限合计为 0）。
  final bool pending;

  const GeRatioSegment({
    required this.label,
    required this.fraction,
    required this.kind,
    this.partIndex = -1,
    this.pending = false,
  });

  bool get isPart => kind == GeRatioSegmentKind.part;

  @override
  String toString() =>
      'GeRatioSegment($label, ${(fraction * 100).toStringAsFixed(2)}%, '
      '${kind.name}${pending ? ', pending' : ''})';
}

/// 按 [dailyPercent] 与各分项 [GePart.cap] 切分构成占比。
///
/// - 平时占比 > 0 且至少一个分项有正分值 → 平时段按分值上限切成 N 段；
/// - 平时占比 > 0 但无可用分项 → 一整段「待配置」；
/// - 平时占比 = 0 / 期末占比 = 0 时对应那一段不出现（合计恒为 100%）。
List<GeRatioSegment> geRatioSegments({
  required List<GePart> parts,
  required double dailyPercent,
}) {
  final dp = (dailyPercent.isFinite ? dailyPercent : 30.0).clamp(0.0, 100.0);
  final dpFraction = dp / 100;
  final segments = <GeRatioSegment>[];

  if (dpFraction > 0) {
    final caps = [
      for (final p in parts) (p.cap.isFinite && p.cap > 0) ? p.cap : 0.0,
    ];
    final total = caps.fold<double>(0, (a, b) => a + b);
    if (total <= 0) {
      segments.add(
        GeRatioSegment(
          label: '平时 ${geFmt(dp)}% · 待配置分项',
          fraction: dpFraction,
          kind: GeRatioSegmentKind.part,
          pending: true,
        ),
      );
    } else {
      for (var i = 0; i < parts.length; i++) {
        if (caps[i] <= 0) continue;
        final name = parts[i].name.trim();
        segments.add(
          GeRatioSegment(
            label:
                '${name.isEmpty ? '分项 ${i + 1}' : name} ${geFmt(parts[i].cap)}',
            fraction: dpFraction * caps[i] / total,
            kind: GeRatioSegmentKind.part,
            partIndex: i,
          ),
        );
      }
    }
  }

  if (dpFraction < 1) {
    segments.add(
      GeRatioSegment(
        label: '期末 ${geFmt(100 - dp)}%',
        fraction: 1 - dpFraction,
        kind: GeRatioSegmentKind.finalScore,
      ),
    );
  }

  return segments;
}
