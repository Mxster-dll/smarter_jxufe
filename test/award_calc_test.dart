// 两个新功能的计算守卫（2026-09-17 加）。
//
// 覆盖：推免附加分的「每类只计一项 / 10 分封顶 / 排名系数 / 2025-01-01 新旧规则」
// 与竞赛奖励的「手选时间范围 / Ⅳ类不奖励学生 / Ⅱ Ⅲ类不累计 / 第十条取最高 /
// 第九条注的两个折减口径」；数据用**真实资料库资产**解析出来的目录与标准。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/competition_award/data/award_standard_parser.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_calc.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_coefficient.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_record.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_standard.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_catalog.dart';
import 'package:smarter_jxufe/features/recommendation/data/bonus_catalog_parser.dart';
import 'package:smarter_jxufe/features/recommendation/domain/bonus_catalog.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_calc.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_item.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';

String _asset(String name) => File('assets/rules/text/$name').readAsStringSync();

BonusCatalog _bonusCatalog() => parseBonusCatalog(_asset('r08a.md'));
AwardStandard _standard() => parseAwardStandard(_asset('r01a.md'));

RecommendationBonusItem _item({
  required BonusCategory category,
  required String optionId,
  required String label,
  String? tier,
  int? rank,
  bool isTeam = false,
  int teamSize = 1,
  DateTime? date,
  String id = 'x',
}) => RecommendationBonusItem(
  id: id,
  category: category,
  optionId: optionId,
  optionLabel: label,
  tierLabel: tier,
  rank: rank,
  isTeam: isTeam,
  teamSize: teamSize,
  awardDate: date,
);

CompetitionAwardRecord _record({
  required CompetitionClass klass,
  required String name,
  required String tier,
  AwardScope scope = AwardScope.national,
  DateTime? date,
  bool special = false,
  AwardAdjustment adjustment = AwardAdjustment.none,
  bool isTeam = false,
  int teamSize = 1,
  String id = 'r',
}) => CompetitionAwardRecord(
  id: id,
  competitionName: name,
  klass: klass,
  tierLabel: tier,
  scope: scope,
  date: date,
  hasSpecialTier: special,
  adjustment: adjustment,
  isTeam: isTeam,
  teamSize: teamSize,
);

