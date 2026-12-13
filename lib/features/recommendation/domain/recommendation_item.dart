/// 推免成绩模块 —— 用户登记的加分项模型。
///
/// 与「目录」(`bonus_catalog.dart`) 分开：目录是**资料库解析出来的可选清单**，
/// 这里是**用户自己勾选/登记的条目**（随账号存 Hive，见 `recommendation_store.dart`）。
/// 条目里冗余保存 [optionLabel] / [tierLabel]，因此资料库更新后旧记录仍能原样显示
/// （只有重新计算分值时才会提示「项目已不在最新标准里」）。
///
/// 2026-10-11 加 [isTeam] / [teamSize]（**手填**，不自动识别）：r08a「加分方式」栏
/// 的排名系数**不分**个人 / 团队（原文如此），所以团体赛照旧乘同一套系数；但
/// `isTeam == true && rank == null` 时**必须填名次** —— 团体赛里填表的人多半不是
/// 队内第 1，「未填排名按第 1 名计」的旧默认在团体赛下会**悄悄给满分**
/// （见 `recommendation_calc.dart`，那里改成暂不计入 + 明确提醒）。
library;

import 'package:smarter_jxufe/shared/domain/team_size.dart';

import 'bonus_catalog.dart';

/// 一条加分项。
class RecommendationBonusItem {
  final String id;

  final BonusCategory category;

  /// 目录里的选项 id（`contest#1` 这类）；资料库改版后可能失效。
  final String optionId;

  /// 记录当时的项目名（赛项名称 / 专利级别 / 荣誉名称 / 论文类别）。
  final String optionLabel;

  /// 获奖等级（竞赛类必填；专利类是「级别」文字由 optionLabel 承载）。
  final String? tierLabel;

  /// 竞赛类排名（1 起）；null = 未填，按第 1 名计并给出提示。
  ///
  /// ⚠ 团体赛（[showsTeamSplit]）下 null **不再**按第 1 名计：团体赛必须填名次，
  /// 未填则该项暂不计分并明确提醒。
  final int? rank;

  /// 是否团体赛（**手填开关**，默认个人）。
  final bool isTeam;

  /// 团队人数（手填，默认 1）；越界一律回落 1，见 [effectiveTeamSize]。
  final int teamSize;

  /// 获奖 / 取得日期（竞赛类用于 2025-01-01 新旧规则分界）。
  final DateTime? awardDate;

  final String? note;

  const RecommendationBonusItem({
    required this.id,
    required this.category,
    required this.optionId,
    required this.optionLabel,
    this.tierLabel,
    this.rank,
    this.isTeam = false,
    this.teamSize = kMinTeamSize,
    this.awardDate,
    this.note,
  });

  String get displayLabel => optionLabel.isEmpty ? '(未命名项目)' : optionLabel;

  ({String title, String message}) get removalConfirmation => (
    title: '删除加分项',
    message: '确定删除「$displayLabel」吗？删除后不计入附加分。',
  );

  /// Build a manual item with the category and label from the selected option.
  factory RecommendationBonusItem.forOption({
    required String id,
    required BonusOption option,
    String? tierLabel,
    int? rank,
    bool isTeam = false,
    int teamSize = kMinTeamSize,
    DateTime? awardDate,
    String? note,
  }) {
    final contest = option.category == BonusCategory.contest;
    return RecommendationBonusItem(
      id: id,
      category: option.category,
      optionId: option.id,
      optionLabel: option.label,
      tierLabel: option.hasTiers ? tierLabel ?? option.defaultTierLabel : null,
      rank: contest ? rank : null,
      isTeam: contest && isTeam,
      teamSize: contest ? teamSize : kMinTeamSize,
      awardDate: awardDate,
      note: note,
    );
  }

  /// 生效的团队人数：**只有团体赛才看人数**（个人赛恒为 1），越界一律回落 1。
  int get effectiveTeamSize => isTeam ? clampTeamSize(teamSize) : kMinTeamSize;

