/// 竞赛奖励模块 —— 用户登记的获奖记录模型。
///
/// 与「目录」(`competition_catalog.dart`) 分开：目录是资料库解析出的**可选清单**，
/// 这里是用户自己登记的获奖（随账号存 Hive，见 `competition_award_store.dart`）。
///
/// [adjustment] 对应办法第九条的两个折减口径（原话）：
/// - 「中国国际大学生创新大赛国际项目按标准的 70% 奖励」；
/// - 「挑战杯主体赛道外的其他赛道项目获奖按Ⅱ类竞赛标准奖励」。
///
/// 2026-10-11 加 [isTeam] / [teamSize]（**手填**，不自动识别）：
/// 原文里唯一真正与团体有关的操作性规定是第九条注（3）「**团队以表彰证书刊印的
/// 第一负责人为主**，第一负责人所在的学院负责奖励申报」→ 记录上要标一句
/// [kAwardTeamLeadNote]。奖金怎么算见 `award_calc.dart` 的**红线**：
/// 先按办法算**团队总额** → 用团队总额跑第十条 / 第九条注的「取最高」 →
/// **最后一步**才 ÷ 人数。`teamSize == 1`（开关开着也一样）等价个人赛。
library;

import 'package:smarter_jxufe/shared/domain/team_size.dart';

import 'competition_catalog.dart';
import 'award_standard.dart';

/// 团体赛记录上的那句注记 —— 原文里唯一真正与团体有关的操作性规定
/// （r01a 第九条注（3））。页面上照原样标出，不在这里改写口径。
const String kAwardTeamLeadNote = '以第一负责人名义申报（第九条注（3））';

({String title, String message}) awardRecordRemoval(CompetitionAwardRecord record) => (
  title: '删除获奖记录',
  message: '确定删除「${record.competitionName}」这条获奖记录吗？删除后无法恢复。',
);

/// 奖励折减 / 改口径方式（见文件头）。
enum AwardAdjustment {
  none('按标准'),
  international70('国际项目按 70%'),
  nonMainTrackAsClassII('非主体赛道按Ⅱ类标准');

  const AwardAdjustment(this.label);

  final String label;

  static AwardAdjustment parse(Object? raw) {
    if (raw is! String) return AwardAdjustment.none;
    for (final a in AwardAdjustment.values) {
      if (a.name == raw) return a;
    }
    return AwardAdjustment.none;
  }
}

/// 一条竞赛获奖记录。
class CompetitionAwardRecord {
  final String id;

  /// 竞赛名称（从目录里选，也允许手填）。
  final String competitionName;

  final CompetitionClass klass;

  /// 获奖等次（Ⅰ类 = 特等奖（金奖）/一等奖（银奖）…；Ⅱ/Ⅲ类 = 第一/二/三等次）。
  final String tierLabel;

  final AwardScope scope;

  /// 获奖日期；null = 未填（选了时间范围时不会计入，见 `award_calc.dart`）。
  final DateTime? date;

  /// 第十条条件：「若赛事设特等奖，则特等奖对应一等奖、一等奖对应二等奖并依此类推」——
  /// 该赛事是否设特等奖（Ⅱ/Ⅲ类折算时用）。
  final bool hasSpecialTier;

  final AwardAdjustment adjustment;

  /// 是否团体赛（**手填开关**，默认个人）。
  ///
  /// 原文没有「团体另算一套钱」的条款，所以它**不改奖励标准**，只决定
  /// 「团队总额要不要 ÷ 人数给你个人到手」以及记录上要不要标
  /// [kAwardTeamLeadNote]。
  final bool isTeam;

  /// 团队人数（手填，默认 1）。越界（0 / 负数 / 超大）经 [effectiveTeamSize]
  /// 一律回落 1 —— 旧数据缺这个键也是这条路径。
  final int teamSize;

  /// 目录版本（登记时的出处，如 `2025-2026 年`）。
  final String? edition;

  final String? note;

  const CompetitionAwardRecord({
    required this.id,
    required this.competitionName,
    required this.klass,
    required this.tierLabel,
    required this.scope,
    this.date,
    this.hasSpecialTier = false,
    this.adjustment = AwardAdjustment.none,
    this.isTeam = false,
    this.teamSize = kMinTeamSize,
    this.edition,
    this.note,
  });

  factory CompetitionAwardRecord.fromCatalog(
    CompetitionEntry entry,
    AwardStandard standard, {
    String currentTier = '',
  }) => CompetitionAwardRecord(
    id: 'draft',
    competitionName: entry.name,
    klass: entry.klass,
    tierLabel: standard.recordTierFor(entry.klass, currentTier),
    scope: AwardScope.national,
    edition: entry.edition,
  );

