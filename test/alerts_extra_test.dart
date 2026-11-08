/// 2026-11-09 追加的四条通知（成绩分数 / 排名 / 体测 / 志愿）的守卫。
///
/// 口径出处 = 本次会话用户拍板（见 `docs/agents/51-四类通知与预警.md` 的 §51.14）：
/// - **成绩分数**：已出成绩的课分数变了也推（与「出成绩了」分工，同一门课同一 id）；
/// - **排名**：教务加权成绩的班级 / 专业 / 年级，**与自己的分数解耦**
///   （别人的成绩变了导致名次变动也要响）；
/// - **体测**：国家学生体质健康测试的**学年总评**（不是体育课评分），
///   时段外服务端只回提示文本 → 不判定、不动账本；
/// - **志愿**：累计认定时长（不看活动日期）。
///
/// 四条都照既有口径：**首轮只记账不推**、换账号整份重置、同一类固定 id 原地更新。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/volunteer_alert.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

final DateTime _t0 = DateTime(2026, 11, 9, 12);

/// 只开某一类的偏好（其余全关）。
AlertPrefs _only({
  bool grade = false,
  bool score = false,
  bool rank = false,
  bool tice = false,
  bool volunteer = false,
}) => AlertPrefs(
  gradeEnabled: grade,
  gradeScoreEnabled: score,
  rankEnabled: rank,
  ticeEnabled: tice,
  volunteerEnabled: volunteer,
);

