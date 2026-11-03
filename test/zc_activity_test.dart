import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_activity.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_foreign.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_honor.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_rules.dart';

void main() {
  group('zcSplitExample', () {
    test('中文括号 + 反斜杠拆分', () {
      final s = zcSplitExample('志愿服务（例 敬老院\\社区）');
      expect(s.has, isTrue);
      expect(s.base, '志愿服务');
      expect(s.examples, ['敬老院', '社区']);
    });

    test('半角括号 + 正斜杠拆分', () {
      final s = zcSplitExample('学生工作(例 班委/团支书)');
      expect(s.has, isTrue);
      expect(s.base, '学生工作');
      expect(s.examples, ['班委', '团支书']);
    });

    test('多分隔符（、，；）合并拆分', () {
      final s = zcSplitExample('体育活动（例 篮球、羽毛球，拔河;长跑）');
      expect(s.examples, ['篮球', '羽毛球', '拔河', '长跑']);
    });

    test('冒号后接例的写法', () {
      final s = zcSplitExample('讲座（例：学术报告\\职业规划）');
      expect(s.base, '讲座');
      expect(s.examples, ['学术报告', '职业规划']);
    });

    test('无（例…）格式返回 has=false', () {
      final s = zcSplitExample('国家级');
      expect(s.has, isFalse);
      expect(s.base, '国家级');
    });

    test('真实样例：档位（枚举…等）去尾「等」', () {
      final s = zcSplitExample('国家级（征兵入伍/西部计划/三支一扶等）');
      expect(s.has, isTrue);
      expect(s.base, '国家级');
      expect(s.examples, ['征兵入伍', '西部计划', '三支一扶']);
    });

    test('真实样例 + catalog 分值尾缀（嵌套括号）', () {
      final s = zcSplitExample('国家级（征兵入伍/西部计划/三支一扶等）（5 分）');
      expect(s.has, isTrue);
      expect(s.base, '国家级');
      expect(s.examples, ['征兵入伍', '西部计划', '三支一扶']);
    });

    test('HTML 原稿形态（分值在括号外）', () {
      final s = zcSplitExample('国家级（征兵入伍/退役证书、西部计划、三支一扶）5 分');
      expect(s.has, isTrue);
      expect(s.base, '国家级');
      expect(s.examples, ['征兵入伍', '退役证书', '西部计划', '三支一扶']);
    });

    test('括号内单一项 + 括号外斜杠 → 不拆', () {
      final s = zcSplitExample('校级（市厅级）好人好事表扬信/入选好事月月评');
      expect(s.has, isFalse);
      expect(s.base, '校级（市厅级）好人好事表扬信/入选好事月月评');
      expect(s.examples, isEmpty);
    });

    test('例项全空视为未命中', () {
      final s = zcSplitExample('xx（例 ，、）');
      expect(s.has, isFalse);
    });
  });

  group('zcActivityItems', () {
    test('竞赛目录：含三大顶尖赛、数量充足、末项为其他', () {
      final spec = zcTypeSpecOf[ZcTypeId.contest]!;
      final items = zcActivityItems(spec);
      expect(items.length, greaterThan(140));
      final names = items.map((e) => e.title).toList();
      expect(names, contains('中国国际大学生创新大赛'));
      expect(names, contains('全国大学生数学建模竞赛'));
      expect(names, anyElement(startsWith('江西省大学生科技创新竞赛 ')));
      // 类别已回填
      expect(
        items.firstWhere((e) => e.title == '中国国际大学生创新大赛').cat,
        'c1',
      );
      final last = items.last;
      expect(last.other, isTrue);
      expect(last.title, '其他比赛（手动录入）');
    });

    test('外语：候选 = 目录里的证书名目（得分按表 10 档位识别）', () {
      final spec = zcTypeSpecOf[ZcTypeId.foreign]!;
      final items = zcActivityItems(spec);
      expect(items.length, zcForeignCertNames.length);
      expect(items.map((e) => e.title), zcForeignCertNames);
      expect(items.first.title, '雅思');
      expect(items.first.namePrefill, '雅思');
      expect(
        items.map((e) => e.namePrefill),
        everyElement(isNotNull),
        reason: '点选即回填证书名',
      );
      expect(
        items.every((e) => e.levelIdx == null),
        isTrue,
        reason: '档位不参与（分值由原始成绩查表 10 得出）',
      );
      expect(
        zcForeignCertNames.length,
        lessThan(zcForeignLevels.length),
        reason: '相邻档合并成一个名目',
      );
    });

    test('优秀事迹：国家级档枚举扁平化 + 其他兜底 + 余档保留', () {
      final spec = zcTypeSpecOf[ZcTypeId.deed]!;
      final items = zcActivityItems(spec);
      // 第一档拆出 3 例 + 1 个「其他 国家级」，其余 4 档原样平铺。
      expect(items.length, 8);
      final g1 = items.where((e) => e.levelIdx == 0).toList();
      expect(g1.map((e) => e.title), containsAll(['征兵入伍', '西部计划', '三支一扶', '其他 国家级']));
      expect(
        items.firstWhere((e) => e.title == '征兵入伍').namePrefill,
        '征兵入伍',
      );
      expect(items.firstWhere((e) => e.title == '其他 国家级').other, isTrue);
      // 无枚举的档位保持原文案（含 catalog 分值尾缀）平铺。
      expect(
        items.map((e) => e.title),
        contains('校级（市厅级）好人好事表扬信/入选好事月月评（3 分）'),
      );
    });
  });

  // 用户 2026-10-12：「材料库-个人荣誉/团体荣誉可以直接给出若干待选项，
  // 参考我们的学校的文件《荣誉体系》」→ 候选 = 文件第六条逐项（`zc_honor.dart`）。
  group('荣誉称号候选（学校《荣誉体系》）', () {
    test('个人荣誉：候选 = 荣誉名称，点选即回填名称 + 按级别预选档位', () {
      final items = zcActivityItems(zcTypeSpecOf[ZcTypeId.honorP]!);
      final names = items.map((e) => e.title).toList();
      // 国家级个人荣誉（（一））。
      expect(names, containsAll(['国家奖学金', '国家励志奖学金']));
      // 校级个人综合荣誉（（二）1）。⚠ 「（标兵）」是另一个荣誉 → 拆成两条
      // （2026-11-03 用户：「优秀学生 / 优秀学生标兵、优秀学生干部 / 优秀学生干部标兵，
      // 还有一个班集体的，这些应该分开，而不是混为一谈」）。
      expect(
        names,
        containsAll([
          '信毅荣誉奖章（校长奖学金）',
          '“映山红”学生党员先锋',
          '优秀学生',
          '优秀学生标兵',
          '优秀学生干部',
          '优秀学生干部标兵',
          '优秀团员',
          '优秀团干',
          '优秀团干标兵',
          '优秀毕业生',
          '第二课堂荣誉奖章',
        ]),
      );
      // 校级个人单项荣誉（（二）2，四个系列）。
      expect(
        names,
        containsAll([
          '道德模范之星',
          '最美团支部书记',
          '学业之星',
          '创美之星',
          '国防贡献奖',
          '公益之星',
          '体育之星',
          '“三下乡”社会实践先进个人',
          '自强之星',
          '自强之星标兵',
          '勤工助学先进个人',
        ]),
      );
      expect(
        names,
        isNot(contains('优秀学生（标兵）')),
        reason: '基础荣誉与标兵不许再合并成一个带括注的候选',
      );
      expect(
        names,
        isNot(contains('优秀学生干部（标兵）')),
      );
      expect(names.length, zcHonorPersonalCatalog.length);
      expect(names.length, 24, reason: '国家级 2 + 个人综合 11 + 个人单项 11');
      expect(
        items.every((e) => e.namePrefill == e.title),
        isTrue,
        reason: '点选即把荣誉名称写进材料名',
      );
      expect(
        items.map((e) => e.group),
        containsAll(['国家级 · 个人', '校级 · 个人综合', '校级 · 个人单项']),
      );
      // 级别索引 = 表 6 档位表的索引（国家级 0 / 校级 3）。
      expect(items.firstWhere((e) => e.title == '国家奖学金').levelIdx, 0);
      final schoolIdx = zcHonorPLevels.indexWhere((h) => h.$1 == '校级');
      expect(items.firstWhere((e) => e.title == '优秀学生').levelIdx, schoolIdx);
      expect(
        items.firstWhere((e) => e.title == '优秀学生标兵').levelIdx,
        schoolIdx,
      );
      expect(
        items.every((e) => e.levelIdx != null),
        isTrue,
        reason: '每条荣誉的级别都必须能在表 6 档位里找到',
      );
    });

    test('集体荣誉：只出集体项目（个人荣誉不混入），班集体 / 寝室同样拆标兵', () {
      final items = zcActivityItems(zcTypeSpecOf[ZcTypeId.honorG]!);
      final names = items.map((e) => e.title).toList();
      expect(
        names,
        containsAll([
          '先进班集体',
          '先进班集体标兵',
          '先进学生党支部',
          '五四红旗团支部',
          '优秀团支部',
          '活跃团支部',
          '优秀团小组',
          '“映山红”文明寝室',
          '“映山红”文明寝室标兵',
          '“三下乡”社会实践优秀服务队',
        ]),
      );
      expect(names, isNot(contains('先进班集体（标兵）')));
      expect(names.length, zcHonorCollectiveCatalog.length);
      expect(names.length, 10, reason: '集体综合 7 + 集体单项 3');
      expect(names, isNot(contains('国家奖学金')));
      expect(names, isNot(contains('优秀团员')));
      // 表 7 档位表没有「院级」→ 校级 = 第 3 档（两表前四档相同）。
      final schoolIdx = zcHonorGLevels.indexWhere((h) => h.$1 == '校级');
      expect(items.firstWhere((e) => e.title == '优秀团支部').levelIdx, schoolIdx);
      expect(
        items.firstWhere((e) => e.title == '先进班集体标兵').levelIdx,
        schoolIdx,
      );
    });

    test('搜索别名：三好学生 / 国奖 / 文明寝室的俗称都能命中', () {
      final personal = zcActivityItems(zcTypeSpecOf[ZcTypeId.honorP]!);
      List<String> hit(List<ZcActivityItem> items, String q) => [
        for (final e in items)
          if (zcActivityMatches(e, q)) e.title,
      ];
      expect(hit(personal, '三好学生'), contains('优秀学生'));
      expect(hit(personal, '国奖'), contains('国家奖学金'));
      expect(hit(personal, '优干'), contains('优秀学生干部'));
      // 「标兵」是一族：搜它要能把这六个标兵都捞出来。
      final biao = hit(personal, '标兵');
      expect(biao, containsAll(['优秀学生标兵', '优秀学生干部标兵', '优秀团干标兵', '自强之星标兵']));
      final collective = zcActivityItems(zcTypeSpecOf[ZcTypeId.honorG]!);
      expect(hit(collective, '文明寝室'), contains('“映山红”文明寝室'));
      expect(hit(collective, '标兵'), containsAll(['先进班集体标兵', '“映山红”文明寝室标兵']));
      expect(hit(collective, '红旗'), contains('五四红旗团支部'));
    });

    test('级别文案认不出 → null（不预选、也不会越界）', () {
      expect(zcHonorLevelIndex(zcHonorPLevels, '国家级'), 0);
      expect(zcHonorLevelIndex(zcHonorPLevels, '校级'), 3);
      expect(zcHonorLevelIndex(zcHonorPLevels, '院级'), 4);
      expect(
        zcHonorLevelIndex(zcHonorGLevels, '院级'),
        isNull,
        reason: '表 7 没有院级档，硬塞会越界',
      );
      expect(zcHonorLevelIndex(zcHonorPLevels, '不存在'), isNull);
    });
  });
}
