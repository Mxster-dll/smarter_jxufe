import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_storage.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';

double? parseTiceScore(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}

double? parseTiceRaw(TiceItemKind kind, String text) {
  if (kind != TiceItemKind.enduranceRun) return parseTiceScore(text);
  final value = parseTiceRunSeconds(text);
  return value != null && value.isFinite ? value : null;
}

/// The seven standard items shown to the student, with estimates layered over
/// published measurements. An estimate can replace either field independently.
List<TiceItemReading> ticeItemReadings(
  TiceYearResult? actual,
  Map<TiceItemKind, TiceEstimate> estimates,
) {
  final byKind = <TiceItemKind, TiceItem>{};
  for (final item in actual?.items ?? const <TiceItem>[]) {
    final kind = ticeItemKindOf(code: item.code, name: item.name);
    if (kind != null) byKind[kind] = item;
  }
  return [
    for (final kind in TiceItemKind.values)
      TiceItemReading._(kind, byKind[kind], estimates[kind]),
  ];
}

class TiceItemReading {
  TiceItemReading._(this.kind, TiceItem? actual, this._estimate)
    : actualRaw = parseTiceRaw(kind, actual?.result ?? ''),
      actualScore = parseTiceScore(actual?.score ?? ''),
      _actualGrade = actual?.grade.trim() ?? '';

  final TiceItemKind kind;
  final double? actualRaw;
  final double? actualScore;
  final String _actualGrade;
  final TiceEstimate? _estimate;

  double? get raw => _estimate?.raw ?? actualRaw;
  double? get score => _estimate?.score ?? actualScore;
  bool get estimated => _estimate?.isEmpty == false;
  String get grade => score == null ? _actualGrade : ticeGradeText(score!);
}
