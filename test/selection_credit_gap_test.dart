/// 选课 ↔ 毕业学分**联动**的守卫（2026-10-11 · `docs/待办细化-2026-10-11.md` ①）。
///
/// 三件事一起钉住：
/// 1. **算法共用**：两页显示的「还差 X 学分」逐字相等（同一个 `buildCreditGap` /
///    `creditGapText`），且都从**同一个 provider** 取数 —— 源码守卫拦「各算一份」；
/// 2. **A 卡 / C 区块**：顶部缺口卡的明细里**只有方向与分值**，点名的只有必修课；
/// 3. **B 标签**：可选课程逐门贴「顶哪一项要求 / 该项已修满 / 认不出」三态；
///    拿不到学籍 / 培养方案时整块换成说明 + 重试，**不给空标签**。
///
/// 数据全是**合成**的（不掺任何真实学籍 / 成绩 / 课程）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/ims/course/data/models/assessment_method.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_nature.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/credit_hour.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/course_selection_screen.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_credit_gap_card.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_online_view.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/providers/credit_progress_provider.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/general_education_catalog.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/graduation_requirement.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/presentation/graduation_requirements_screen.dart';

// ───────────────────────── fixtures（全合成） ─────────────────────────

Course _course(
  String code,
  String name,
  double credit,
  String sub,
  CourseRequirement requirement,
) => Course(
  code: code,
  name: name,
  credit: credit,
  creditHour: const CreditHour(total: 32, lecture: 32, weekly: 2),
  mainCategory: '2024示例',
  subCategory: sub,
  tertiaryCategory: null,
  requirement: requirement,
  nature: CourseNature.theory,
  importance: CourseImportance.general,
  assessmentMethod: AssessmentMethod.exam,
  identification: '',
);

/// 本专业培养方案（理论课程）：3 门必修 + 三类专业选修各若干。
final _curriculum = Curriculum(
  year: 2025,
  collegeName: '示例学院',
  majorName: '示例专业',
  courses: [
    _course('1001', '高等数学', 5, '学科基础课', CourseRequirement.compulsory),
    _course('1002', '大学英语I', 2, '公共外语课', CourseRequirement.compulsory),
    _course('1003', '程序设计基础', 4, '学科基础课', CourseRequirement.compulsory),
    _course('2004', '六级英语专题', 2, '公共外语课', CourseRequirement.elective),
    _course('2005', '考研英语专题', 2, '公共外语课', CourseRequirement.elective),
    _course('2003', '管理学原理', 3, '学科开放课', CourseRequirement.elective),
    _course('2001', 'Linux操作系统', 2, '专业方向课', CourseRequirement.elective),
    _course('2002', '数学建模', 3, '专业方向课', CourseRequirement.elective),
  ],
);

/// 培养方案 · 实践环节（军事训练只在这张表里）。
const _practice = PracticeCurriculum(
  year: 2025,
  collegeName: '示例学院',
  majorName: '示例专业',
  stages: [
    PracticeStage(
      index: 1,
      code: '4001',
      name: '军事训练',
      credit: 2,
      category: '军训',
      assessment: '考查',
      weeks: 2,
    ),
    PracticeStage(
      index: 2,
      code: '4002',
      name: '毕业实习',
      credit: 4,
      category: '实习实训',
      assessment: '考查',
      weeks: 4,
    ),
  ],
);

/// 教务「毕业学分要求」表（项目名照实测原文的写法）。
const _requirements = <GraduationRequirement>[
  GraduationRequirement(index: 1, item: '2024公共外语选修课', credit: 2),
  GraduationRequirement(index: 2, item: '2024美育选修2学分', credit: 2),
  GraduationRequirement(index: 3, item: '2024科学、技术与方法选修2学分', credit: 2),
  GraduationRequirement(index: 4, item: '2024历史、政治与社会选修2学分', credit: 2),
  GraduationRequirement(index: 5, item: '2024哲学、思维与语言选修2学分', credit: 2),
  GraduationRequirement(index: 6, item: '2024学科开放选修课', credit: 3),
  GraduationRequirement(index: 7, item: '2024专业方向选修课', credit: 5),
  GraduationRequirement(index: 8, item: '合计', credit: 20, isTotal: true),
];

