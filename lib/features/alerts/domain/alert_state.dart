/// 「通知与预警」的**运行账本**（余量历史 + 已提醒标记 + 成绩账本）。
///
/// 照 `chaoxingNoticePushState` 那套写法（§46）：
/// - **上限条数 + 容错**（脏存档只影响它自己那个字段，不让页面崩）；
/// - **换账号整份重置**（[alertStateForAccount]）—— 否则新账号会继承上一个账号的
///   「已播种」标记，把它的历史成绩一次性推出来（⑦ 的边界口径）。
///
/// ⚠ 账本按平台分开存（**结构性差别，不是重复实现**）：Android 后台那趟跑在另一个
/// isolate 里，账本放原生 SharedPreferences；桌面端在主 isolate，直接落 Hive。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';

/// 一次电费余量采样（后台那趟每 16 分钟记一笔）。
class ElectricitySample {
  const ElectricitySample({required this.at, required this.balance});

  final DateTime at;

  /// 余量（度）。
  final double balance;

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'balance': balance,
  };

  static ElectricitySample? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse(raw['at']?.toString() ?? '');
    final balance = raw['balance'];
    if (at == null || balance is! num || !balance.toDouble().isFinite) {
      return null;
    }
    return ElectricitySample(at: at, balance: balance.toDouble());
  }

  @override
  String toString() => 'ElectricitySample(${at.toIso8601String()}, $balance)';
}

/// 「通知与预警」的账本。
class AlertState {
  const AlertState({
    this.account = '',
    this.electricitySamples = const [],
    this.electricityAlerted = false,
    this.netFeeAlertedFor = '',
    this.gradeNames = const [],
    this.gradeSeeded = false,
    this.lastCheckAt,
    this.lastResult = '',
    this.electricityStatus = '',
    this.netFeeStatus = '',
    this.gradeStatus = '',
  });

  /// 账本归属的账号（学号）：换了账号整份重置。
  final String account;

  /// 电费余量历史（**旧 → 新**，有上限）。
  final List<ElectricitySample> electricitySamples;

  /// 电费是不是已经提醒过（同一档位不重复轰炸）。
  ///
  /// 余量回到阈值 + 滞回带以上（= 充过值）时清掉，之后再跌破**允许再推一条**。
  final bool electricityAlerted;

  /// 网费「已经提醒过哪个到期日」（`yyyy-MM-dd`）。
  ///
  /// 用到期日当键：续费后到期日变了 → 自动重新允许提醒；同一天不重复推。
  final String netFeeAlertedFor;

  /// 成绩账本 = **上一次看到的课程集合**（不是并集）。
  ///
  /// 用「当前集合」而不是并集：撤回一门课就把它从账本里去掉，它**再出现**时
  /// 才算「新出成绩」（并集会让重修刷分那次静默吞掉）。
  final List<String> gradeNames;

  /// 是否已经「播种」过：**首轮只记账、一条都不推**（⑦ 拍板，同 §46 口径）。
  final bool gradeSeeded;

  /// 上一次真的检查完的时刻。
  final DateTime? lastCheckAt;

  /// 上一次的结果文案（设置页状态行，**不含任何凭据**）。
  final String lastResult;

  /// 三类各自的**状态行**（上一次检查的判据与结果，设置页逐行显示）。
  ///
  /// 存在账本里而不是页面现算：页面拿不到「后台那趟看到的余量与日均」
  /// （那是另一个 isolate 的取数结果），照实回显比在页面上猜一个数字诚实。
  final String electricityStatus;
  final String netFeeStatus;
  final String gradeStatus;