  /// 是否真的按团体赛处理（≥ 2 人）。
  ///
  /// `teamSize == 1` 时**等价个人赛** —— 开关开着也走个人那套（不提醒「必须填名次」、
  /// 不出现「1 人团队」的噪音）。
  bool get showsTeamSplit => effectiveTeamSize > kMinTeamSize;

  RecommendationBonusItem copyWith({
    String? optionId,
    String? optionLabel,
    String? tierLabel,
    int? rank,
    bool? isTeam,
    int? teamSize,
    DateTime? awardDate,
    bool clearRank = false,
    bool clearAwardDate = false,
    String? note,
  }) => RecommendationBonusItem(
    id: id,
    category: category,
    optionId: optionId ?? this.optionId,
    optionLabel: optionLabel ?? this.optionLabel,
    tierLabel: tierLabel ?? this.tierLabel,
    rank: clearRank ? null : (rank ?? this.rank),
    isTeam: isTeam ?? this.isTeam,
    teamSize: teamSize ?? this.teamSize,
    awardDate: clearAwardDate ? null : (awardDate ?? this.awardDate),
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category.name,
    'optionId': optionId,
    'optionLabel': optionLabel,
    if (tierLabel != null) 'tierLabel': tierLabel,
    if (rank != null) 'rank': rank,
    'isTeam': isTeam,
    'teamSize': teamSize,
    if (awardDate != null) 'awardDate': awardDate!.toIso8601String(),
    if (note != null && note!.isNotEmpty) 'note': note,
  };

  /// 容错解析：脏数据（类型不对 / 类别名认不出）一律跳过该条，不让旧数据崩页面。
  static RecommendationBonusItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final categoryName = raw['category'];
    final optionId = raw['optionId'];
    if (id is! String || id.isEmpty) return null;
    if (optionId is! String) return null;
    BonusCategory? category;
    for (final c in BonusCategory.values) {
      if (c.name == categoryName) {
        category = c;
        break;
      }
    }
    if (category == null) return null;
    final label = raw['optionLabel'];
    final rankRaw = raw['rank'];
    final dateRaw = raw['awardDate'];
    final note = raw['note'];
    final tierLabel = raw['tierLabel'];
    return RecommendationBonusItem(
      id: id,
      category: category,
      optionId: optionId,
      optionLabel: label is String ? label : '',
      tierLabel: tierLabel is String && tierLabel.isNotEmpty ? tierLabel : null,
      rank: rankRaw is int
          ? rankRaw
          : (rankRaw is num ? rankRaw.toInt() : null),
      // 旧数据容错：改造前存下的条目**没有这两个键** → 非团体 / 1 人；
      // 人数越界（0 / 负数 / 超大）同样回落 1（`clampTeamSize`）。
      isTeam: raw['isTeam'] == true,
      teamSize: clampTeamSize(raw['teamSize']),
      awardDate: dateRaw is String ? DateTime.tryParse(dateRaw) : null,
      note: note is String && note.isNotEmpty ? note : null,
    );
  }

  /// 条目摘要（列表副标题用）。
  String get summary {
    final parts = <String>[];
    if (tierLabel != null && tierLabel!.isNotEmpty) parts.add(tierLabel!);
    if (rank != null) {
      parts.add(showsTeamSplit ? '队内排名第 $rank' : '排名第 $rank');
    }
    if (showsTeamSplit) parts.add('团体 $effectiveTeamSize 人');
    if (awardDate != null) parts.add(_fmtDate(awardDate!));
    return parts.isEmpty ? '未填写获奖信息' : parts.join(' · ');
  }

  @override
  String toString() =>
      'RecommendationBonusItem(${category.name}, $optionLabel, '
      'tier=$tierLabel, rank=$rank, team=$isTeam/$teamSize, date=$awardDate)';
}

String _fmtDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 生成条目 id（时间戳 + 自增，足够唯一且无需依赖 uuid 包）。
String newRecommendationItemId([DateTime? now]) {
  final t = (now ?? DateTime.now()).microsecondsSinceEpoch;
  return 'rec-$t-${_seq++}';
}

int _seq = 0;