/// 通识课程库（一门美育课）。
const _catalog = GeneralEducationCatalog(
  revision: 'test',
  sourceName: 'test',
  sheets: [
    GeneralEducationSheet(
      title: '校内库（2024-2025级）',
      cohortFrom: 2024,
      cohortTo: 2025,
      courses: [
        GeneralEducationCourse(
          code: '5001',
          name: '工艺美术简史',
          credit: 1.5,
          module: GeneralEducationModule.aesthetic,
          sheetTitle: '校内库（2024-2025级）',
        ),
      ],
    ),
  ],
);

/// 已修成绩：两门必修 + 一门公共外语选修（修满该项）+ 一门专业方向选修。
const _taken = <TakenCourse>[
  TakenCourse(code: '1001', name: '高等数学', credit: 5, earned: 5),
  TakenCourse(code: '1002', name: '大学英语I', credit: 2, earned: 2),
  TakenCourse(code: '2004', name: '六级英语专题', credit: 2, earned: 2),
  TakenCourse(code: '2002', name: '数学建模', credit: 3, earned: 3),
];

/// 台账：必修 required 11 / earned 7 → 还差 4；选修各项还差 13；实践还差 6；合计 23。
GraduationCreditProgress _progress() => buildGraduationCreditProgress(
  requirements: _requirements,
  taken: _taken,
  curriculum: _curriculum,
  practice: _practice,
  catalog: _catalog,
  cohort: 2025,
);

GraduationCreditReport _report() =>
    GraduationCreditReport(progress: _progress());

/// 渲染出来的**全部**「还差 X 学分」（含嵌在长句里的，如「本次选完还差 23 学分」）。
Set<String> _gapTexts(WidgetTester tester) {
  final re = RegExp(r'还差 [0-9]+(?:\.[0-9]+)? 学分');
  final out = <String>{};
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText();
    if (s == null || s.isEmpty) continue;
    for (final m in re.allMatches(s)) {
      out.add(m.group(0)!);
    }
  }
  return out;
}

String _src(String path) => File(path).readAsStringSync();