  /// 生效的团队人数：**只有团体赛才看人数**（个人赛恒为 1），越界一律回落 1。
  int get effectiveTeamSize => isTeam ? clampTeamSize(teamSize) : kMinTeamSize;

  /// 是否要在界面上按「团队总额 ÷ 人数」展示。
  ///
  /// `teamSize == 1` 时**等价个人赛** —— 开关开着也不出现「÷1」的噪音。
  bool get showsTeamSplit => effectiveTeamSize > kMinTeamSize;

  CompetitionAwardRecord copyWith({
    String? competitionName,
    CompetitionClass? klass,
    String? tierLabel,
    AwardScope? scope,
    DateTime? date,
    bool clearDate = false,
    bool? hasSpecialTier,
    AwardAdjustment? adjustment,
    bool? isTeam,
    int? teamSize,
    String? edition,
    String? note,
  }) => CompetitionAwardRecord(
    id: id,
    competitionName: competitionName ?? this.competitionName,
    klass: klass ?? this.klass,
    tierLabel: tierLabel ?? this.tierLabel,
    scope: scope ?? this.scope,
    date: clearDate ? null : (date ?? this.date),
    hasSpecialTier: hasSpecialTier ?? this.hasSpecialTier,
    adjustment: adjustment ?? this.adjustment,
    isTeam: isTeam ?? this.isTeam,
    teamSize: teamSize ?? this.teamSize,
    edition: edition ?? this.edition,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'competitionName': competitionName,
    'klass': klass.name,
    'tierLabel': tierLabel,
    'scope': scope.name,
    if (date != null) 'date': date!.toIso8601String(),
    'hasSpecialTier': hasSpecialTier,
    'adjustment': adjustment.name,
    'isTeam': isTeam,
    'teamSize': teamSize,
    if (edition != null) 'edition': edition,
    if (note != null && note!.isNotEmpty) 'note': note,
  };

  static CompetitionAwardRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['competitionName'];
    if (id is! String || id.isEmpty) return null;
    if (name is! String || name.isEmpty) return null;
    CompetitionClass? klass;
    for (final k in CompetitionClass.values) {
      if (k.name == raw['klass']) {
        klass = k;
        break;
      }
    }
    if (klass == null) return null;
    AwardScope? scope;
    for (final s in AwardScope.values) {
      if (s.name == raw['scope']) {
        scope = s;
        break;
      }
    }
    if (scope == null) return null;
    final tier = raw['tierLabel'];
    final edition = raw['edition'];
    final note = raw['note'];
    final dateRaw = raw['date'];
    return CompetitionAwardRecord(
      id: id,
      competitionName: name,
      klass: klass,
      tierLabel: tier is String ? tier : '',
      scope: scope,
      date: dateRaw is String ? DateTime.tryParse(dateRaw) : null,
      hasSpecialTier: raw['hasSpecialTier'] == true,
      adjustment: AwardAdjustment.parse(raw['adjustment']),
      // 旧数据容错：改造前存下的记录**没有这两个键** → 非团体 / 1 人；
      // 人数越界（0 / 负数 / 超大）同样回落 1（`clampTeamSize`）。
      isTeam: raw['isTeam'] == true,
      teamSize: clampTeamSize(raw['teamSize']),
      edition: edition is String && edition.isNotEmpty ? edition : null,
      note: note is String && note.isNotEmpty ? note : null,
    );
  }

  /// 明细摘要（列表副标题）。
  String get summary {
    final parts = <String>[
      if (tierLabel.isNotEmpty) tierLabel,
      scope.label,
      if (showsTeamSplit) '团体 $effectiveTeamSize 人',
      if (date != null) fmtAwardDate(date!),
      if (adjustment != AwardAdjustment.none) adjustment.label,
    ];
    return parts.join(' · ');
  }

  /// 第十条「同一年度同一作品在同一竞赛不同级别获奖取最高」用的归一键。
  String get yearKey =>
      '${competitionName.replaceAll(RegExp(r'\s+'), '')}@${date?.year ?? 0}';
}

/// `2026-05-26`。
String fmtAwardDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 生成记录 id（时间戳 + 自增）。
String newAwardRecordId([DateTime? now]) =>
    'award-${(now ?? DateTime.now()).microsecondsSinceEpoch}-${_seq++}';

int _seq = 0;