  AlertState copyWith({
    String? account,
    List<ElectricitySample>? electricitySamples,
    bool? electricityAlerted,
    String? netFeeAlertedFor,
    List<String>? gradeNames,
    bool? gradeSeeded,
    DateTime? lastCheckAt,
    String? lastResult,
    String? electricityStatus,
    String? netFeeStatus,
    String? gradeStatus,
  }) => AlertState(
    account: account ?? this.account,
    electricitySamples: electricitySamples ?? this.electricitySamples,
    electricityAlerted: electricityAlerted ?? this.electricityAlerted,
    netFeeAlertedFor: netFeeAlertedFor ?? this.netFeeAlertedFor,
    gradeNames: gradeNames ?? this.gradeNames,
    gradeSeeded: gradeSeeded ?? this.gradeSeeded,
    lastCheckAt: lastCheckAt ?? this.lastCheckAt,
    lastResult: lastResult ?? this.lastResult,
    electricityStatus: electricityStatus ?? this.electricityStatus,
    netFeeStatus: netFeeStatus ?? this.netFeeStatus,
    gradeStatus: gradeStatus ?? this.gradeStatus,
  );

  Map<String, dynamic> toJson() => {
    'account': account,
    'electricitySamples': [
      for (final s in electricitySamples) s.toJson(),
    ],
    'electricityAlerted': electricityAlerted,
    'netFeeAlertedFor': netFeeAlertedFor,
    'gradeNames': gradeNames,
    'gradeSeeded': gradeSeeded,
    'lastCheckAt': lastCheckAt?.toIso8601String(),
    'lastResult': lastResult,
    'electricityStatus': electricityStatus,
    'netFeeStatus': netFeeStatus,
    'gradeStatus': gradeStatus,
  };

  /// 容错解析：每个字段各坏各的，互不牵连。
  factory AlertState.fromJson(Map<String, dynamic> json) {
    final rawSamples = json['electricitySamples'];
    final samples = <ElectricitySample>[];
    if (rawSamples is List) {
      for (final item in rawSamples) {
        final parsed = ElectricitySample.fromJson(item);
        if (parsed != null) samples.add(parsed);
      }
    }
    // 读回来也要截断：别让旧版本存下的巨型账本继续长。
    samples.sort((a, b) => a.at.compareTo(b.at));
    final trimmed = samples.length > alertElectricityMaxSamples
        ? samples.sublist(samples.length - alertElectricityMaxSamples)
        : samples;

    final rawNames = json['gradeNames'];
    final names = <String>[];
    if (rawNames is List) {
      for (final item in rawNames) {
        final text = item?.toString().trim() ?? '';
        if (text.isNotEmpty) names.add(text);
        if (names.length >= gradeAlertNamesMax) break;
      }
    }

    return AlertState(
      account: json['account']?.toString().trim() ?? '',
      electricitySamples: trimmed,
      electricityAlerted: json['electricityAlerted'] == true,
      netFeeAlertedFor: json['netFeeAlertedFor']?.toString().trim() ?? '',
      gradeNames: names,
      gradeSeeded: json['gradeSeeded'] == true,
      lastCheckAt: _date(json['lastCheckAt']),
      lastResult: json['lastResult']?.toString() ?? '',
      electricityStatus: json['electricityStatus']?.toString() ?? '',
      netFeeStatus: json['netFeeStatus']?.toString() ?? '',
      gradeStatus: json['gradeStatus']?.toString() ?? '',
    );
  }

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  @override
  String toString() =>
      'AlertState(account=$account, 样本=${electricitySamples.length}, '
      '电费已提醒=$electricityAlerted, 网费已提醒=$netFeeAlertedFor, '
      '成绩=${gradeNames.length}门/播种=$gradeSeeded, '
      'last=${lastCheckAt?.toIso8601String() ?? '—'})';
}

/// 把账本对齐到当前账号：**换了账号就整份重置**（只留账号名）。
///
/// 不重置会有两个用户看得见的后果：① 新账号的第一次检查继承上一个账号的
/// 「已播种」标记 → 它的历史成绩会被一次性推出来；② 上一个账号的余量样本会继续
/// 参与新账号的日均计算（两个宿舍的用电混在一起）。
AlertState alertStateForAccount(AlertState state, String account) {
  final key = account.trim();
  if (state.account == key) return state;
  return AlertState(account: key);
}
