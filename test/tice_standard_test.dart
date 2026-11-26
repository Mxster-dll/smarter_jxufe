// 体测「国标表 + 总评 + 估分弹层」的守卫。
//
// 用户 2026-11-07 五条口径：
// ① 总评 = 前三个学年逐次累积平均 × 50% + 第四学年 × 50%，< 50 分不发毕业证；
// ② 当年没出成绩也能估分；③ 已出成绩的项也能改预想分数试算；
// ④ BMI 中间满分、两端不是；⑤ 分项按总局表格的细度分段（只画轴、不挂文字）。
//
// 表值不是凭记忆写的：第一条用例拿真实抓包反算总分，对得上就说明
// 「表值 + 权重 + 查表方向」三件事同时正确。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_overall.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_estimate_sheet.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_sheet.dart';

void main() {
  group('权重与项目口径', () {
    test('七项权重合计 100，且与权重表逐项一致', () {
      expect(TiceItemKind.values.map((k) => k.weightPercent).toList(), [
        15,
        15,
        20,
        10,
        10,
        10,
        20,
      ]);
      expect(
        TiceItemKind.values.fold<int>(0, (a, k) => a + k.weightPercent),
        100,
      );
    });

    test('项目代码 / 名称兜底：女生第 7 项键名未实测也不怕', () {
      expect(ticeItemKindOf(code: 'whScore'), TiceItemKind.bmi);
      expect(ticeItemKindOf(code: 'FHLScore'), TiceItemKind.vitalCapacity);
      expect(ticeItemKindOf(code: 'RUN50Score'), TiceItemKind.sprint50);
      expect(ticeItemKindOf(code: 'ZWTScore'), TiceItemKind.sitReach);
      expect(ticeItemKindOf(code: 'LDTScore'), TiceItemKind.standingJump);
      expect(ticeItemKindOf(code: 'YTYWScore'), TiceItemKind.pullUpSitUp);
      expect(ticeItemKindOf(code: 'RUNScore'), TiceItemKind.enduranceRun);
      // 推测键名 + 名称兜底
      expect(ticeItemKindOf(code: 'YQWScore'), TiceItemKind.pullUpSitUp);
      expect(
        ticeItemKindOf(code: 'XXXX', name: '一分钟仰卧起坐'),
        TiceItemKind.pullUpSitUp,
      );
      expect(
        ticeItemKindOf(code: 'XXXX', name: '800米跑'),
        TiceItemKind.enduranceRun,
      );
      expect(ticeItemKindOf(code: 'XXXX', name: '啥也不是'), isNull);
    });

    test('性别 / 年级段解析', () {
      expect(TiceSex.parse('男'), TiceSex.male);
      expect(TiceSex.parse('女'), TiceSex.female);
      expect(TiceSex.parse(''), isNull);
      expect(TiceYearLevel.ofGrade(1), TiceYearLevel.lower);
      expect(TiceYearLevel.ofGrade(2), TiceYearLevel.lower);
      expect(TiceYearLevel.ofGrade(3), TiceYearLevel.upper);
      expect(TiceYearLevel.ofGrade(4), TiceYearLevel.upper);
    });

    test('按性别换名：男引体向上 / 女仰卧起坐，男 1000 米 / 女 800 米', () {
      expect(TiceItemKind.pullUpSitUp.labelFor(TiceSex.male), '引体向上');
      expect(TiceItemKind.pullUpSitUp.labelFor(TiceSex.female), '仰卧起坐');
      expect(TiceItemKind.enduranceRun.labelFor(TiceSex.male), '1000 米跑');
      expect(TiceItemKind.enduranceRun.labelFor(TiceSex.female), '800 米跑');
    });
  });

  group('真实抓包反算（表值 + 权重 + 查表方向同时校验）', () {
    test('男生 2025 学年：七项 → 总分 67.8（与接口 totalScore 一致）', () {
      final standard = <TiceItemKind, double Function(double)>{};
      for (final kind in TiceItemKind.values) {
        if (kind == TiceItemKind.bmi) continue;
        final std = ticeItemStandardOf(
          kind,
          TiceSex.male,
          TiceYearLevel.lower,
        )!;
        standard[kind] = std.scoreForValue;
      }
      final scores = <TiceItemKind, double>{
        TiceItemKind.bmi: ticeBmiScore(TiceSex.male, 17.7),
        TiceItemKind.vitalCapacity: standard[TiceItemKind.vitalCapacity]!(4522),
        TiceItemKind.sprint50: standard[TiceItemKind.sprint50]!(7.6),
        TiceItemKind.sitReach: standard[TiceItemKind.sitReach]!(-2.1),
        TiceItemKind.standingJump: standard[TiceItemKind.standingJump]!(215.5),
        TiceItemKind.enduranceRun: standard[TiceItemKind.enduranceRun]!(227),
        // 引体向上 13 次
        TiceItemKind.pullUpSitUp: standard[TiceItemKind.pullUpSitUp]!(13),
      };
      expect(scores[TiceItemKind.bmi], 80);
      expect(scores[TiceItemKind.vitalCapacity], 80);
      expect(scores[TiceItemKind.sprint50], 74);
      expect(scores[TiceItemKind.sitReach], 0);
      expect(scores[TiceItemKind.standingJump], 62);
      expect(scores[TiceItemKind.enduranceRun], 78);
      expect(scores[TiceItemKind.pullUpSitUp], 72);
      expect(ticeWeightedTotal(scores)!.toStringAsFixed(1), '67.8');
    });
  });

  group('查表边界（男生 · 大一大二）', () {
    TiceItemStandard std(TiceItemKind kind, [TiceSex sex = TiceSex.male]) =>
        ticeItemStandardOf(kind, sex, TiceYearLevel.lower)!;

    test('50 米跑：越低越好，档与档之间按「低于等于阈值」判', () {
      final s = std(TiceItemKind.sprint50);
      expect(s.scoreForValue(6.7), 100);
      expect(s.scoreForValue(6.6), 100); // 比满分档还快
      expect(s.scoreForValue(7.3), 78);
      expect(s.scoreForValue(7.4), 76);
      expect(s.scoreForValue(7.5), 76);
      expect(s.scoreForValue(7.6), 74);
      expect(s.scoreForValue(10.1), 10);
      expect(s.scoreForValue(10.5), 0); // 比最低档还慢
    });

    test('立定跳远 / 坐位体前屈：越高越好', () {
      final jump = std(TiceItemKind.standingJump);
      expect(jump.scoreForValue(273), 100);
      expect(jump.scoreForValue(272.9), 95);
      expect(jump.scoreForValue(216), 64);
      expect(jump.scoreForValue(215.5), 62);
      expect(jump.scoreForValue(183), 10);
      expect(jump.scoreForValue(100), 0);

      final reach = std(TiceItemKind.sitReach);
      expect(reach.scoreForValue(24.9), 100);
      expect(reach.scoreForValue(-0.3), 20);
      expect(reach.scoreForValue(-1.3), 10);
      expect(reach.scoreForValue(-2.1), 0);
    });

    test('引体向上：15 个可得档（78 / 74 / 70 / 66 / 62 在总局表里是空的）', () {
      final s = std(TiceItemKind.pullUpSitUp);
      expect(s.bands.length, 15);
      expect(s.bands.map((b) => b.score).toList(), [
        100,
        95,
        90,
        85,
        80,
        76,
        72,
        68,
        64,
        60,
        50,
        40,
        30,
        20,
        10,
      ]);
      expect(s.scoreForValue(19), 100);
      expect(s.scoreForValue(15), 80);
      expect(s.scoreForValue(14), 76);
      expect(s.scoreForValue(13), 72);
      expect(s.scoreForValue(5), 10);
      expect(s.scoreForValue(4), 0);
    });

    test('女生仰卧起坐 / 800 米', () {
      final sitUp = std(TiceItemKind.pullUpSitUp, TiceSex.female);
      expect(sitUp.bands.length, 20);
      expect(sitUp.scoreForValue(56), 100);
      expect(sitUp.scoreForValue(26), 60);
      expect(sitUp.scoreForValue(16), 10);

      final run = std(TiceItemKind.enduranceRun, TiceSex.female);
      expect(run.scoreForValue(198), 100); // 3'18"
      expect(run.scoreForValue(324), 10); // 5'24"
    });

    test('大三大四那一列是另一套值', () {
      final lower = ticeItemStandardOf(
        TiceItemKind.sprint50,
        TiceSex.male,
        TiceYearLevel.lower,
      )!;
      final upper = ticeItemStandardOf(
        TiceItemKind.sprint50,
        TiceSex.male,
        TiceYearLevel.upper,
      )!;
      expect(lower.scoreForValue(6.7), 100);
      expect(upper.scoreForValue(6.7), 95); // 大三大四要 6.6 才满分
      expect(upper.scoreForValue(6.6), 100);
    });
  });

  group('BMI：中间满分、两端不是（用户点名的 bug）', () {
    test('男生四档', () {
      expect(ticeBmiScore(TiceSex.male, 15.0), 80); // 低体重
      expect(ticeBmiScore(TiceSex.male, 17.8), 80);
      expect(ticeBmiScore(TiceSex.male, 17.9), 100);
      expect(ticeBmiScore(TiceSex.male, 21.0), 100);
      expect(ticeBmiScore(TiceSex.male, 23.9), 100);
      expect(ticeBmiScore(TiceSex.male, 24.0), 80); // 超重
      expect(ticeBmiScore(TiceSex.male, 27.9), 80);
      expect(ticeBmiScore(TiceSex.male, 28.0), 60); // 肥胖
      expect(ticeBmiScore(TiceSex.male, 33.0), 60);
    });

    test('女生低体重 / 正常的分界是 17.1 / 17.2', () {
      expect(ticeBmiScore(TiceSex.female, 17.1), 80);
      expect(ticeBmiScore(TiceSex.female, 17.2), 100);
      expect(ticeBmiScore(TiceSex.female, 24.0), 80);
      expect(ticeBmiScore(TiceSex.female, 28.0), 60);
    });

    test('轴是四段、按 BMI 数值排，不是递增', () {
      final segs = ticeBmiSegments(TiceSex.male);
      expect(segs.length, 4);
      expect(segs.map((s) => s.score).toList(), [80, 100, 80, 60]);
      // 分数不单调 → 颜色（等级）也不单调，这正是「中间满分」的形态
      expect(ticeGradeText(segs[0].score), '良好');
      expect(ticeGradeText(segs[1].score), '优秀');
      expect(ticeGradeText(segs[2].score), '良好');
      expect(ticeGradeText(segs[3].score), '及格');
      expect(segs.first.from, 0);
      expect(segs.last.to, 1);
      for (var i = 1; i < segs.length; i++) {
        expect(segs[i].from, closeTo(segs[i - 1].to, 1e-9));
        expect(segs[i].to, greaterThan(segs[i].from));
      }
    });

    test('估分反推：三个分档都能反推出落在该档的 BMI', () {
      for (final score in [100.0, 80.0, 60.0]) {
        final bmi = ticeBmiValueForScore(TiceSex.male, score);
        expect(ticeBmiScore(TiceSex.male, bmi), score);
      }
    });
  });

  group('细刻度轴（总局表格的细度）', () {
    test('每一档一段，20 档 = 20 段，且位置连续、首尾到底', () {
      final s = ticeItemStandardOf(
        TiceItemKind.vitalCapacity,
        TiceSex.male,
        TiceYearLevel.lower,
      )!;
      final segs = s.segments;
      expect(segs.length, s.bands.length);
      expect(segs.length, 20);
      expect(segs.first.from, closeTo(0, 1e-9));
      expect(segs.last.to, closeTo(1, 1e-9));
      for (var i = 1; i < segs.length; i++) {
        expect(segs[i].from, closeTo(segs[i - 1].to, 1e-9));
        expect(segs[i].to, greaterThan(segs[i].from));
      }
      // 左 = 最差、右 = 最好
      expect(segs.first.score, 10);
      expect(segs.last.score, 100);
    });

    test('跑步类「不及格段很宽」——段宽反映真实成绩区间，不是等宽', () {
      final s = ticeItemStandardOf(
        TiceItemKind.enduranceRun,
        TiceSex.male,
        TiceYearLevel.lower,
      )!;
      final segs = s.segments;
      final worst = segs.first; // 10 档（6'12"）
      final top = segs.last; // 100 档
      expect(worst.score, 10);
      expect(top.score, 100);
      // 10 档覆盖 20 秒（6'12" 往慢里），100 档只覆盖 5 秒
      expect(worst.span, greaterThan(top.span));
    });

    test('原始成绩在轴上的位置：满分档靠右、最低档靠左', () {
      final s = ticeItemStandardOf(
        TiceItemKind.sprint50,
        TiceSex.male,
        TiceYearLevel.lower,
      )!;
      expect(s.fractionOfValue(6.7), greaterThan(0.9));
      expect(s.fractionOfValue(10.1), closeTo(0, 1e-9));
      expect(s.fractionOfValue(5.0), 1); // 极值夹到右端
      expect(s.fractionOfValue(12.0), 0);
    });
  });

  group('得分 ↔ 原始成绩 双向（估分两个输入框）', () {
    test('每一档都能反推回去（往返一致）', () {
      for (final sex in TiceSex.values) {
        for (final level in TiceYearLevel.values) {
          for (final kind in TiceItemKind.values) {
            if (kind == TiceItemKind.bmi) continue;
            final std = ticeItemStandardOf(kind, sex, level);
            if (std == null) continue;
            for (final band in std.bands) {
              final raw = std.rawForScore(band.score);
              expect(
                std.scoreForValue(raw),
                band.score,
                reason:
                    '${kind.name}/${sex.name}/${level.name} '
                    'score=${band.score} raw=$raw',
              );
            }
          }
        }
      }
    });

    test('档与档之间的分数按线性插值反推', () {
      final s = ticeItemStandardOf(
        TiceItemKind.sprint50,
        TiceSex.male,
        TiceYearLevel.lower,
      )!;
      // 74 分 = 7.7 秒、72 分 = 7.9 秒 → 73 分落在 7.8
      expect(s.rawForScore(74), 7.7);
      expect(s.rawForScore(73), closeTo(7.8, 1e-9));
      expect(s.rawForScore(72), 7.9);
      expect(s.rawForScore(120), s.bands.first.value);
      expect(s.rawForScore(0), s.bands.last.value);
    });

    test('耐力跑成绩文本：3:47 / 3\'47" / 227 秒 都能认', () {
      expect(parseTiceRunSeconds('3:47'), 227);
      expect(parseTiceRunSeconds("3'47''"), 227);
      expect(parseTiceRunSeconds('227'), 227);
      expect(parseTiceRunSeconds('3:75'), isNull);
      expect(formatTiceRunSeconds(227), "3'47\"");
    });
  });

  group('加权总分', () {
    test('凑满七项 = 官方口径 Σ(单项得分 × 权重)', () {
      final all = {for (final k in TiceItemKind.values) k: 80.0};
      expect(ticeWeightedTotal(all), 80);
    });

    test('只填几项时按已给权重归一，立刻能看到大概多少分', () {
      final partial = {
        TiceItemKind.bmi: 80.0, // 15
        TiceItemKind.sprint50: 70.0, // 20
      };
      expect(ticeWeightedTotal(partial), closeTo(74.2857, 1e-4));
    });

    test('一项都没有 → null', () {
      expect(ticeWeightedTotal(const {}), isNull);
    });

    test('用户 2026-11-09 的例子：只出 a、b 时按这两项的权重归一', () {
      // 口径：(80×0.15 + 70×0.25) / 0.4 = 73.75；
      // 不是 80×0.15 + 70×0.25 = 29.5，也不是把缺项按 0 补齐。
      const a = 80.0, b = 70.0;
      const normalized = (a * 0.15 + b * 0.25) / (0.15 + 0.25);
      expect(normalized, closeTo(73.75, 1e-9));
      expect(normalized, isNot(closeTo(a * 0.15 + b * 0.25, 1e-9)));

      // 换成表里真实的权重（BMI 15 + 50 米 20）：分母 35 而不是 100
      final partial = {TiceItemKind.bmi: a, TiceItemKind.sprint50: b};
      expect(ticeWeightedTotal(partial), closeTo(74.2857, 1e-4));
    });
  });

  group('学年总分：缺项时按已有项归一（用户 2026-11-09）', () {
    test('七项齐了才认官方 totalScore（它可能含附加分）', () {
      final run = TiceScoreRun(
        year: 2025,
        actualTotal: 101.5,
        projectedTotal: 98,
        scoredItems: 7,
      );
      expect(run.isComplete, isTrue);
      expect(run.usesProjection, isFalse);
      expect(run.effective, 101.5);
      expect(run.sourceLabel, '实测');
      expect(run.partialHint, isNull);
    });

    test('只测了 5 项 → 用 5 项归一的加权分，不用官方那个「缺项算 0」的总分', () {
      final run = TiceScoreRun(
        year: 2025,
        actualTotal: 60, // 平台按七项固定权重、缺的两项算 0
        projectedTotal: 82.6, // 五项归一
        scoredItems: 5,
      );
      expect(run.isComplete, isFalse);
      expect(run.usesProjection, isTrue);
      expect(run.effective, 82.6);
      expect(run.sourceLabel, '折算');
      expect(run.partialHint, '按已测 5/7 项折算');
      expect(run.missingItems, 2);
      expect(run.isMixed, isTrue);
    });

    test('有估分 → 按估分走（不再看官方总分），标签仍是「估分」', () {
      final run = TiceScoreRun(
        year: 2025,
        actualTotal: 60,
        projectedTotal: 88,
        scoredItems: 7,
        estimatedItems: 1,
      );
      expect(run.usesProjection, isTrue);
      expect(run.effective, 88);
      expect(run.sourceLabel, '估分');
      // 七项齐了但动过估分 → 不需要「折算」提示
      expect(run.partialHint, isNull);
    });
  });

  group('总评成绩（前三次各 1/6 + 第四次 1/2，按已出学年归一）', () {
    TiceScoreRun run(int year, double? score, {int estimates = 0}) =>
        TiceScoreRun(
          year: year,
          actualTotal: score,
          projectedTotal: score,
          scoredItems: 7,
          estimatedItems: estimates,
        );

    test('前三次平均 × 50% + 第四次 × 50%', () {
      final overall = TiceOverall(
        runs: [run(2022, 80), run(2023, 70), run(2024, 60), run(2025, 50)],
      );
      expect(overall.firstThreeAverage, 70);
      expect(overall.fourthScore, 50);
      expect(overall.overall, 60);
      expect(overall.passed, isTrue);
    });

    test('缺考的年次不计入（不是按 0 分补位），权重按固定档位归一', () {
      final overall = TiceOverall(
        runs: [run(2022, 80), run(2023, null), run(2024, 60), run(2025, 50)],
      );
      expect(overall.firstThreeAverage, 70); // (80 + 60) / 2
      // 关键：第 2 次缺考，它的 1/6 **不会**摊到别处，而是从分母里去掉：
      // (80×1/6 + 60×1/6 + 50×1/2) / (1/6 + 1/6 + 1/2) = 58.0
      expect(overall.overall, closeTo(58.0, 1e-9));
      expect(overall.coverageHint, '按已出 3/4 次折算');
      expect(overall.missingHint, contains('第 2 次'));
    });

    test('第四学年还没成绩 → 仍按已出的三次折算，不是算不出来', () {
      final overall = TiceOverall(
        runs: [run(2022, 90), run(2023, 90), run(2024, 90), run(2025, null)],
      );
      // 三次 90 各 1/6 → 权重和 1/2 → 90
      expect(overall.overall, 90);
      expect(overall.passed, isTrue);
      expect(overall.hasAllRuns, isFalse);
      expect(overall.coverageHint, '按已出 3/4 次折算');
      expect(overall.missingHint, contains('第 4 次'));
    });

    test('只出了第 1 次 → 总评就是那一次的分（按 1/6 归一到它自己）', () {
      final overall = TiceOverall(
        runs: [
          run(2022, 82.5),
          run(2023, null),
          run(2024, null),
          run(2025, null),
        ],
      );
      expect(overall.overall, 82.5);
      expect(overall.coverageHint, '按已出 1/4 次折算');
    });

    test('只出前两次 → 两次平均；只出第 1 次与第四次 → 按 1/6 与 1/2 归一到 2/3', () {
      final two = TiceOverall(
        runs: [run(2022, 80), run(2023, 70), run(2024, null), run(2025, null)],
      );
      expect(two.overall, 75); // (80+70)/2

      final firstAndFourth = TiceOverall(
        runs: [run(2022, 80), run(2023, null), run(2024, null), run(2025, 50)],
      );
      // (80×1/6 + 50×1/2) / (1/6 + 1/2) = 57.5
      expect(firstAndFourth.overall, closeTo(57.5, 1e-9));
      expect(firstAndFourth.coverageHint, '按已出 2/4 次折算');
    });

    test('一次都没出 → null（这时候才真的「待测」）', () {
      final none = TiceOverall(
        runs: [
          run(2022, null),
          run(2023, null),
          run(2024, null),
          run(2025, null),
        ],
      );
      expect(none.overall, isNull);
      expect(none.passed, isFalse);
      expect(none.countedRuns, isEmpty);
    });

    test('四次权重：前三次各 1/6、第四次 1/2，合计 1（所以全出时等价于 50/50）', () {
      expect(TiceOverall.weightAt(0), closeTo(1 / 6, 1e-9));
      expect(TiceOverall.weightAt(1), closeTo(1 / 6, 1e-9));
      expect(TiceOverall.weightAt(2), closeTo(1 / 6, 1e-9));
      expect(TiceOverall.weightAt(3), closeTo(0.5, 1e-9));
      final sum = [
        0,
        1,
        2,
        3,
      ].map(TiceOverall.weightAt).reduce((a, b) => a + b);
      expect(sum, closeTo(1, 1e-9));
    });

    test('50 分是分界：正好 50 达线，49.9 不达线（不发毕业证）', () {
      expect(ticeOverallPassLine, 50);
      final pass = TiceOverall(
        runs: [run(2022, 50), run(2023, 50), run(2024, 50), run(2025, 50)],
      );
      expect(pass.overall, 50);
      expect(pass.passed, isTrue);

      final fail = TiceOverall(
        runs: [run(2022, 49.8), run(2023, 50), run(2024, 50), run(2025, 50)],
      );
      expect(fail.overall!, lessThan(50));
      expect(fail.passed, isFalse);
    });

    test('有估分就按估分算（「如果这样考会怎样」），来源标「估分」', () {
      final overall = TiceOverall(
        runs: [
          run(2022, 70),
          run(2023, 70),
          run(2024, 70),
          TiceScoreRun(
            year: 2025,
            actualTotal: 60,
            projectedTotal: 80,
            scoredItems: 7,
            estimatedItems: 2,
          ),
        ],
      );
      expect(overall.fourth!.effective, 80);
      expect(overall.fourth!.sourceLabel, '估分');
      expect(overall.overall, 75);
    });

    test('没估分就用官方总分（官方总分可能含加分，不能被加权值顶掉）', () {
      final r = TiceScoreRun(
        year: 2025,
        actualTotal: 101.5,
        projectedTotal: 98,
        scoredItems: 7,
      );
      expect(r.usesProjection, isFalse);
      expect(r.effective, 101.5);
      expect(r.sourceLabel, '实测');
    });
  });

  group('未测学年的共同最低目标（最终总评严格 > 50）', () {
    TiceOverall fromScores(List<double?> scores) => TiceOverall(
      runs: [
        for (var i = 0; i < scores.length; i++)
          TiceScoreRun(year: 2025 + i, actualTotal: scores[i], scoredItems: 7),
      ],
    );

    test('67.8、86.7 后的两年共同目标是 36.4，且不计入当前总评', () {
      final overall = fromScores([67.8, 86.7, null, null]);
      expect(overall.remainingTargetScore, 36.4);
      expect(overall.overall, closeTo(77.25, 1e-9));
      expect(overall.countedRuns.length, 2);
      expect(overall.runs[2].effective, isNull);
      expect(overall.runs[3].effective, isNull);
    });

    test('三年都是 70，第四年需 30.1；恰好 30 只得到总评 50', () {
      expect(fromScores([70, 70, 70, null]).remainingTargetScore, 30.1);
      expect(fromScores([70, 70, 70, 30]).overall, 50);
      expect(fromScores([70, 70, 70, 30.1]).overall!, greaterThan(50));
    });

    test('全部未测需 50.1；全部已测及空数据不再产生目标', () {
      expect(fromScores([null, null, null, null]).remainingTargetScore, 50.1);
      expect(fromScores([60, 70, 80, 90]).remainingTargetScore, isNull);
      expect(fromScores([]).remainingTargetScore, isNull);
    });

    test('已有贡献足够时目标为 0，恰好抵满 50 时仍需 0.1', () {
      expect(fromScores([110, 110, 110, null]).remainingTargetScore, 0);
      expect(fromScores([100, 100, 100, null]).remainingTargetScore, 0.1);
    });

    test('真实 0 分参与计算；目标超过 100 时不虚假钳制', () {
      final overall = fromScores([0, 0, 0, null]);
      expect(overall.countedRuns.length, 3);
      expect(overall.remainingTargetScore, 100.1);
    });

    test('估分使用有效成绩；新增一个成绩后自动降低剩余目标', () {
      final overall = TiceOverall(
        runs: [
          const TiceScoreRun(year: 2025, actualTotal: 67.8),
          const TiceScoreRun(year: 2026, actualTotal: 86.7),
          const TiceScoreRun(
            year: 2027,
            actualTotal: 60,
            projectedTotal: 100,
            estimatedItems: 1,
          ),
          const TiceScoreRun(year: 2028),
        ],
      );
      expect(overall.remainingTargetScore, 15.2);
    });

    test('一位小数目标足够严格超过50；再少0.1就不够', () {
      for (final scores in <List<double?>>[
        [67.8, 86.7, null, null],
        [70, 70, 70, null],
        [null, null, null, null],
        [100, 100, 100, null],
        [0, 0, 0, null],
        [null, 25.3, 60.4, 55.7],
        [99.9, 99.9, 99.9, null],
      ]) {
        final target = fromScores(scores).remainingTargetScore!;
        final filled = [for (final score in scores) score ?? target];
        final lower = [for (final score in scores) score ?? (target - 0.1)];
        expect(fromScores(filled).overall!, greaterThan(50), reason: '$scores');
        expect(
          fromScores(lower).overall!,
          lessThanOrEqualTo(50 + 1e-9),
          reason: '$scores',
        );
      }
    });
  });

  group('估分弹层：两个输入框联动（用户 2026-11-07 第 2 条）', () {
    Future<void> openSheet(WidgetTester tester, TiceItemKind kind) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showTiceEstimateSheet(
                    context,
                    kind: kind,
                    sex: TiceSex.male,
                    level: TiceYearLevel.lower,
                    title: '估分',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    String textOf(WidgetTester tester, String key) =>
        tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

    testWidgets('改原始成绩 → 单项得分自动变', (tester) async {
      await openSheet(tester, TiceItemKind.sprint50);
      await tester.enterText(
        find.byKey(const Key('ticeEstimateRawField')),
        '7.6',
      );
      await tester.pump();
      expect(textOf(tester, 'ticeEstimateScoreField'), '74');
    });

    testWidgets('改单项得分 → 原始成绩自动变', (tester) async {
      await openSheet(tester, TiceItemKind.sprint50);
      await tester.enterText(
        find.byKey(const Key('ticeEstimateScoreField')),
        '80',
      );
      await tester.pump();
      expect(textOf(tester, 'ticeEstimateRawField'), '7.1');
    });

    testWidgets('耐力跑按「分:秒」输入', (tester) async {
      await openSheet(tester, TiceItemKind.enduranceRun);
      await tester.enterText(
        find.byKey(const Key('ticeEstimateRawField')),
        '3:47',
      );
      await tester.pump();
      expect(textOf(tester, 'ticeEstimateScoreField'), '78');
      await tester.enterText(
        find.byKey(const Key('ticeEstimateScoreField')),
        '90',
      );
      await tester.pump();
      // 90 分 = 3'27"
      expect(textOf(tester, 'ticeEstimateRawField'), "3'27\"");
    });

    testWidgets('BMI 弹层同样双向（中间满分）', (tester) async {
      await openSheet(tester, TiceItemKind.bmi);
      await tester.enterText(
        find.byKey(const Key('ticeEstimateRawField')),
        '17.8',
      );
      await tester.pump();
      expect(textOf(tester, 'ticeEstimateScoreField'), '80');
      await tester.enterText(
        find.byKey(const Key('ticeEstimateRawField')),
        '21',
      );
      await tester.pump();
      expect(textOf(tester, 'ticeEstimateScoreField'), '100');
    });
  });

  group('标准表（自绘 UI，用户 2026-11-07「不要图片表格」）', () {
    Future<void> openTable(
      WidgetTester tester, {
      TiceItemKind initialKind = TiceItemKind.vitalCapacity,
      Map<TiceItemKind, double?> scores = const {
        TiceItemKind.vitalCapacity: 78,
      },
      Map<TiceItemKind, double?> raws = const {
        TiceItemKind.vitalCapacity: 4180,
        TiceItemKind.bmi: 17.8,
      },
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showTiceStandardSheet(
                    context,
                    sex: TiceSex.male,
                    level: TiceYearLevel.lower,
                    initialKind: initialKind,
                    scores: scores,
                    raws: raws,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('按行渲染国标档位：两列年级段的值都在表里', (tester) async {
      await openTable(tester);
      // 100 档：大一大二 5040 / 大三大四 5140
      expect(find.text('5040'), findsOneWidget);
      expect(find.text('5140'), findsOneWidget);
      // 60 档：3100 / 3200
      expect(find.text('3100'), findsOneWidget);
      // 20 行档位 + 表头，得分列齐全
      for (final score in [100, 95, 90, 85, 80, 78, 76, 74, 72]) {
        expect(find.text('$score'), findsWidgets, reason: 'score=$score');
      }
      expect(find.text('肺活量 · 毫升'), findsOneWidget);
      expect(find.text('权重 15%'), findsOneWidget);
    });

    Future<void> selectKind(
      WidgetTester tester,
      TiceItemKind kind,
      TiceSex sex,
    ) async {
      final chip = find.descendant(
        of: find.byType(AppSegmentedControl<TiceItemKind>),
        matching: find.text(kind.labelFor(sex)),
      );
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    List<TableRow> highlightedRows(WidgetTester tester) => tester
        .widget<Table>(find.byType(Table))
        .children
        .skip(1)
        .where((row) => row.decoration != null)
        .toList();

    testWidgets('兼容入口进入独立 Scaffold 页面并可返回', (tester) async {
      await openTable(tester);
      expect(find.byType(TiceStandardScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TiceStandardScreen),
          matching: find.byType(Scaffold),
        ),
        findsOneWidget,
      );
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        ModalRoute.of(tester.element(find.byType(TiceStandardScreen))),
        isA<MaterialPageRoute<void>>(),
      );
      expect(find.text('体测评分标准'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(find.byType(TiceStandardScreen), findsNothing);
    });

    testWidgets('男女切换更新标准值，另一性别无本人高亮，切回恢复', (tester) async {
      await openTable(tester);
      Text scoreText(String score) =>
          tester.widget<Text>(find.text(score).first);

      expect(find.text('5040'), findsOneWidget);
      expect(find.text('5140'), findsOneWidget);
      expect(highlightedRows(tester), hasLength(1));
      expect(scoreText('78').style!.fontWeight, FontWeight.w700);

      await tester.tap(find.text('女生'));
      await tester.pumpAndSettle();
      expect(find.text('3400'), findsNWidgets(2));
      expect(find.text('3450'), findsOneWidget);
      expect(find.text('5040'), findsNothing);
      expect(highlightedRows(tester), isEmpty);
      expect(scoreText('78').style!.fontWeight, FontWeight.w500);

      await tester.tap(find.text('男生'));
      await tester.pumpAndSettle();
      expect(find.text('5040'), findsOneWidget);
      expect(highlightedRows(tester), hasLength(1));
      expect(scoreText('78').style!.fontWeight, FontWeight.w700);
    });

    testWidgets('七项可切换，男女项目名称、单位与耐力跑标准同步', (tester) async {
      await openTable(tester);
      for (final kind in TiceItemKind.values) {
        await selectKind(tester, kind, TiceSex.male);
        expect(
          find.text(
            '${kind.labelFor(TiceSex.male)} · '
            '${kind.unitFor(TiceSex.male)}',
          ),
          findsOneWidget,
        );
      }
      expect(find.text("3'17\""), findsOneWidget);

      await tester.tap(find.text('女生'));
      await tester.pumpAndSettle();
      expect(find.text('800 米跑 · 分·秒'), findsOneWidget);
      expect(find.text("3'18\""), findsOneWidget);
      expect(find.text('1000 米跑'), findsNothing);
      expect(find.text('引体向上'), findsNothing);

      await selectKind(tester, TiceItemKind.pullUpSitUp, TiceSex.female);
      expect(find.text('仰卧起坐 · 次'), findsOneWidget);
      expect(tester.widget<Table>(find.byType(Table)).children, hasLength(21));
      await tester.tap(find.text('男生'));
      await tester.pumpAndSettle();
      expect(find.text('引体向上 · 次'), findsOneWidget);
      expect(tester.widget<Table>(find.byType(Table)).children, hasLength(16));
    });

    testWidgets('BMI 切换区间且不沿用本人高亮，切回后恢复', (tester) async {
      await openTable(tester, initialKind: TiceItemKind.bmi);
      expect(find.text('身高体重 · BMI'), findsOneWidget);
      expect(find.text('≤17.8'), findsOneWidget);
      expect(find.text('17.9~23.9'), findsOneWidget);
      expect(highlightedRows(tester), hasLength(1));
      expect(
        tester
            .widget<Table>(find.byType(Table))
            .children
            .indexOf(highlightedRows(tester).single),
        1,
      );

      await tester.tap(find.text('女生'));
      await tester.pumpAndSettle();
      expect(find.text('≤17.1'), findsOneWidget);
      expect(find.text('17.2~23.9'), findsOneWidget);
      expect(find.text('≤17.8'), findsNothing);
      expect(highlightedRows(tester), isEmpty);

      await tester.tap(find.text('男生'));
      await tester.pumpAndSettle();
      expect(find.text('≤17.8'), findsOneWidget);
      expect(highlightedRows(tester), hasLength(1));
      expect(
        tester
            .widget<Table>(find.byType(Table))
            .children
            .indexOf(highlightedRows(tester).single),
        1,
      );
    });

    testWidgets('直接 screen 入口采用女生和大三大四参数，系统返回有效', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const TiceStandardScreen(
                      sex: TiceSex.female,
                      level: TiceYearLevel.upper,
                      initialKind: TiceItemKind.vitalCapacity,
                      scores: {TiceItemKind.vitalCapacity: 80},
                    ),
                  ),
                ),
                child: const Text('open direct'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open direct'));
      await tester.pumpAndSettle();
      final switcher = tester.widget<AppSegmentedControl<TiceSex>>(
        find.byKey(const Key('ticeStandardSexSwitch')),
      );
      expect(switcher.selected, {TiceSex.female});
      expect(
        tester.widget<Text>(find.text('大三大四')).style!.fontWeight,
        FontWeight.w700,
      );
      expect(highlightedRows(tester), hasLength(1));
      await tester.tap(find.text('男生'));
      await tester.pumpAndSettle();
      expect(highlightedRows(tester), isEmpty);
      await tester.tap(find.text('女生'));
      await tester.pumpAndSettle();
      expect(highlightedRows(tester), hasLength(1));

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('open direct'), findsOneWidget);
      expect(find.byType(TiceStandardScreen), findsNothing);
    });
  });

  test('等级文字与接口 totalClass 同口径', () {
    expect(ticeGradeText(90), '优秀');
    expect(ticeGradeText(89.9), '良好');
    expect(ticeGradeText(80), '良好');
    expect(ticeGradeText(79.9), '及格');
    expect(ticeGradeText(60), '及格');
    expect(ticeGradeText(59.9), '不及格');
    expect(ticeGradeText(0), '不及格');
  });
}