Future<void> _pumpGraduation(
  WidgetTester tester,
  GraduationCreditReport report,
) async {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        graduationRequirementsProvider.overrideWith((ref) async => const []),
        graduationCreditReportProvider.overrideWith((ref) async => report),
      ],
      child: const MaterialApp(
        home: Scaffold(body: GraduationRequirementsScreen(showAppBar: false)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpGapCard(
  WidgetTester tester,
  CreditGap gap, {
  VoidCallback? onRetry,
  double width = 900,
  double height = 1400,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SelectionCreditGapCard(gap: gap, onRetry: onRetry),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const SelectionSession _session = SelectionSession(
  xktype: 2,
  xn: '2026',
  xqM: '0',
  xqName: '第一学期',
  xnxqDesc: '2026-2027学年第一学期',
  status: '200',
  message: '',
  isValidTimerange: true,
  kcfw: 'zxbnj',
  kcfwmc: '主修(本专业本学期)',
);

/// 四门可选课程：专业方向课 / 学科开放课 / 通识课程库里的美育课 / 认不出的课。
const List<OptionalCourse> _pool = [
  OptionalCourse(name: 'Linux操作系统', courseCode: '2001', credits: 2),
  OptionalCourse(name: '管理学原理', courseCode: '2003', credits: 3),
  OptionalCourse(name: '工艺美术简史', courseCode: '5001', credits: 1.5),
  OptionalCourse(name: '外专业某门课', courseCode: '9999', credits: 2),
];

void _noop(SelectionChannel _) {}

Future<void> _pumpOnlineView(
  WidgetTester tester,
  GraduationCreditReport report,
) async {
  tester.view.physicalSize = const Size(1100, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        graduationCreditReportProvider.overrideWith((ref) async => report),
        selectionSessionProvider.overrideWith((ref, channel) async => _session),
        selectionQuotaProvider.overrideWith(
          (ref, channel) async => SelectionQuota.empty,
        ),
        selectionScopeOptionsProvider.overrideWith(
          (ref, channel) async => const [
            CourseScope(code: 'zxbnj', name: '主修(本专业本学期)'),
          ],
        ),
        selectionDepartmentOptionsProvider.overrideWith(
          (ref, channel) async => const <CourseScope>[],
        ),
        selectionGradeMajorOptionsProvider.overrideWith(
          (ref, query) async => const [
            CourseScope(code: '2025|4401', name: '2025|示例专业'),
          ],
        ),
        optionalCoursesProvider.overrideWith(
          (ref, query) async => (courses: _pool, total: _pool.length),
        ),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SelectionOnlineView(
            channel: SelectionChannel.plan,
            onChannelChanged: _noop,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('缺口口径：唯一实现', () {
    test('★ 台账：合计 = 必修 + 选修各项 + 实践环节（各项溢出互不抵扣）', () {
      final gap = _report().gap;
      expect(gap.ready, isTrue);
      expect(gap.remaining, closeTo(4 + 13 + 6, 1e-9));
      expect(gap.remainingText, '还差 23 学分');
      for (final line in gap.lines) {
        expect(line.remainingText, creditGapText(line.remaining));
      }
      // 明细行只有「方向 + 分值」，根本不带课程清单
      final labels = gap.lines.map((l) => l.label).toList();
      expect(labels, contains('专业方向课'));
      expect(labels, contains('美育'));
      expect(labels, contains('实践环节'));
      // 还没修的必修课**可以**点名（培养方案直接得出，不会骗人）
      expect(gap.pendingCompulsory.map((c) => c.name), contains('程序设计基础'));
    });

    test('★ 明细行只报方向与分值：选修课名进不来', () {
      final gap = _report().gap;
      final text = [
        for (final l in gap.lines)
          '${l.title} ${l.label} ${l.rule} ${l.required} ${l.earned} '
              '${l.inProgress} ${l.poolCount} ${l.poolCredits}',
      ].join('|');
      for (final name in ['六级英语专题', '数学建模', '管理学原理', 'Linux操作系统']) {
        expect(text.contains(name), isFalse, reason: '「$name」是选修课，不该进缺口明细');
      }
    });

    test('算不出来时不许显示数字（「没取到」≠「没有缺口」）', () {
      final gap = buildCreditGap(GraduationCreditProgress.empty);
      expect(gap.ready, isFalse);
      expect(gap.missing.length, 3);
      expect(gap.totalText.contains('还差'), isFalse);
      expect(gap.headlineText.contains('还差'), isFalse);
      // 教务要求表读失败 = 同样算不出来
      final failed = buildCreditGap(_progress(), requirementsError: true);
      expect(failed.ready, isFalse);
      expect(failed.missingText.contains('毕业学分要求'), isTrue);
    });
  });

  testWidgets('★ 逐字相等：选课页顶部的每个「还差 X 学分」都能在毕业学分页逐字找到', (
    tester,
  ) async {
    final report = _report();

    await _pumpGraduation(tester, report);
    final onGraduation = _gapTexts(tester);
    expect(onGraduation, contains(report.gap.remainingText));
    expect(onGraduation.length, greaterThan(3));

    await _pumpGapCard(tester, report.gap);
    final onSelection = _gapTexts(tester);
    expect(onSelection, isNotEmpty);
    for (final text in onSelection) {
      expect(
        onGraduation,
        contains(text),
        reason: '选课页显示了「$text」，毕业学分页里找不到 —— 两页不是同一份实现',
      );
    }
    // 合计那一条：选课页主句 = 「本次选完」+ 毕业学分页那条合计
    expect(report.gap.totalText, '还差 23 学分');
    expect(report.gap.headlineText, '本次选完还差 23 学分');
  });

  group('A 卡 / C 区块（选课页顶部）', () {
    testWidgets('★ C 区块只点名必修课，绝不出现选修课名', (tester) async {
      await _pumpGapCard(tester, _report().gap);
      // 必修课名（培养方案直接得出）可以出现
      expect(find.textContaining('程序设计基础'), findsOneWidget);
      // 选修方向 + 分值要出现
      expect(find.textContaining('专业方向课'), findsWidgets);
      expect(find.textContaining('还差 23 学分'), findsOneWidget);
      // **任何**选修课名都不许出现
      for (final name in [
        '六级英语专题',
        '考研英语专题',
        '数学建模',
        '管理学原理',
        'Linux操作系统',
      ]) {
        expect(
          find.textContaining(name),
          findsNothing,
          reason: '「$name」是选修课，不该被点名',
        );
      }
    });

    testWidgets('★ 拿不到学籍 / 培养方案 → 整块换成说明 + 重试，不是空缺口', (
      tester,
    ) async {
      var retried = 0;
      await _pumpGapCard(
        tester,
        buildCreditGap(GraduationCreditProgress.empty),
        onRetry: () => retried++,
      );
      expect(find.textContaining('培养方案没取到'), findsOneWidget);
      expect(find.textContaining('还差'), findsNothing);
      await tester.tap(find.byKey(const Key('selectionGapRetry')));
      expect(retried, 1);
    });

    testWidgets('明细弹层列出全部要求项（仍不出现选修课名）', (tester) async {
      await _pumpGapCard(tester, _report().gap);
      await tester.tap(find.text('明细'));
      await tester.pumpAndSettle();
      expect(find.text('缺口明细'), findsOneWidget);
      expect(find.text('美育'), findsWidgets);
      expect(find.textContaining('数学建模'), findsNothing);
    });

    testWidgets('★ 极窄 280 宽也不溢出（卡上胶囊与必修课名都要能折行）', (tester) async {
      // 卡是固定卡、不在滚动区里，窄屏只能靠折行 —— 溢出会当场抛异常。
      await _pumpGapCard(tester, _report().gap, width: 280, height: 900);
      expect(tester.takeException(), isNull);
      // 卡的高度上限：矮窗口下由卡内滚动兜住，不许把 Column 顶出溢出条纹。
      expect(kSelectionGapCardMaxHeightFraction, greaterThan(0));
      expect(kSelectionGapCardMaxHeightFraction, lessThan(1));
    });
  });

  group('B 标签：可选课程顶哪一项要求', () {
    test('★ 三态齐备：顶某项要求 / 该项已修满 / 认不出', () {
      final targets = _progress().targets;
      expect(targets, isNotNull);
      final t = targets!;

      // ① 专业方向课（培养方案里有、教务要求表要它、还没修满）
      final linux = t.resolve(code: '2001', name: 'Linux操作系统')!;
      expect(linux.kind, CreditTargetKind.requirementItem);
      expect(linux.itemLabel, '专业方向课');
      expect(linux.itemSatisfied, isFalse);
      expect(linux.itemRemaining, closeTo(2, 1e-9));
      expect(
        selectionCourseCreditTagText(linux),
        '顶「专业方向课」· 该项还差 2 学分',
      );

      // ② 该项已修满（公共外语课：要求 2、已修 2）→ 选了是溢出、不抵扣别项
      final english = t.resolve(code: '2005', name: '考研英语专题')!;
      expect(english.itemLabel, '公共外语课');
      expect(english.itemSatisfied, isTrue);
      expect(
        selectionCourseCreditTagText(english),
        '「公共外语课」已修满，选了不抵扣别项',
      );

      // ③ 通识课程库里的课 → 顶通识模块（培养方案里只有占位课，靠课程库归位）
      final art = t.resolve(code: '5001', name: '工艺美术简史')!;
      expect(art.itemLabel, '美育');
      expect(selectionCourseCreditTagText(art), '顶「美育」· 该项还差 2 学分');

      // ④ 培养方案与通识课程库里都没有的课（跨年级 / 外专业）→ **认不出，不猜**
      final stranger = t.resolve(code: '9999', name: '外专业某门课')!;
      expect(stranger.kind, CreditTargetKind.unknown);
      expect(stranger.recognized, isFalse);
      expect(selectionCourseCreditTagText(stranger), startsWith('认不出'));

      // ⑤ 培养方案里的必修课 → 顶必修进度
      final required = t.resolve(code: '1003', name: '程序设计基础')!;
      expect(required.kind, CreditTargetKind.compulsory);
      expect(required.itemLabel, '必修课');
      expect(required.itemSatisfied, isFalse);
      expect(required.itemRemaining, closeTo(4, 1e-9));
    });

    testWidgets('★ 标签贴在 title 与 subtitle 之间，不并进那条 ` · ` 串', (tester) async {
      await _pumpOnlineView(tester, _report());
      expect(find.textContaining('顶「专业方向课」'), findsOneWidget);
      expect(find.textContaining('顶「学科开放课」'), findsOneWidget);
      expect(find.textContaining('顶「美育」'), findsOneWidget);
      expect(find.textContaining('认不出'), findsOneWidget);
      // 标签与「课程代码 · 学分 · 学时…」那条拼串是**两个** Text
      // （再塞进那条会双重截断 —— 用户 2026-10-11 明确点名的那条坑）
      final tag = tester.widget<Text>(
        find.textContaining('顶「专业方向课」').first,
      );
      expect(tag.data, isNotNull);
      expect(tag.data!.contains(' · '), isFalse);
      // 拼串本身还在（没被标签挤掉）
      expect(find.textContaining('2001 · 2 学分'), findsOneWidget);
    });

    testWidgets('★ 拿不到培养方案 → B 区块整块换成说明 + 重试，而不是空标签', (
      tester,
    ) async {
      await _pumpOnlineView(
        tester,
        const GraduationCreditReport(
          progress: GraduationCreditProgress.empty,
        ),
      );
      expect(find.textContaining('暂时无法判断每门课顶哪一项要求'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      for (final text in ['顶「', '已修满', '认不出']) {
        expect(find.textContaining(text), findsNothing, reason: text);
      }
    });
  });

  group('源码守卫：同一件事只有一个实现', () {
    test('A 卡是**固定**卡（两个 Tab 都在），且页面不自己拼缺口文案', () {
      final screen = _src(
        'lib/features/ims/course_selection/presentation/course_selection_screen.dart',
      );
      final row = screen.indexOf('PaneActionRow(');
      final card = screen.indexOf('_creditGapCard(reportAsync)');
      final tabs = screen.indexOf('TabBarView(');
      expect(row, greaterThan(0));
      expect(card, greaterThan(row), reason: 'A 卡要在页签行之后');
      expect(
        tabs,
        greaterThan(card),
        reason: 'A 卡要在 TabBarView **之外** —— 网上选课与选课结果两个 Tab 都在',
      );
      expect(screen.contains("'还差 "), isFalse, reason: '页面不许自己拼缺口文案');
      expect(
        screen.contains('invalidateIfLoaded(ref, graduationCreditReportProvider)'),
        isTrue,
        reason: '缺口是缓存型 provider，必须挂自动刷新（§3）',
      );
    });

    test('B/C 的判定与文案都来自共享 domain，不另写一套', () {
      final card = _src(
        'lib/features/ims/course_selection/presentation/selection_credit_gap_card.dart',
      );
      // 只看代码行：本文件的文档注释里**必然**引用被禁的写法（否则后人不知道为什么被禁）。
      final codeLines = [
        for (final line in card.split('\n'))
          if (!line.trimLeft().startsWith('//')) line,
      ].join('\n');
      expect(
        RegExp(r'Color\(0x[0-9A-Fa-f]').hasMatch(codeLines),
        isFalse,
        reason: '不新造色值（§3 色彩）',
      );
      expect(card.contains('StatusPalette.'), isTrue);

      final view = _src(
        'lib/features/ims/course_selection/presentation/selection_online_view.dart',
      );
      expect(view.contains("'还差 "), isFalse);
      expect(
        view.contains('graduationCreditReportProvider'),
        isTrue,
        reason: 'B 标签必须读**同一个** provider（毕业学分页那份）',
      );
    });

    test('毕业学分页也只从共享实现取「还差 X 学分」', () {
      final graduation = _src(
        'lib/features/ims/graduation_requirements/presentation/widgets/credit_progress_widgets.dart',
      );
      expect(graduation.contains('creditGapText('), isTrue);
      expect(
        graduation.contains("'还差 "),
        isFalse,
        reason: '页面里不许再自己拼「还差 X 学分」',
      );
    });
  });
}