void main() {
  group('★ 成绩分数更新：只认「分数变了」，不抢「出成绩了」的活', () {
    test('首轮只记账：一条都不推', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': '85'},
        state: const AlertState(),
      );
      expect(plan.firstRun, isTrue);
      expect(plan.changes, isEmpty);
      expect(plan.scores, {'高等数学': '85'});
    });

    test('课程早就列出来了、这次才录分（空 → 85）→ 推「出分了」', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': '85'},
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': ''},
        ),
      );
      expect(plan.changes, hasLength(1));
      final note = gradeScoreAlertNotifications(plan).single;
      expect(note.body, '高等数学 出分了：85');
    });

    test('分数变了 → 推「成绩更新：80 → 85」', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': '85', '线性代数': '90'},
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '80', '线性代数': '90'},
        ),
      );
      expect(plan.changes, hasLength(1));
      expect(plan.changes.single.courseName, '高等数学');
      final note = gradeScoreAlertNotifications(plan).single;
      expect(note.title, '成绩更新');
      expect(note.body, '高等数学 成绩更新：80 → 85');
    });

    test('★ 账本里没有这门课 → 这里不推（新课程归「出成绩了」）', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': '85', '大学物理': '77'},
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '85'},
        ),
      );
      expect(plan.changes, isEmpty, reason: '新课程由「出成绩了」负责，不能双响');
      expect(plan.scores['大学物理'], '77', reason: '但要记进账本');
    });

    test('分数被撤下 → 说清「原 85」', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': ''},
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '85'},
        ),
      );
      expect(
        gradeScoreAlertNotifications(plan).single.body,
        '高等数学 成绩被撤下（原 85）',
      );
    });

    test('一次太多门 → 单发上限 + 一条汇总（汇总 id 单独一格）', () {
      final current = {for (var i = 1; i <= 9; i++) '课程$i': '9$i'};
      final previous = {for (var i = 1; i <= 9; i++) '课程$i': '8$i'};
      final plan = gradeScoreAlertPlan(
        current: current,
        state: AlertState(gradeScoreSeeded: true, gradeScores: previous),
      );
      final notes = gradeScoreAlertNotifications(plan);
      expect(notes, hasLength(gradeAlertMaxPerRun + 1));
      expect(notes.last.id, gradeScoreOverflowNotifyId);
      expect(notes.last.body, contains('还有 4 门'));
    });

    test('★ 同一门课的通知 id 与「出成绩了」一致（原地更新、不刷屏）', () {
      final plan = gradeScoreAlertPlan(
        current: {'高等数学': '85'},
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '80'},
        ),
      );
      expect(
        gradeScoreAlertNotifications(plan).single.id,
        gradeAlertNotifyId('高等数学'),
      );
    });
  });

  group('★ 排名更新：三档名次独立比对', () {
    test('首轮只记账', () {
      final plan = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 3,
          majorRank: 20,
          gradeRank: 120,
        ),
        state: const AlertState(),
      );
      expect(plan.firstRun, isTrue);
      expect(plan.changes, isEmpty);
    });

    test('只有一档变了 → 只推那一档', () {
      final plan = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 2,
          majorRank: 20,
          gradeRank: 120,
        ),
        state: const AlertState(
          rankSeeded: true,
          rankClass: 3,
          rankMajor: 20,
          rankGrade: 120,
        ),
      );
      expect(plan.changes, hasLength(1));
      expect(rankAlertText(plan).body, '班级 3 → 2 名');
    });

    test('0 → 3 说「上榜了」，3 → 0 说「退出榜单」', () {
      final up = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 3,
          majorRank: 0,
          gradeRank: 0,
        ),
        state: const AlertState(rankSeeded: true),
      );
      expect(rankAlertText(up).body, contains('此前未上榜'));

      final down = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 0,
          majorRank: 0,
          gradeRank: 0,
        ),
        state: const AlertState(rankSeeded: true, rankClass: 3),
      );
      expect(rankAlertText(down).body, contains('退出榜单'));
    });

    test('三档都没变 → 不推', () {
      final plan = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 3,
          majorRank: 20,
          gradeRank: 120,
        ),
        state: const AlertState(
          rankSeeded: true,
          rankClass: 3,
          rankMajor: 20,
          rankGrade: 120,
        ),
      );
      expect(plan.total, 0);
    });

    test('★ 自己的分数一个字没变、名次变了（别人成绩变了）→ 照样推', () {
      // 这条只是把「解耦」写死：排名判定不读分数账本，只看名次本身。
      final plan = rankAlertPlan(
        current: const WeightedRankReading(
          classRank: 4,
          majorRank: 21,
          gradeRank: 121,
        ),
        state: const AlertState(
          rankSeeded: true,
          rankClass: 3,
          rankMajor: 20,
          rankGrade: 120,
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '85'},
          gradeSeeded: true,
          gradeNames: ['高等数学'],
        ),
      );
      expect(plan.total, 3);
      final text = rankAlertText(plan);
      expect(text.title, '排名更新');
      expect(text.body, contains('班级 3 → 4 名'));
      expect(text.body, contains('专业 20 → 21 名'));
      expect(text.body, contains('年级 120 → 121 名'));
    });
  });

  group('★ 体测：学年总评（不是体育课评分）', () {
    test('首轮只记账', () {
      final plan = ticeAlertPlan(
        years: const [
          TiceYearReading(year: 2025, totalScore: 78.5, totalGrade: '良好'),
        ],
        state: const AlertState(),
      );
      expect(plan.firstRun, isTrue);
      expect(plan.changes, isEmpty);
      expect(plan.signatures, {'2025': '78.5|良好'});
    });

    test('新出一个学年 → 「体测成绩出来了」', () {
      final plan = ticeAlertPlan(
        years: const [
          TiceYearReading(year: 2025, totalScore: 78.5, totalGrade: '良好'),
          TiceYearReading(year: 2026, totalScore: 81, totalGrade: '良好'),
        ],
        state: const AlertState(
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
        ),
      );
      expect(plan.changes, hasLength(1));
      final text = ticeAlertText(plan);
      expect(text.title, '体测成绩更新');
      expect(text.body, contains('2026-2027学年'));
      expect(text.body, contains('出来了'));
    });

    test('已有学年分数被改 → 「78.5 分 → 80.2 分」', () {
      final plan = ticeAlertPlan(
        years: const [
          TiceYearReading(year: 2025, totalScore: 80.2, totalGrade: '良好'),
        ],
        state: const AlertState(
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
        ),
      );
      final body = ticeAlertText(plan).body;
      expect(body, contains('2025-2026学年'));
      expect(body, contains('78.5 分 → 80.2 分'));
    });

    test('78.50 与 78.5 是同一个分（同值不同写法不该响）', () {
      final plan = ticeAlertPlan(
        years: const [
          TiceYearReading(year: 2025, totalScore: 78.5, totalGrade: '良好'),
        ],
        state: const AlertState(
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.50|良好'},
        ),
      );
      expect(plan.changes, isEmpty);
    });

    test('没测的学年不入账、也不会被当成「成绩被撤」', () {
      final plan = ticeAlertPlan(
        years: const [
          TiceYearReading(year: 2025, totalScore: 78.5, totalGrade: '良好'),
          TiceYearReading(year: 2026), // 还没测
        ],
        state: const AlertState(
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
        ),
      );
      expect(plan.changes, isEmpty);
      expect(plan.signatures.containsKey('2026'), isFalse);
    });

    test('查询学年：入学年起四个，且裁掉还没发生的学年', () {
      expect(ticeQueryYears(enrollYear: 2022, now: 2026), [2022, 2023, 2024, 2025]);
      expect(ticeQueryYears(enrollYear: 2025, now: 2026), [2025, 2026]);
      expect(ticeQueryYears(enrollYear: null, now: 2026), [2026]);
      expect(ticeQueryYears(enrollYear: 2030, now: 2026), [2026]);
    });
  });

  group('★ 志愿时长：累计认定总量', () {
    test('首轮只记账', () {
      final plan = volunteerAlertPlan(
        currentHours: 24,
        state: const AlertState(),
      );
      expect(plan.firstRun, isTrue);
      expect(plan.changed, isFalse);
    });

    test('增加 → 「23.5 → 25（+1.5 小时）」', () {
      final plan = volunteerAlertPlan(
        currentHours: 25,
        state: const AlertState(volunteerSeeded: true, volunteerTotal: 23.5),
      );
      expect(plan.changed, isTrue);
      final text = volunteerAlertText(plan);
      expect(text.title, '志愿时长更新');
      expect(text.body, '累计认定 23.5 小时 → 25 小时（+1.5 小时）');
    });

    test('减少也推（−）', () {
      final plan = volunteerAlertPlan(
        currentHours: 20,
        state: const AlertState(volunteerSeeded: true, volunteerTotal: 21.5),
      );
      expect(volunteerAlertText(plan).body, contains('-1.5 小时'));
    });

    test('0.04 的抖动不当变化', () {
      final plan = volunteerAlertPlan(
        currentHours: 24.04,
        state: const AlertState(volunteerSeeded: true, volunteerTotal: 24),
      );
      expect(plan.changed, isFalse);
    });
  });

  group('★ 编排：七类一起跑', () {
    test('七类同时命中 → 七条通知，id 互不重叠（每条都能跳对页）', () {
      final r = runAlertCheck(
        prefs: const AlertPrefs(
          electricityEnabled: true,
          netFeeEnabled: true,
          gradeEnabled: true,
          gradeScoreEnabled: true,
          rankEnabled: true,
          ticeEnabled: true,
          volunteerEnabled: true,
        ),
        state: const AlertState(
          account: '2202500001',
          gradeSeeded: true,
          gradeNames: ['高等数学'],
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '80'},
          rankSeeded: true,
          rankClass: 3,
          rankMajor: 20,
          rankGrade: 120,
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
          volunteerSeeded: true,
          volunteerTotal: 23.5,
        ),
        electricity: const ElectricityReading(balance: 10),
        netFee: NetFeeReading(expireAt: _t0.add(const Duration(days: 1))),
        gradeNames: const ['高等数学', '大学物理'],
        gradeScores: const {'高等数学': '85', '大学物理': '77'},
        rank: const WeightedRankReading(
          classRank: 2,
          majorRank: 20,
          gradeRank: 120,
        ),
        tice: const TiceReading(
          years: [
            TiceYearReading(year: 2025, totalScore: 80.2, totalGrade: '良好'),
          ],
        ),
        volunteerHours: 25,
        now: _t0,
      );

      expect(r.notifications, hasLength(7));
      expect(
        r.notifications.map((n) => n.id).toSet(),
        hasLength(7),
        reason: '七条通知的 id 必须互不相同',
      );
      expect(
        r.notifications.map((n) => n.route).toSet(),
        containsAll(<String>['electricity', 'netfee', 'grades', 'tice', 'volunteer']),
      );
      expect(r.state.lastCheckAt, _t0);
      expect(r.state.lastResult, contains('7'));

      // 状态行各自说清本次判了什么，不能只写一句「检查完成」。
      expect(r.electricityStatus, isNotEmpty);
      expect(r.gradeStatus, contains('新增 1 门'));
      expect(r.gradeScoreStatus, contains('1 门'));
      expect(r.rankStatus, contains('班级'));
      expect(r.ticeStatus, contains('2025-2026学年'));
      expect(r.volunteerStatus, contains('25'));
    });

    test('★ 体测服务回提示（时段外）→ 只写状态行、账本一个字节都不动', () {
      final r = runAlertCheck(
        prefs: _only(tice: true),
        state: const AlertState(
          account: '2202500001',
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
        ),
        electricity: null,
        netFee: null,
        gradeNames: null,
        tice: const TiceReading(
          kind: TiceReadingKind.notice,
          message: '允许学校学生成绩查询的时间为:6:00:00~21:00:00。',
        ),
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.ticeStatus, contains('不提供查询'));
      expect(r.ticeStatus, contains('本次不判定'));
      expect(r.state.ticeSignatures, {'2025': '78.5|良好'});
    });

    test('体测没有记录（如「尚未上传」）→ 如实转述服务端原话，且不播种', () {
      final r = runAlertCheck(
        prefs: _only(tice: true),
        state: const AlertState(account: '2202500001'),
        electricity: null,
        netFee: null,
        gradeNames: null,
        tice: const TiceReading(
          kind: TiceReadingKind.noRecord,
          message: '该生成绩尚未上传(含免测)',
        ),
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.ticeStatus, contains('该生成绩尚未上传'));
      expect(r.state.ticeSeeded, isFalse);
    });

    test('排名三档都是 0（成绩还没出）→ 只记账，状态行如实说', () {
      final r = runAlertCheck(
        prefs: _only(rank: true),
        state: const AlertState(account: '2202500001'),
        electricity: null,
        netFee: null,
        gradeNames: null,
        rank: const WeightedRankReading(
          classRank: 0,
          majorRank: 0,
          gradeRank: 0,
        ),
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.rankStatus, contains('还没给出排名'));
      expect(r.state.rankSeeded, isTrue);
    });

    test('七类取数都失败 → 四行新状态各说「没取到」，且一条都不推、都不播种', () {
      final r = runAlertCheck(
        prefs: _only(score: true, rank: true, tice: true, volunteer: true),
        state: const AlertState(account: '2202500001'),
        electricity: null,
        netFee: null,
        gradeNames: null,
        gradeScores: null,
        rank: null,
        tice: null,
        volunteerHours: null,
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.gradeScoreStatus, contains('没取到'));
      expect(r.rankStatus, contains('没取到'));
      expect(r.ticeStatus, contains('没取到'));
      expect(r.volunteerStatus, contains('没取到'));
      expect(r.state.ticeSeeded, isFalse);
      expect(r.state.rankSeeded, isFalse);
      expect(r.state.volunteerSeeded, isFalse);
      expect(r.state.gradeScoreSeeded, isFalse);
    });

    test('新开关默认关 → 状态行写「未开启」，传了数也不推', () {
      final r = runAlertCheck(
        prefs: const AlertPrefs(),
        state: const AlertState(
          gradeScoreSeeded: true,
          gradeScores: {'高等数学': '80'},
          rankSeeded: true,
          rankClass: 1,
          ticeSeeded: true,
          ticeSignatures: {'2025': '78.5|良好'},
          volunteerSeeded: true,
          volunteerTotal: 20,
        ),
        electricity: null,
        netFee: null,
        gradeNames: null,
        gradeScores: const {'高等数学': '99'},
        rank: const WeightedRankReading(
          classRank: 9,
          majorRank: 9,
          gradeRank: 9,
        ),
        tice: const TiceReading(
          years: [TiceYearReading(year: 2025, totalScore: 99)],
        ),
        volunteerHours: 99,
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      for (final status in [
        r.gradeScoreStatus,
        r.rankStatus,
        r.ticeStatus,
        r.volunteerStatus,
      ]) {
        expect(status, contains('未开启'));
      }
    });
  });

  group('★ 账本：四个新字段的 JSON 容错', () {
    test('脏值各自回落（名次是字符串 / 表不是 map / 志愿是 NaN）', () {
      final state = AlertState.fromJson({
        'rankClass': 'abc',
        'rankMajor': -5,
        'rankGrade': 12.0,
        'gradeScores': '不是表',
        'ticeSignatures': [1, 2, 3],
        'volunteerTotal': double.nan,
        'gradeScoreSeeded': true,
      });
      expect(state.rankClass, 0);
      expect(state.rankMajor, 0);
      expect(state.rankGrade, 12);
      expect(state.gradeScores, isEmpty);
      expect(state.ticeSignatures, isEmpty);
      expect(state.volunteerTotal, isNull);
      expect(state.gradeScoreSeeded, isTrue);
    });

    test('往返：写出去再读回来，四个新字段原样复原', () {
      const state = AlertState(
        account: '2202500001',
        gradeScores: {'高等数学': '85', '线性代数': ''},
        gradeScoreSeeded: true,
        rankClass: 3,
        rankMajor: 20,
        rankGrade: 120,
        rankSeeded: true,
        ticeSignatures: {'2025': '78.5|良好'},
        ticeSeeded: true,
        volunteerTotal: 24.5,
        volunteerSeeded: true,
      );
      final back = AlertState.fromJson(state.toJson());
      expect(back.gradeScores, {'高等数学': '85', '线性代数': ''});
      expect(back.gradeScoreSeeded, isTrue);
      expect(back.rankClass, 3);
      expect(back.rankMajor, 20);
      expect(back.rankGrade, 120);
      expect(back.rankSeeded, isTrue);
      expect(back.ticeSignatures, {'2025': '78.5|良好'});
      expect(back.ticeSeeded, isTrue);
      expect(back.volunteerTotal, 24.5);
      expect(back.volunteerSeeded, isTrue);
    });

    test('换账号 → 四个新字段一并清零（不继承上一个账号的「已播种」）', () {
      const state = AlertState(
        account: 'A',
        gradeScores: {'高等数学': '85'},
        gradeScoreSeeded: true,
        rankClass: 3,
        rankSeeded: true,
        ticeSignatures: {'2025': '78.5|良好'},
        ticeSeeded: true,
        volunteerTotal: 24.5,
        volunteerSeeded: true,
      );
      final next = alertStateForAccount(state, 'B');
      expect(next.gradeScores, isEmpty);
      expect(next.gradeScoreSeeded, isFalse);
      expect(next.rankSeeded, isFalse);
      expect(next.rankClass, 0);
      expect(next.ticeSignatures, isEmpty);
      expect(next.ticeSeeded, isFalse);
      expect(next.volunteerTotal, isNull);
      expect(next.volunteerSeeded, isFalse);
    });

    test('偏好：四个新开关默认关，JSON 往返不丢', () {
      const prefs = AlertPrefs();
      expect(prefs.gradeScoreEnabled, isFalse);
      expect(prefs.rankEnabled, isFalse);
      expect(prefs.ticeEnabled, isFalse);
      expect(prefs.volunteerEnabled, isFalse);
      expect(prefs.anyEnabled, isFalse);

      const on = AlertPrefs(
        gradeScoreEnabled: true,
        rankEnabled: true,
        ticeEnabled: true,
        volunteerEnabled: true,
      );
      expect(on.anyEnabled, isTrue);
      final back = AlertPrefs.fromJson(on.toJson());
      expect(back.gradeScoreEnabled, isTrue);
      expect(back.rankEnabled, isTrue);
      expect(back.ticeEnabled, isTrue);
      expect(back.volunteerEnabled, isTrue);
    });
  });

  group('★ 源码守卫', () {
    test('★ 路由只有一处实现：后台那趟不再自己拼 id → 页面', () {
      final entry = _read(
        'lib/features/home_widget/data/home_widget_background.dart',
      );
      expect(entry.contains('_alertRouteOf'), isFalse, reason: '旧的私有映射要删掉');
      expect(entry.contains('route: n.route'), isTrue, reason: '路由取自领域层');
      final domain = _read('lib/features/alerts/domain/alert_prefs.dart');
      expect(domain.contains('String alertRouteOf(int id)'), isTrue);
    });

    test('★ 体测取数：学号取登录账号（不新增凭据镜像），学年裁掉未来', () {
      final entry = _read(
        'lib/features/home_widget/data/home_widget_background.dart',
      );
      expect(entry.contains("auth['username']"), isTrue);
      expect(entry.contains('ticeQueryYears('), isTrue);
      expect(entry.contains('TiceRemoteDataSource'), isTrue);
      // 后台不许出现「再镜像一份学号 / SSP 会话」这类新凭据。
      final sync = _read('lib/features/home_widget/data/home_widget_sync.dart');
      expect(sync.contains("'studentId'"), isFalse);
      expect(sync.contains("'sspSession'"), isFalse);
    });

    test('★ 志愿取数：只用已有 TGC 换一次 SSP 会话（不新增凭据）', () {
      final entry = _read(
        'lib/features/home_widget/data/home_widget_background.dart',
      );
      expect(entry.contains('fetchSsoLoginEntry'), isTrue);
      expect(entry.contains('getCasRedirectUrl'), isTrue);
      expect(entry.contains('activateSession'), isTrue);
      expect(entry.contains('VolunteerHoursRemoteDataSource'), isTrue);
      expect(entry.contains('_sspDio()'), isTrue);
    });

    test('★ 设置页四条开关都在，且新增开关的提示语不写死「三个」', () {
      final card = _read(
        'lib/features/settings/presentation/widgets/settings_cards_alerts.dart',
      );
      for (final key in const [
        'alertsGradeScoreSwitch',
        'alertsRankSwitch',
        'alertsTiceSwitch',
        'alertsVolunteerSwitch',
      ]) {
        expect(card.contains(key), isTrue, reason: key);
      }
      expect(card.contains('三个开关都关着'), isFalse);
    });

    test('★ 启动器补了 tice / volunteer 两个路由（点通知能到页）', () {
      final launcher = _read(
        'lib/features/home_widget/presentation/home_widget_launcher.dart',
      );
      expect(launcher.contains("'tice' =>"), isTrue);
      expect(launcher.contains("'volunteer' =>"), isTrue);
      expect(launcher.contains('TiceScreen'), isTrue);
      expect(launcher.contains('VolunteerHoursScreen'), isTrue);
    });

    test('★ 桌面端把四条也接上（取数口逐个注入，别只写一半）', () {
      final providers = _read(
        'lib/features/alerts/data/providers/alerts_providers.dart',
      );
      for (final name in const [
        'alertRankReaderProvider',
        'alertTiceReaderProvider',
        'alertVolunteerReaderProvider',
      ]) {
        expect(providers.contains(name), isTrue, reason: name);
      }
      final runtime = _read('lib/features/alerts/data/alerts_runtime.dart');
      for (final name in const [
        'AlertRankReader',
        'AlertTiceReader',
        'AlertVolunteerReader',
      ]) {
        expect(runtime.contains(name), isTrue, reason: name);
      }
      expect(runtime.contains('route: n.route'), isTrue);
    });
  });
}