void main() {
  group('推免成绩：附加分与综合成绩', () {
    late BonusCatalog catalog;
    setUpAll(() => catalog = _bonusCatalog());

    test('综合成绩 = 推免加权 + 附加分（金奖第 1 名 = 满分）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 91.86,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
            rank: 1,
            date: DateTime(2026, 5, 1),
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 10);
      expect(outcome.bonusTotal, 10);
      expect(outcome.capped, isFalse);
      expect(outcome.total, closeTo(101.86, 1e-9));
    });

    test('排名系数作用于竞赛类（银奖第 2 名 = 7×0.9）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 90,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '银奖',
            rank: 2,
            date: DateTime(2026, 5, 1),
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.factor, 0.9);
      expect(outcome.items.single.points, closeTo(6.3, 1e-9));
      expect(outcome.total, closeTo(96.3, 1e-9));
    });

    test('2025-01-01 之前取得的获奖：排名第 8 按 ×0.5（新增则 ×0.3）', () {
      double pointsFor(DateTime date) => recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '铜奖', // 4 分
            rank: 8,
            date: date,
          ),
        ],
        catalog: catalog,
      ).items.single.points;
      expect(pointsFor(DateTime(2024, 12, 31)), closeTo(2.0, 1e-9));
      expect(pointsFor(DateTime(2025, 6, 1)), closeTo(1.2, 1e-9));
    });

    test('排名第 16 名及以后不加分（该条不计入并给原因）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 90,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
            rank: 16,
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 0);
      expect(outcome.items.single.counted, isFalse);
      expect(outcome.items.single.reason, contains('不加分'));
      expect(outcome.bonusTotal, 0);
    });

    test('未填排名按第 1 名计，并给出提醒', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 10);
      expect(outcome.warnings.single, contains('未填排名'));
    });

    test('每一类别只计一项（同类取最高，其余标为不累加）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            id: 'a',
            category: BonusCategory.honor,
            optionId: catalog.optionsOf(BonusCategory.honor)
                .firstWhere((o) => o.label == '国家奖学金')
                .id,
            label: '国家奖学金', // 0.5 分/学年
          ),
          _item(
            id: 'b',
            category: BonusCategory.honor,
            optionId: catalog.optionsOf(BonusCategory.honor)
                .firstWhere((o) => o.label == '校优秀团员')
                .id,
            label: '校优秀团员', // 0.2 分/学年
          ),
        ],
        catalog: catalog,
      );
      final counted = outcome.items.where((i) => i.counted).toList();
      expect(counted, hasLength(1));
      expect(counted.single.points, 0.5);
      final dropped = outcome.items.firstWhere((i) => !i.counted);
      expect(dropped.points, 0.2);
      expect(dropped.superseded, isTrue);
      expect(dropped.reason, contains('不累加'));
      // 办法口径 0.5；对照口径（若累加）0.7
      expect(outcome.categoryBest[BonusCategory.honor], 0.5);
      expect(outcome.categorySum[BonusCategory.honor], closeTo(0.7, 1e-9));
      expect(outcome.bonusTotal, 0.5);
    });

    test('附加分总分 10 分封顶（超过者以 10 分计算）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 90,
        items: [
          _item(
            id: 'c',
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
            rank: 1,
          ),
          _item(
            id: 'h',
            category: BonusCategory.honor,
            optionId: catalog.optionsOf(BonusCategory.honor)
                .firstWhere((o) => o.label == '全国优秀学生标兵')
                .id,
            label: '全国优秀学生标兵', // 4 分
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.uncappedBonus, 14);
      expect(outcome.capped, isTrue);
      expect(outcome.bonusTotal, 10);
      expect(outcome.total, 100);
    });

    test('资料库里已不存在的项目：不计入且给明确原因（不静默算错）', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 90,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#999',
            label: '某个已下架的比赛',
            tier: '金奖',
            rank: 1,
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 0);
      expect(outcome.items.single.counted, isFalse);
      expect(outcome.items.single.reason, contains('找不到该项目'));
      expect(outcome.bonusTotal, 0);
    });

    test('未选获奖等级：不计入并提示', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.reason, contains('未选择获奖等级'));
    });

    test('加分项 JSON 往返与脏数据容错', () {
      final item = _item(
        id: 'rec-1',
        category: BonusCategory.contest,
        optionId: 'contest#2',
        label: '“挑战杯”全国大学生课外学术科技作品竞赛',
        tier: '特等奖',
        rank: 3,
        date: DateTime(2026, 5, 26),
      );
      final restored = RecommendationBonusItem.fromJson(item.toJson())!;
      expect(restored.id, item.id);
      expect(restored.category, BonusCategory.contest);
      expect(restored.tierLabel, '特等奖');
      expect(restored.rank, 3);
      expect(restored.awardDate, DateTime(2026, 5, 26));
      expect(restored.summary, contains('排名第 3'));
      // 脏数据：类型不对 / 类别名认不出 / 缺 id → 一律跳过该条
      expect(RecommendationBonusItem.fromJson('nonsense'), isNull);
      expect(RecommendationBonusItem.fromJson(<String, dynamic>{}), isNull);
      expect(
        RecommendationBonusItem.fromJson({
          'id': 'a',
          'category': 'unknownCategory',
          'optionId': 'x',
        }),
        isNull,
      );
    });
  });

  group('竞赛奖励：手选时间范围与合计', () {
    late AwardStandard standard;
    setUpAll(() => standard = _standard());

    test('Ⅰ类国赛特等奖 = 4 万元（计入）', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.i,
            name: '中国国际大学生创新大赛',
            tier: '特等奖（金奖）',
            date: DateTime(2026, 5, 1),
          ),
        ],
        standard: standard,
      );
      expect(outcome.items.single.amount, 40000);
      expect(outcome.items.single.counted, isTrue);
      expect(outcome.total, 40000);
      expect(outcome.countedCount, 1);
    });

    test('手选时间范围：区间外与缺日期的都明确标出、不计入', () {
      // 三条记录分属 Ⅱ/Ⅲ/Ⅰ 类：避免被「Ⅱ/Ⅲ类不累计」这条规则干扰本测试的计数断言。
      final records = [
        _record(
          id: 'in',
          klass: CompetitionClass.ii,
          name: '全国大学生数学建模竞赛',
          tier: '第一等次',
          date: DateTime(2026, 5, 10),
        ),
        _record(
          id: 'out',
          klass: CompetitionClass.iii,
          name: 'IMA 校园管理会计案例大赛',
          tier: '第一等次',
          date: DateTime(2024, 5, 10),
        ),
        _record(
          id: 'nodate',
          klass: CompetitionClass.i,
          name: '中国国际大学生创新大赛',
          tier: '三等奖',
        ),
      ];
      final outcome = competitionAwardOutcomeOf(
        records: records,
        standard: standard,
        range: AwardDateRange(DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
      );
      expect(outcome.total, 6000);
      expect(outcome.countedCount, 1);
      expect(
        outcome.items.firstWhere((i) => i.record.id == 'out').reason,
        contains('不在所选时间范围内'),
      );
      expect(
        outcome.items.firstWhere((i) => i.record.id == 'nodate').reason,
        contains('缺获奖日期'),
      );
      // 不传区间 = 全部计入（缺日期也计入）：Ⅱ6000 + Ⅲ3000 + Ⅰ5000
      final all = competitionAwardOutcomeOf(
        records: records,
        standard: standard,
      );
      expect(all.countedCount, 3);
      expect(all.total, 14000);
    });

    test('区间含首尾两天', () {
      final range = AwardDateRange(DateTime(2026, 5, 1), DateTime(2026, 5, 31));
      expect(range.containsDate(DateTime(2026, 5, 1)), isTrue);
      expect(range.containsDate(DateTime(2026, 5, 31, 23, 59)), isTrue);
      expect(range.containsDate(DateTime(2026, 4, 30)), isFalse);
      expect(range.label, '2026-05-01 ~ 2026-05-31');
    });

    test('Ⅳ类不奖励学生（金额 0 + 注记原因）', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.iv,
            name: '江西省大学生科技创新大赛',
            tier: '第一等次',
            date: DateTime(2026, 5, 1),
          ),
        ],
        standard: standard,
      );
      expect(outcome.total, 0);
      expect(outcome.items.single.counted, isFalse);
      expect(outcome.items.single.reason, contains('不奖励学生'));
      expect(outcome.appliedRules.any((r) => r.contains('Ⅳ类')), isTrue);
    });

    test('Ⅱ/Ⅲ类只奖励金额最高的 1 个项目（按类别分别取最高）', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            id: 'ii-1',
            klass: CompetitionClass.ii,
            name: '全国大学生数学建模竞赛',
            tier: '第一等次',
            date: DateTime(2026, 5, 1),
          ),
          _record(
            id: 'ii-2',
            klass: CompetitionClass.ii,
            name: '全国大学生电子设计竞赛',
            tier: '第二等次',
            date: DateTime(2026, 5, 2),
          ),
          _record(
            id: 'iii-1',
            klass: CompetitionClass.iii,
            name: 'IMA 校园管理会计案例大赛',
            tier: '第一等次',
            date: DateTime(2026, 5, 3),
          ),
        ],
        standard: standard,
      );
      // Ⅱ类取 6000（弃 3000）+ Ⅲ类 3000 = 9000
      expect(outcome.total, 9000);
      expect(outcome.countedCount, 2);
      final dropped = outcome.items.firstWhere((i) => i.record.id == 'ii-2');
      expect(dropped.counted, isFalse);
      expect(dropped.reason, contains('不累计'));
      // 被取最高挤掉 → 页面只变暗、不印这个 reason（用户 2026-09-18 口径）。
      expect(dropped.suppressed, isTrue);
      expect(outcome.appliedRules.any((r) => r.contains('只奖励金额最高的 1 个项目')), isTrue);
    });

    test('第十条：同一年度同一竞赛不同级别获奖取最高', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            id: 'a',
            klass: CompetitionClass.i,
            name: '中国国际大学生创新大赛',
            tier: '一等奖（银奖）', // 2 万
            date: DateTime(2026, 5, 1),
          ),
          _record(
            id: 'b',
            klass: CompetitionClass.i,
            name: '中国国际大学生创新大赛',
            tier: '三等奖', // 5000
            date: DateTime(2026, 9, 1), // 同年
          ),
        ],
        standard: standard,
      );
      expect(outcome.total, 20000);
      expect(outcome.countedCount, 1);
      final dropped = outcome.items.firstWhere((i) => i.record.id == 'b');
      expect(dropped.reason, contains('更高奖项'));
      expect(dropped.suppressed, isTrue, reason: '第十条取最高挤掉 → 页面只变暗');
    });

    test('未计入分两类：取最高挤掉的是 suppressed，算不出来的不是', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          // ① 会被「Ⅱ类不累计」挤掉（6000 > 3000，胜负与记录顺序无关）。
          _record(
            id: 'drop',
            klass: CompetitionClass.ii,
            name: '全国大学生数学建模竞赛',
            tier: '第二等次',
            date: DateTime(2026, 5, 1),
          ),
          _record(
            id: 'win',
            klass: CompetitionClass.ii,
            name: '全国大学生电子设计竞赛',
            tier: '第一等次',
            date: DateTime(2026, 5, 2),
          ),
          // ② 缺日期（有范围筛选时）—— 算不出来，原因必须留着。
          _record(
            id: 'nodate',
            klass: CompetitionClass.iii,
            name: 'IMA 校园管理会计案例大赛',
            tier: '第一等次',
          ),
          // ③ Ⅳ类不奖励学生 —— 同理。
          _record(
            id: 'iv',
            klass: CompetitionClass.iv,
            name: '某Ⅳ类竞赛',
            tier: '第一等次',
            date: DateTime(2026, 5, 3),
          ),
        ],
        standard: standard,
        range: AwardDateRange(DateTime(2026, 1, 1), DateTime(2026, 12, 31)),
      );

      AwardRecordOutcome of(String id) =>
          outcome.items.firstWhere((i) => i.record.id == id);
      expect(of('drop').suppressed, isTrue, reason: '取最高 → 只变暗，不解释');
      expect(of('nodate').suppressed, isFalse, reason: '缺日期要给出原因');
      expect(of('nodate').reason, contains('缺获奖日期'));
      expect(of('iv').suppressed, isFalse, reason: 'Ⅳ类要给出原因');
      expect(of('iv').reason, contains('不奖励学生'));
    });

    test('第九条注：国际项目按 70%', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.i,
            name: '中国国际大学生创新大赛',
            tier: '特等奖（金奖）',
            adjustment: AwardAdjustment.international70,
            date: DateTime(2026, 5, 1),
          ),
        ],
        standard: standard,
      );
      expect(outcome.items.single.amount, closeTo(28000, 1e-9));
      expect(outcome.appliedRules.any((r) => r.contains('70%')), isTrue);
    });

    test('第九条注：挑战杯非主体赛道按Ⅱ类标准', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.i,
            name: '“挑战杯”中国大学生创业计划大赛',
            tier: '一等奖（银奖）', // Ⅰ类 1.6 万；折成Ⅱ类一等次 = 6000
            adjustment: AwardAdjustment.nonMainTrackAsClassII,
            date: DateTime(2026, 5, 1),
          ),
        ],
        standard: standard,
      );
      expect(outcome.items.single.effectiveKlass, CompetitionClass.ii);
      expect(outcome.items.single.amount, 6000);
    });

    test('设特等奖的赛事里三等奖落到第 4 档 → 不奖励', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.ii,
            name: '全国大学生数学建模竞赛',
            tier: '三等奖',
            special: true,
            date: DateTime(2026, 5, 1),
          ),
        ],
        standard: standard,
      );
      expect(outcome.items.single.counted, isFalse);
      expect(outcome.items.single.reason, contains('设特等奖'));
    });

    test('记录 JSON 往返与脏数据容错', () {
      final record = _record(
        id: 'award-1',
        klass: CompetitionClass.i,
        name: '中国国际大学生创新大赛',
        tier: '特等奖（金奖）',
        scope: AwardScope.provincial,
        date: DateTime(2026, 5, 26),
        adjustment: AwardAdjustment.international70,
      );
      final restored = CompetitionAwardRecord.fromJson(record.toJson())!;
      expect(restored.id, 'award-1');
      expect(restored.klass, CompetitionClass.i);
      expect(restored.scope, AwardScope.provincial);
      expect(restored.adjustment, AwardAdjustment.international70);
      expect(restored.date, DateTime(2026, 5, 26));
      expect(restored.summary, contains('省赛'));
      expect(restored.yearKey, contains('2026'));
      expect(CompetitionAwardRecord.fromJson(<String, dynamic>{}), isNull);
      expect(
        CompetitionAwardRecord.fromJson({
          'id': 'x',
          'competitionName': 'y',
          'klass': 'nope',
          'scope': 'national',
        }),
        isNull,
      );
    });

    test('金额文案', () {
      expect(fmtAwardAmount(6000), '6000 元');
      expect(fmtAwardAmount(200), '200 元');
      expect(fmtAwardAmount(1500.5), '1500.5 元');
      expect(fmtAwardAmount(10000), '1 万元');
      expect(fmtAwardAmount(32000), '3.2 万元');
      expect(fmtAwardAmount(42000), '4.2 万元');
    });
  });

  // ─────────────────────────────────────────────────────────── 团体赛（2026-10-11）
  //
  // 用户拍板：两个值**手填**（不自动识别）；奖金 = 团队总额 ÷ 人数 = 你个人到手；
  // ⚠⚠ 红线 = **÷ 人数只发生在最后一步**（先按办法算团队总额 → 用团队总额跑第十条
  // 与第九条注的「取最高」→ 最后才除）。本组用例就是钉这条线的。
  group('竞赛奖励：团体赛', () {
    late AwardStandard standard;
    setUpAll(() => standard = _standard());

    CompetitionAwardRecord teamRecord({
      required String id,
      required String name,
      required String tier,
      CompetitionClass klass = CompetitionClass.ii,
      int teamSize = 3,
      DateTime? date,
    }) => _record(
      id: id,
      klass: klass,
      name: name,
      tier: tier,
      date: date ?? DateTime(2026, 5, 1),
      isTeam: true,
      teamSize: teamSize,
    );

    test('验收 1：团体赛 3 人 Ⅰ类国赛一等奖 → 团队 2 万元 · 你个人约 0.67 万元', () {
      final outcome = competitionAwardOutcomeOf(
        records: [
          _record(
            klass: CompetitionClass.i,
            name: '中国国际大学生创新大赛',
            tier: '一等奖（银奖）', // 2 万
            date: DateTime(2026, 5, 1),
            isTeam: true,
            teamSize: 3,
          ),
        ],
        standard: standard,
      );

      final item = outcome.items.single;
      expect(item.teamTotal, 20000, reason: '先按办法算的是**团队总额**');
      expect(item.personalAmount, closeTo(20000 / 3, 1e-6));
      expect(item.isTeam, isTrue);
      expect(item.teamSize, 3);
      // **两个数都要给**（只给个人到手会让人以为奖金缩水）。
      expect(
        fmtAwardTeamSplit(item.teamTotal, item.teamSize),
        '团队 2 万元 · 你个人约 0.67 万元',
      );
      // 默认按人均 → 合计 = 个人到手；两个口径的合计都备着。
      expect(outcome.total, closeTo(20000 / 3, 1e-6));
      expect(outcome.teamTotalSum, 20000);
      expect(outcome.personalTotalSum, closeTo(20000 / 3, 1e-6));
      expect(outcome.teamRecordCount, 1);
      expect(outcome.hasTeamRecords, isTrue);
      expect(outcome.divideTeamSize, isTrue, reason: '默认按人均');
      expect(outcome.appliedRules.any((r) => r.contains('第一负责人')), isTrue);
    });

    test('★ 头号回归：3 人团队 6000 与 1 人 5000 并存时，计入的是团队那条', () {
      // 同一年度同一竞赛（第十条按「竞赛名@年份」归并）：团队那条 Ⅱ类国赛一等次
      // 6000（3 人），个人那条 Ⅰ类国赛三等奖 5000。
      // 比的是**团队总额** → 6000 > 5000 → 团队那条计入。
      // 若先除再比：6000/3 = 2000 < 5000 → 会错误地留下个人那条（这正是红线要拦的）。
      List<CompetitionAwardRecord> records() => [
        teamRecord(id: 'team', name: '中国国际大学生创新大赛', tier: '第一等次'),
        _record(
          id: 'solo',
          klass: CompetitionClass.i,
          name: '中国国际大学生创新大赛',
          tier: '三等奖', // 5000
          date: DateTime(2026, 9, 1), // 同年 → 进第十条同一组
        ),
      ];

      final perPerson = competitionAwardOutcomeOf(
        records: records(),
        standard: standard,
      );
      final team = perPerson.items.firstWhere((i) => i.record.id == 'team');
      final solo = perPerson.items.firstWhere((i) => i.record.id == 'solo');
      expect(team.counted, isTrue, reason: '团队总额 6000 才是更高的那一笔');
      expect(team.teamTotal, 6000);
      expect(solo.counted, isFalse);
      expect(solo.suppressed, isTrue, reason: '被第十条取最高挤掉');
      expect(perPerson.total, closeTo(2000, 1e-6), reason: '默认按人均 = 6000/3');

      // 换成「按团队全额」：**计入的仍是同一条**（开关只改展示，不改判定）。
      final asTeam = competitionAwardOutcomeOf(
        records: records(),
        standard: standard,
        divideTeamSize: false,
      );
      expect(
        asTeam.items.firstWhere((i) => i.record.id == 'team').counted,
        isTrue,
      );
      expect(
        asTeam.items.firstWhere((i) => i.record.id == 'solo').counted,
        isFalse,
      );
      expect(asTeam.total, 6000);
      expect(asTeam.divideTeamSize, isFalse);
    });

    test('验收 3：旧记录（无 isTeam / teamSize 键）读入后行为与改造前逐值一致', () {
      // 改造前 Hive 里存下的 JSON —— 刻意**没有**这两个键。
      final legacy = <String, dynamic>{
        'id': 'award-legacy',
        'competitionName': '中国国际大学生创新大赛',
        'klass': 'i',
        'tierLabel': '一等奖（银奖）',
        'scope': 'national',
        'hasSpecialTier': false,
        'adjustment': 'none',
        'date': '2026-05-26T00:00:00.000',
      };
      final r = CompetitionAwardRecord.fromJson(legacy)!;
      expect(r.isTeam, isFalse);
      expect(r.teamSize, 1);
      expect(r.effectiveTeamSize, 1);
      expect(r.showsTeamSplit, isFalse);
      expect(r.summary, isNot(contains('团体')));

      final outcome = competitionAwardOutcomeOf(
        records: [r],
        standard: standard,
      );
      final item = outcome.items.single;
      // 逐值一致：个人口径下 amount / 团队总额 / 个人到手三者相等，合计 = 2 万。
      expect(item.counted, isTrue);
      expect(item.amount, 20000);
      expect(item.teamTotal, 20000);
      expect(item.personalAmount, 20000);
      expect(item.isTeam, isFalse);
      expect(item.teamSize, 1);
      expect(outcome.total, 20000);
      expect(outcome.countedCount, 1);
      expect(outcome.hasTeamRecords, isFalse);
      expect(r.toJson()['teamSize'], 1, reason: '写回时带上默认值');
    });

    test('验收 5：teamSize 为 0 / 负数 / 超大 → 回落 1 且不崩', () {
      expect(clampTeamSize(3), 3);
      expect(clampTeamSize(kMaxTeamSize), kMaxTeamSize);
      expect(clampTeamSize('5'), 5);
      for (final bad in <Object?>[0, -3, -1, 1000, 999, null, 'x', 1.5]) {
        expect(clampTeamSize(bad), 1, reason: '越界（$bad）一律回落 1');
      }

      // 记录层：开关开着但人数越界 → 等价个人赛（不出现「÷1」、不崩）。
      for (final bad in <Object?>[0, -7, 1000]) {
        final r = CompetitionAwardRecord.fromJson({
          'id': 'award-bad-$bad',
          'competitionName': '中国国际大学生创新大赛',
          'klass': 'i',
          'tierLabel': '一等奖（银奖）',
          'scope': 'national',
          'isTeam': true,
          'teamSize': bad,
        })!;
        expect(r.effectiveTeamSize, 1);
        expect(r.showsTeamSplit, isFalse);
        final outcome = competitionAwardOutcomeOf(
          records: [r],
          standard: standard,
        );
        expect(outcome.total, 20000);
        expect(outcome.items.single.isTeam, isFalse);
        expect(outcome.items.single.personalAmount, 20000);
      }
    });

    test('teamSize == 1 但开关打开 → 等价个人赛（界面不出现「÷1」噪音）', () {
      final r = teamRecord(
        id: 'one',
        name: '中国国际大学生创新大赛',
        tier: '一等奖（银奖）',
        klass: CompetitionClass.i,
        teamSize: 1,
      );
      expect(r.isTeam, isTrue);
      expect(r.showsTeamSplit, isFalse);
      expect(r.summary, isNot(contains('团体')));

      final outcome = competitionAwardOutcomeOf(
        records: [r],
        standard: standard,
      );
      final item = outcome.items.single;
      expect(item.isTeam, isFalse);
      expect(item.amount, 20000);
      expect(item.teamTotal, 20000);
      expect(item.personalAmount, 20000);
      expect(outcome.hasTeamRecords, isFalse, reason: '不画「按人均」那一段');
    });

    test('团体赛字段 JSON 往返（含人数被改回 1）', () {
      final record = teamRecord(
        id: 'award-team',
        name: '全国大学生数学建模竞赛',
        tier: '第一等次',
      );
      final restored = CompetitionAwardRecord.fromJson(record.toJson())!;
      expect(restored.isTeam, isTrue);
      expect(restored.teamSize, 3);
      expect(restored.effectiveTeamSize, 3);
      expect(restored.showsTeamSplit, isTrue);
      expect(restored.summary, contains('团体 3 人'));
    });

    test('团体赛也吃赛事经验系数，且缩的是团队总额', () {
      final outcome = competitionAwardOutcomeOf(
        records: [teamRecord(id: 't', name: '某赛事', tier: '第一等次')],
        standard: standard,
        coefficients: AwardCoefficientTable(const [
          AwardCoefficient(competitionName: '某赛事', factor: 0.5),
        ]),
      );
      final item = outcome.items.single;
      expect(item.teamTotal, 3000, reason: '6000 × 0.5 = 3000（团队总额）');
      expect(item.personalAmount, 1000);
      expect(outcome.total, 1000);
    });
  });

  group('推免加分：团体赛', () {
    late BonusCatalog catalog;
    setUpAll(() => catalog = _bonusCatalog());

    test('验收 4：团体赛未填名次 → 明确提醒「团体赛必须填名次」，且不按第 1 名计满分', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
            isTeam: true,
            teamSize: 3,
          ),
        ],
        catalog: catalog,
      );

      final item = outcome.items.single;
      expect(item.points, 0, reason: '不许按第 1 名默认给满分（10 分）');
      expect(item.points, isNot(10));
      expect(item.counted, isFalse);
      expect(item.reason, contains('团体赛必须填名次'));
      expect(outcome.bonusTotal, 0);
      expect(outcome.warnings.any((w) => w.contains('团体赛必须填名次')), isTrue);
    });

    test('团体赛填了队内名次 → 与个人赛共用同一套排名系数', () {
      double pointsFor({required bool isTeam, required int rank}) =>
          recommendationOutcomeOf(
            weightedAverage: 0,
            items: [
              _item(
                category: BonusCategory.contest,
                optionId: 'contest#1',
                label: '中国国际大学生创新大赛',
                tier: '银奖', // 7 分
                rank: rank,
                isTeam: isTeam,
                teamSize: isTeam ? 4 : 1,
                date: DateTime(2026, 5, 1),
              ),
            ],
            catalog: catalog,
          ).items.single.points;

      for (final rank in [1, 2, 5, 7]) {
        expect(
          pointsFor(isTeam: true, rank: rank),
          closeTo(pointsFor(isTeam: false, rank: rank), 1e-9),
          reason: '团体赛与个人赛共用排名系数（原文 r08a「加分方式」栏）',
        );
      }
      expect(pointsFor(isTeam: true, rank: 2), closeTo(6.3, 1e-9));
    });

    test('团体赛 teamSize == 1 时等价个人赛：未填名次仍走「按第 1 名 + 警告」', () {
      final outcome = recommendationOutcomeOf(
        weightedAverage: 0,
        items: [
          _item(
            category: BonusCategory.contest,
            optionId: 'contest#1',
            label: '中国国际大学生创新大赛',
            tier: '金奖',
            isTeam: true,
            teamSize: 1,
          ),
        ],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 10);
      expect(outcome.warnings.single, contains('未填排名'));
      expect(outcome.warnings.any((w) => w.contains('团体赛必须填名次')), isFalse);
    });

    test('旧加分项（无 isTeam / teamSize 键）读入后行为与改造前逐值一致', () {
      final legacy = <String, dynamic>{
        'id': 'rec-legacy',
        'category': 'contest',
        'optionId': 'contest#1',
        'optionLabel': '中国国际大学生创新大赛',
        'tierLabel': '金奖',
        'rank': 1,
      };
      final item = RecommendationBonusItem.fromJson(legacy)!;
      expect(item.isTeam, isFalse);
      expect(item.teamSize, 1);
      expect(item.effectiveTeamSize, 1);
      expect(item.showsTeamSplit, isFalse);
      expect(item.summary, '金奖 · 排名第 1');

      final outcome = recommendationOutcomeOf(
        weightedAverage: 90,
        items: [item],
        catalog: catalog,
      );
      expect(outcome.items.single.points, 10);
      expect(outcome.bonusTotal, 10);
      expect(outcome.total, 100);
      expect(outcome.warnings, isEmpty);

      // 人数越界同样回落 1，不崩。
      for (final bad in <Object?>[0, -2, 500]) {
        final r = RecommendationBonusItem.fromJson({
          ...legacy,
          'isTeam': true,
          'teamSize': bad,
        })!;
        expect(r.effectiveTeamSize, 1);
        expect(r.showsTeamSplit, isFalse);
      }
    });

    test('团体赛条目的摘要标出队内名次与人数', () {
      final item = RecommendationBonusItem(
        id: 'rec-team',
        category: BonusCategory.contest,
        optionId: 'contest#1',
        optionLabel: '中国国际大学生创新大赛',
        tierLabel: '金奖',
        rank: 2,
        isTeam: true,
        teamSize: 4,
        awardDate: DateTime(2026, 5, 26),
      );
      final restored = RecommendationBonusItem.fromJson(item.toJson())!;
      expect(restored.isTeam, isTrue);
      expect(restored.teamSize, 4);
      expect(restored.summary, contains('队内排名第 2'));
      expect(restored.summary, contains('团体 4 人'));
    });
  });
}
