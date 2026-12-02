import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';

/// A desktop check uses readers bound to one account for the entire run.
/// Delivery and persistence of the proposed ledger belong to the caller.
class AlertCheckReaders {
  const AlertCheckReaders({
    this.electricity,
    this.netFee,
    this.grade,
    this.rank,
    this.tice,
    this.volunteer,
  });

  final Future<ElectricityReading?> Function()? electricity;
  final Future<NetFeeReading?> Function()? netFee;
  final Future<GradeSnapshot?> Function()? grade;
  final Future<WeightedRankReading?> Function()? rank;
  final Future<TiceReading?> Function()? tice;
  final Future<double?> Function()? volunteer;

  Future<AlertCheckResult> check({
    required AlertPrefs prefs,
    required AlertState state,
    required DateTime now,
  }) async {
    final electricityReading = prefs.electricityEnabled
        ? await _read(electricity) : null;
    final netFeeReading = prefs.netFeeEnabled ? await _read(netFee) : null;
    final grades = prefs.gradeEnabled || prefs.gradeScoreEnabled
        ? await _read(grade) : null;
    return runAlertCheck(
      prefs: prefs,
      state: state,
      electricity: electricityReading,
      netFee: netFeeReading,
      gradeNames: grades?.names,
      gradeScores: grades?.scores,
      rank: prefs.rankEnabled ? await _read(rank) : null,
      tice: prefs.ticeEnabled ? await _read(tice) : null,
      volunteerHours: prefs.volunteerEnabled ? await _read(volunteer) : null,
      now: now,
    );
  }

  Future<T?> _read<T>(Future<T?> Function()? read) async {
    try {
      return await read?.call();
    } catch (e) {
      appLog('[alerts] 取数失败（${e.runtimeType}）');
      return null;
    }
  }
}
