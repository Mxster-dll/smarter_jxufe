/// Flutter-free persistence contract shared by GUI estimate editing and kernel reads.
library;

import 'dart:convert';

import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';

const String ticeEstimateBoxName = 'ticeEstimates';
const String ticeEstimateStateKey = 'state';

String ticeEstimateEntryKey(String studentNumber, int year, TiceItemKind kind) =>
    studentNumber + '|' + year.toString() + '|' + kind.name;

/// 单项估分（GUI 与 CLI 共用的纯 Dart 模型）。
class TiceEstimate {
  const TiceEstimate({this.raw, this.score});

  final double? raw;
  final double? score;

  bool get isEmpty => raw == null && score == null;

  Map<String, Object?> toJson() => {'r': raw, 's': score};

  static TiceEstimate? fromJson(Object? value) {
    if (value is! Map) return null;

    double? finiteNumber(Object? candidate) {
      if (candidate is! num) return null;
      final value = candidate.toDouble();
      return value.isFinite ? value : null;
    }

    final estimate = TiceEstimate(
      raw: finiteNumber(value['r']),
      score: finiteNumber(value['s']),
    );
    return estimate.isEmpty ? null : estimate;
  }

  @override
  bool operator ==(Object other) =>
      other is TiceEstimate && other.raw == raw && other.score == score;

  @override
  int get hashCode => Object.hash(raw, score);
}

Map<String, TiceEstimate> ticeEstimatesFromJson(String? raw) {
  if (raw == null || raw.isEmpty) return <String, TiceEstimate>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return <String, TiceEstimate>{};
    final entries = <String, TiceEstimate>{};
    for (final entry in decoded.entries) {
      final key = entry.key.toString();
      final estimate = TiceEstimate.fromJson(entry.value);
      if (estimate != null) entries[key] = estimate;
    }
    return entries;
  } on FormatException {
    return <String, TiceEstimate>{};
  }
}

String ticeEstimatesToJson(Map<String, TiceEstimate> entries) => jsonEncode({
      for (final entry in entries.entries) entry.key: entry.value.toJson(),
    });

Map<TiceItemKind, TiceEstimate> ticeEstimatesForYear(
  Map<String, TiceEstimate> entries, {
  required String studentNumber,
  required int year,
}) {
  final prefix = studentNumber + '|' + year.toString() + '|';
  final result = <TiceItemKind, TiceEstimate>{};
  for (final entry in entries.entries) {
    if (!entry.key.startsWith(prefix)) continue;
    final kindName = entry.key.substring(prefix.length);
    for (final kind in TiceItemKind.values) {
      if (kind.name == kindName) {
        result[kind] = entry.value;
        break;
      }
    }
  }
  return result;
}

Map<TiceItemKind, TiceEstimate> ticeEstimatesForYearFromJson(
  String? raw, {
  required String studentNumber,
  required int year,
}) => ticeEstimatesForYear(
      ticeEstimatesFromJson(raw),
      studentNumber: studentNumber,
      year: year,
    );

Map<TiceItemKind, double> ticeEstimateScoresFromJson(
  String? raw, {
  required String studentNumber,
  required int year,
}) {
  if (studentNumber.isEmpty) return const {};
  final estimates = ticeEstimatesForYearFromJson(
    raw,
    studentNumber: studentNumber,
    year: year,
  );
  return {
    for (final entry in estimates.entries)
      if (entry.value.score != null) entry.key: entry.value.score!,
  };
}
