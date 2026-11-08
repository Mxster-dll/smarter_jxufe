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
    this.gradeScores = const {},
    this.gradeScoreSeeded = false,
    this.rankClass = 0,
    this.rankMajor = 0,
    this.rankGrade = 0,
    this.rankSeeded = false,
    this.ticeSignatures = const {},
    this.ticeSeeded = false,
    this.volunteerTotal,
    this.volunteerSeeded = false,
    this.lastCheckAt,
    this.lastResult = '',
    this.electricityStatus = '',
    this.netFeeStatus = '',
    this.gradeStatus = '',
    this.gradeScoreStatus = '',
    this.rankStatus = '',
    this.ticeStatus = '',
    this.volunteerStatus = '',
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

  /// 成绩**分数**账本 = 上一次看到的「课程名 → 分数」（含空串 = 还没录分）。
  ///
  /// 与 [gradeNames] 分开两份：一份管「新出 / 撤回」，一份管「分变了」
  /// （用户 2026-11-09 拍板要两条通知）。
  final Map<String, String> gradeScores;

  /// 分数账本是否播种过（与 [gradeSeeded] **不同步**：两个开关可能先后打开）。
  final bool gradeScoreSeeded;

  /// 加权排名账本：上一次看到的班级 / 专业 / 年级名次（`0` = 未上榜）。
  final int rankClass;
  final int rankMajor;
  final int rankGrade;

  /// 排名账本是否播种过。
  final bool rankSeeded;

  /// 体测账本 = 学年（字符串，如 `'2025'`）→ 签名（`'78.5|良好'`）。
  ///
  /// 用「签名」而不是整个对象：账本只需要「跟上次一样不一样」，
  /// 而 JSON 里一个短字符串比嵌套对象抗脏存档得多。
  final Map<String, String> ticeSignatures;

  /// 体测账本是否播种过。
  final bool ticeSeeded;

  /// 志愿时长账本 = 上一次看到的**累计认定时长**（小时）。
  final double? volunteerTotal;

  /// 志愿账本是否播种过。
  final bool volunteerSeeded;

  /// 上一次真的检查完的时刻。
  final DateTime? lastCheckAt;

  /// 上一次的结果文案（设置页状态行，**不含任何凭据**）。
  final String lastResult;

  /// 七类各自的**状态行**（上一次检查的判据与结果，设置页逐行显示）。
  ///
  /// 存在账本里而不是页面现算：页面拿不到「后台那趟看到的余量与日均」
  /// （那是另一个 isolate 的取数结果），照实回显比在页面上猜一个数字诚实。
  final String electricityStatus;
  final String netFeeStatus;
  final String gradeStatus;
  final String gradeScoreStatus;
  final String rankStatus;
  final String ticeStatus;
  final String volunteerStatus;

  AlertState copyWith({
    String? account,
    List<ElectricitySample>? electricitySamples,
    bool? electricityAlerted,
    String? netFeeAlertedFor,
    List<String>? gradeNames,
    bool? gradeSeeded,
    Map<String, String>? gradeScores,
    bool? gradeScoreSeeded,
    int? rankClass,
    int? rankMajor,
    int? rankGrade,
    bool? rankSeeded,
    Map<String, String>? ticeSignatures,
    bool? ticeSeeded,
    double? volunteerTotal,
    bool? volunteerSeeded,
    DateTime? lastCheckAt,
    String? lastResult,
    String? electricityStatus,
    String? netFeeStatus,
    String? gradeStatus,
    String? gradeScoreStatus,
    String? rankStatus,
    String? ticeStatus,
    String? volunteerStatus,
  }) => AlertState(
    account: account ?? this.account,
    electricitySamples: electricitySamples ?? this.electricitySamples,
    electricityAlerted: electricityAlerted ?? this.electricityAlerted,
    netFeeAlertedFor: netFeeAlertedFor ?? this.netFeeAlertedFor,
    gradeNames: gradeNames ?? this.gradeNames,
    gradeSeeded: gradeSeeded ?? this.gradeSeeded,
    gradeScores: gradeScores ?? this.gradeScores,
    gradeScoreSeeded: gradeScoreSeeded ?? this.gradeScoreSeeded,
    rankClass: rankClass ?? this.rankClass,
    rankMajor: rankMajor ?? this.rankMajor,
    rankGrade: rankGrade ?? this.rankGrade,
    rankSeeded: rankSeeded ?? this.rankSeeded,
    ticeSignatures: ticeSignatures ?? this.ticeSignatures,
    ticeSeeded: ticeSeeded ?? this.ticeSeeded,
    volunteerTotal: volunteerTotal ?? this.volunteerTotal,
    volunteerSeeded: volunteerSeeded ?? this.volunteerSeeded,
    lastCheckAt: lastCheckAt ?? this.lastCheckAt,
    lastResult: lastResult ?? this.lastResult,
    electricityStatus: electricityStatus ?? this.electricityStatus,
    netFeeStatus: netFeeStatus ?? this.netFeeStatus,
    gradeStatus: gradeStatus ?? this.gradeStatus,
    gradeScoreStatus: gradeScoreStatus ?? this.gradeScoreStatus,
    rankStatus: rankStatus ?? this.rankStatus,
    ticeStatus: ticeStatus ?? this.ticeStatus,
    volunteerStatus: volunteerStatus ?? this.volunteerStatus,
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
    'gradeScores': gradeScores,
    'gradeScoreSeeded': gradeScoreSeeded,
    'rankClass': rankClass,
    'rankMajor': rankMajor,
    'rankGrade': rankGrade,
    'rankSeeded': rankSeeded,
    'ticeSignatures': ticeSignatures,
    'ticeSeeded': ticeSeeded,
    'volunteerTotal': volunteerTotal,
    'volunteerSeeded': volunteerSeeded,
    'lastCheckAt': lastCheckAt?.toIso8601String(),
    'lastResult': lastResult,
    'electricityStatus': electricityStatus,
    'netFeeStatus': netFeeStatus,
    'gradeStatus': gradeStatus,
    'gradeScoreStatus': gradeScoreStatus,
    'rankStatus': rankStatus,
    'ticeStatus': ticeStatus,
    'volunteerStatus': volunteerStatus,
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

    final rawVolunteer = json['volunteerTotal'];
    return AlertState(
      account: json['account']?.toString().trim() ?? '',
      electricitySamples: trimmed,
      electricityAlerted: json['electricityAlerted'] == true,
      netFeeAlertedFor: json['netFeeAlertedFor']?.toString().trim() ?? '',
      gradeNames: names,
      gradeSeeded: json['gradeSeeded'] == true,
      gradeScores: _stringMap(json['gradeScores'], max: gradeAlertNamesMax),
      gradeScoreSeeded: json['gradeScoreSeeded'] == true,
      rankClass: _int(json['rankClass']),
      rankMajor: _int(json['rankMajor']),
      rankGrade: _int(json['rankGrade']),
      rankSeeded: json['rankSeeded'] == true,
      ticeSignatures: _stringMap(json['ticeSignatures'], max: 16),
      ticeSeeded: json['ticeSeeded'] == true,
      volunteerTotal: rawVolunteer is num && rawVolunteer.toDouble().isFinite
          ? rawVolunteer.toDouble()
          : null,
      volunteerSeeded: json['volunteerSeeded'] == true,
      lastCheckAt: _date(json['lastCheckAt']),
      lastResult: json['lastResult']?.toString() ?? '',
      electricityStatus: json['electricityStatus']?.toString() ?? '',
      netFeeStatus: json['netFeeStatus']?.toString() ?? '',
      gradeStatus: json['gradeStatus']?.toString() ?? '',
      gradeScoreStatus: json['gradeScoreStatus']?.toString() ?? '',
      rankStatus: json['rankStatus']?.toString() ?? '',
      ticeStatus: json['ticeStatus']?.toString() ?? '',
      volunteerStatus: json['volunteerStatus']?.toString() ?? '',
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
      '分数=${gradeScores.length}门/播种=$gradeScoreSeeded, '
      '排名=$rankClass/$rankMajor/$rankGrade/播种=$rankSeeded, '
      '体测=${ticeSignatures.length}学年/播种=$ticeSeeded, '
      '志愿=$volunteerTotal/播种=$volunteerSeeded, '
      'last=${lastCheckAt?.toIso8601String() ?? '—'})';
}

/// 脏存档里的 `Map<String, String>`：只留 key / value 都非空、且条数有上限。
Map<String, String> _stringMap(Object? raw, {required int max}) {
  if (raw is! Map) return const {};
  final out = <String, String>{};
  for (final entry in raw.entries) {
    final key = entry.key?.toString().trim() ?? '';
    final value = entry.value?.toString().trim() ?? '';
    if (key.isEmpty) continue;
    out[key] = value;
    if (out.length >= max) break;
  }
  return out;
}

/// 脏存档里的非负整数（解析不出 = 0，与「未上榜」同义）。
int _int(Object? raw) {
  if (raw is int) return raw < 0 ? 0 : raw;
  if (raw is num) return raw.toInt() < 0 ? 0 : raw.toInt();
  final parsed = int.tryParse(raw?.toString().trim() ?? '');
  return parsed == null || parsed < 0 ? 0 : parsed;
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
