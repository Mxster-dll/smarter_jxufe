/// 材料库「添加材料」向导（用户 2026-09-17 五条改造）守卫：
/// 1. 竞赛从目录选定后，比赛名与类别是**固定项**（自定义竞赛除外）；
/// 2. 竞赛不填「组织单位」；
/// 3. 日期用通用三宫格选择器（`showGridDatePicker`）；
/// 4. 级别 / 奖项不再用下拉，而是一排按钮；
/// 5. 保存后**停留在活动候选页**，可连续添加。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/ai/data/ai_settings_store.dart';
import 'package:smarter_jxufe/features/materials/domain/material_award_bridge.dart';
import 'package:smarter_jxufe/features/materials/presentation/materials_screen.dart';
import 'package:smarter_jxufe/features/materials/presentation/widgets/material_edit_dialog.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/calendar_prefs_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_providers.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_engine.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_rules.dart';
import 'package:smarter_jxufe/shared/widgets/grid_date_picker.dart';

/// 内存版存储：**不碰 Hive 落盘**。
///
/// ⚠ 实测教训：用真 `ZcStore`（Hive 文件写入）时，写入完成的真实异步回调会落到
/// **下一个用例**的假异步时区里 → 后续用例永远 `did not complete`（`tester.runAsync`
/// 也救不了）。保存路径的守卫改用内存 store，读写都在微任务里完成。
class _MemoryStore extends ZcStore {
  _MemoryStore(super.box, super.filesDir);

  final List<ZcMaterial> items = [];

  @override
  Future<List<ZcMaterial>> loadMaterials() async => List.of(items);

  @override
  Future<List<ZcMaterial>> loadMaterialsForEdit() => loadMaterials();

  @override
  Future<void> saveMaterials(List<ZcMaterial> list) async {
    items
      ..clear()
      ..addAll(list);
  }

}

void main() {
  late Directory dir;
  late Box<String> box;
  late _MemoryStore store;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('materials_wizard_test');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('zongce_wizard_test', bytes: Uint8List(0));
  });

  setUp(() async {
    store = _MemoryStore(box, dir.path);
  });

  /// 测试包裹：学籍链（`calendarViewerProvider` → 学籍仓库）用固定入学年 stub，
  /// 否则真实 Hive 读在假异步区不会完成 → 表单弹窗永远不出现。
  Widget app({int enrollYear = 2025}) => ProviderScope(
    overrides: [
      zcStoreProvider.overrideWith((ref) async => store),
      zcMaterialsProvider.overrideWith((ref) async => store.loadMaterials()),
      calendarViewerProvider.overrideWith(
        (ref) async => CalendarViewer(enrollYear: enrollYear),
      ),
      // AI 设置不落盘（Hive 文件 IO 在假异步区不会完成，测试里只关心「未配置」路径）。
      aiSettingsStoreProvider.overrideWith(
        (ref) => AiSettingsStore(persist: false),
      ),
    ],
    child: MaterialApp(theme: appLightTheme, home: const MaterialsScreen()),
  );

  /// 表单在 640 高的 Dialog 里滚动，点之前必须先滚到可见。
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// 保存后多推几帧，让 `_openEditor` 的异步续跑与 invalidate 落地。
  Future<void> settleSave(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  Future<void> openContestPicker(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加材料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学科竞赛获奖'));
    await tester.pumpAndSettle();
  }

  /// 在二级页搜索并点选第一个候选（候选行 = ListTile）。
  Future<void> pickFirstCandidate(WidgetTester tester, String keyword) async {
    await tester.enterText(find.byType(TextField).first, keyword);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
  }

  testWidgets('删除材料的确认框区分独占和共享附件，取消不修改记录', (tester) async {
    store.items.addAll(const [
      ZcMaterial(
        id: 'target',
        typeId: ZcTypeId.foreign,
        name: '示例证书',
        files: ['own.pdf', 'shared.pdf'],
      ),
      ZcMaterial(id: 'other', typeId: ZcTypeId.foreign, files: ['shared.pdf']),
    ]);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('示例证书'));
    await tapVisible(tester, find.text('删除'));

    final dialog = find.widgetWithText(AlertDialog, '删除材料');
    expect(dialog, findsOneWidget);
    expect(find.textContaining('1 个本地附件将尝试一并删除'), findsOneWidget);
    expect(find.textContaining('仍由其他材料引用的 1 个附件会保留'), findsOneWidget);
    await tester.tap(find.descendant(of: dialog, matching: find.text('取消')));
    await tester.pumpAndSettle();

    expect(dialog, findsNothing);
    expect(store.items.map((m) => m.id), ['target', 'other']);
  });

  testWidgets('竞赛：名称与类别是固定项、无组织单位、级别与奖项是按钮', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await openContestPicker(tester);
    expect(find.text('选择活动类型'), findsNothing, reason: '一级页已出栈');
    await pickFirstCandidate(tester, '创新大赛');

    // 固定项：名称不可编辑、类别以胶囊展示。
    // （候选页仍留在栈上，所以「同一文案」在弹窗外也有一份 → 断言限定在弹窗内。）
    Finder inDialog(Finder f) =>
        find.descendant(of: find.byType(Dialog), matching: f);
    expect(find.text('比赛项目（目录固定）'), findsOneWidget);
    expect(inDialog(find.text('中国国际大学生创新大赛')), findsOneWidget);
    expect(inDialog(find.text('类别 ${zcCatNames['c1']}')), findsOneWidget);
    expect(
      find.widgetWithText(TextField, '中国国际大学生创新大赛'),
      findsNothing,
      reason: '比赛名不再是输入框',
    );
    // 不填组织单位。
    expect(find.text('发证/组织单位'), findsNothing);
    // 级别 / 奖项 = 一排按钮（没有下拉）。
    expect(find.text('级别 / 档位'), findsOneWidget);
    expect(find.text('国家级'), findsOneWidget);
    expect(find.text('省级'), findsOneWidget);
    expect(find.text('奖项 / 细分'), findsOneWidget);
    expect(find.text(zcPrizeNames.first), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);

    // 点按钮即切换选中态。
    await tapVisible(tester, find.text('省级'));
    final control = tester.widget<AppSegmentedControl<int>>(
      find.ancestor(
        of: find.text('省级'),
        matching: find.byType(AppSegmentedControl<int>),
      ),
    );
    expect(control.selected, {1});
  });

  testWidgets('日期改用三宫格选择器，保存后停留在竞赛选择页（可连续添加）', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await openContestPicker(tester);
    await pickFirstCandidate(tester, '创新大赛');

    // 日期：点开 → 通用三宫格（年 / 月 / 日）。
    await tapVisible(tester, find.text('选择日期'));
    expect(find.byKey(gridDatePickerKey), findsOneWidget);
    expect(find.text('年份'), findsOneWidget);
    expect(find.text('月份'), findsOneWidget);
    expect(find.text('日期'), findsOneWidget);

    final now = DateTime.now();
    await tester.tap(find.byKey(gridDateYearKey(now.year)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(gridDateMonthKey(now.month)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(gridDateDayKey(1)));
    await tester.pumpAndSettle();
    expect(find.byKey(gridDatePickerKey), findsNothing);
    final iso = '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
    expect(find.text(iso), findsOneWidget);

    await tapVisible(tester, find.text('保存'));
    await settleSave(tester);

    // 停留在活动候选页（二级页从不出栈），类型页已出栈。
    expect(find.text('选择活动类型'), findsNothing);
    expect(find.textContaining('第二步 · 选择比赛'), findsOneWidget);
    expect(find.textContaining('搜索比赛名称'), findsOneWidget);
    expect(
      find.text('中国国际大学生创新大赛'),
      findsWidgets,
      reason: '保存后搜索框已清空，候选重新铺开',
    );

    final saved = await store.loadMaterials();
    expect(saved, hasLength(1));
    expect(saved.single.name, '中国国际大学生创新大赛');
    expect(saved.single.cat, 'c1');
    expect(saved.single.org, isEmpty);
    expect(saved.single.dateIso, iso);

    // 连续添加第二个：还在这一页，直接再点一个候选即可。
    await pickFirstCandidate(tester, '数学建模');
    expect(find.text('比赛项目（目录固定）'), findsOneWidget);
    await tapVisible(tester, find.text('取消'));
    expect(
      find.textContaining('第二步 · 选择比赛'),
      findsOneWidget,
      reason: '取消后仍在活动候选页',
    );
  });

  testWidgets('自定义竞赛（其他比赛）仍可手填名称与类别，且同样不填组织单位', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await openContestPicker(tester);
    await pickFirstCandidate(tester, '手动录入');

    expect(find.text('比赛项目（目录固定）'), findsNothing);
    expect(find.text('名称（竞赛/论文/荣誉等）'), findsOneWidget);
    expect(find.text('类别（未识别手动选）'), findsOneWidget);
    expect(find.text('发证/组织单位'), findsNothing);
  });

  testWidgets('非竞赛类型仍保留组织单位与可编辑名称', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加材料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('论文 / 专利'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('直接填写').first);
    await tester.pumpAndSettle();

    expect(find.text('名称（竞赛/论文/荣誉等）'), findsOneWidget);
    expect(find.text('发证/组织单位'), findsOneWidget);
    expect(find.text('级别 / 档位'), findsOneWidget);
  });

  testWidgets('外语：候选按证书名目，填原始成绩并按表 10 档位识别（用户 2026-09-17 二轮）', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加材料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外语水平'));
    await tester.pumpAndSettle();

    // 二级页：候选 = 证书名目（雅思/托福/大学英语四级…），没有「雅思 ≥6.5」这类档位文案。
    expect(find.text('雅思'), findsWidgets);
    expect(find.textContaining('雅思 ≥6.5'), findsNothing);

    await tester.tap(find.text('大学英语四级'));
    await tester.pumpAndSettle();

    // 表单：填**原始成绩**（不再手填加分）+ 参考档位；无「级别 / 档位」按钮组。
    expect(find.text('原始成绩'), findsOneWidget);
    expect(find.text('级别 / 档位'), findsNothing);
    expect(find.textContaining('参考档位：大学英语四级 ≥425 → 1 分'), findsOneWidget);

    // ★ 用户报的 bug：「四级 489 分导致加分加了 489」→ 现在按档位识别。
    await tester.enterText(find.widgetWithText(TextField, '原始成绩'), '489');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('按表 10：大学英语四级 489 → 1 分'),
      findsOneWidget,
      reason: '输入原始成绩后立刻显示实际加分',
    );

    // 日期（必填）→ 今天。
    await tapVisible(tester, find.text('选择日期'));
    final now = DateTime.now();
    await tester.tap(find.byKey(gridDateYearKey(now.year)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(gridDateMonthKey(now.month)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(gridDateDayKey(1)));
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('保存'));
    await settleSave(tester);

    final saved = await store.loadMaterials();
    expect(saved, hasLength(1));
    expect(saved.single.typeId, ZcTypeId.foreign);
    expect(saved.single.name, '大学英语四级');
    expect(saved.single.manualScore, 489, reason: '存的是原始成绩');
    expect(saved.single.optionLabel, '大学英语四级 489 → 1 分');
    expect(
      zcMaterialValue(saved.single),
      1,
      reason: '★ 加分 = 表 10 档位分（1 分），绝不是 489',
    );
  });

  testWidgets('外语等级类证书无需填分；材料行显示备注、不显示加分', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    store.items.add(
      const ZcMaterial(
        id: 'n1',
        typeId: ZcTypeId.foreign,
        name: '日语 N1',
        dateIso: '2026-03-01',
        note: 'N1 证书原件在档案袋',
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    // 行内：标题 = 证书名；**不再印综测口径的换算文案**（用户 2026-09-18：
    // 「材料库不是综测的材料库……」）→ 等级类没填原始成绩，连成绩胶囊都不出。
    expect(find.text('日语 N1'), findsWidgets, reason: '标题仍是证书名');
    expect(
      find.textContaining('→ 2 分'),
      findsNothing,
      reason: '材料库不显示综测的换算文案',
    );
    expect(find.text('N1 证书原件在档案袋'), findsOneWidget, reason: '右侧显示备注');
    expect(find.textContaining('+2'), findsNothing, reason: '材料页不显示加分');
    expect(zcMaterialValue(store.items.single), 2, reason: '综测口径仍是等级类固定分');
  });

  testWidgets('备注不受宽度限制（用户 2026-09-18：「材料库备注信息不要限制宽度」）', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const longNote = '这是一条很长的备注信息用来验证宽度不再被限制在一百三十二像素以内并可以完整显示';
    store.items.add(
      const ZcMaterial(
        id: 'long',
        typeId: ZcTypeId.contest,
        name: '蓝桥杯全国软件和信息技术专业人才大赛',
        cat: 'c2',
        level: 0,
        opt: 0,
        dateIso: '2026-06-01',
        note: longNote,
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final width = tester.getSize(find.text(longNote)).width;
    expect(
      width,
      greaterThan(200),
      reason: '旧实现套了 maxWidth: 132，长备注必然被截；现在按需占位',
    );
    expect(find.text(longNote), findsOneWidget);
  });

  testWidgets('材料库不按学年过滤：没有学年切换条（用户 2026-09-17 裁定）', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // 一条「上一学年」的材料也应照常显示（旧实现会被 zcFilterByYear 过滤掉）。
    store.items.add(
      const ZcMaterial(
        id: 'old',
        typeId: ZcTypeId.foreign,
        name: '雅思',
        dateIso: '2024-05-01',
        manualScore: 2,
      ),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.byTooltip('上一学年'), findsNothing);
    expect(find.byTooltip('下一学年'), findsNothing);
    expect(find.textContaining('2024-05-01'), findsOneWidget);
    expect(find.textContaining('不区分学年'), findsOneWidget);
  });

  testWidgets('日期选择器年份下限 = 入学年（用户 2026-09-17 裁定）', (tester) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(enrollYear: 2023));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加材料'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('论文 / 专利'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('直接填写').first);
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('选择日期'));
    expect(find.byKey(gridDateYearKey(2023)), findsOneWidget, reason: '入学年可选');
    expect(
      find.byKey(gridDateYearKey(2022)),
      findsNothing,
      reason: '入学年之前的年份不在范围内',
    );
  });

  // 用户 2026-10-11：「我希望在材料库添加时就要选择这个比赛是团体还是个人，
  // 如果是团体，一共多少人，你又排第多少位」。
  group('★ 参赛形式（团体 / 个人 + 人数 + 名次）', () {
    bool saveEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed !=
        null;

    Future<void> pickToday(WidgetTester tester) async {
      final now = DateTime.now();
      await tapVisible(tester, find.text('选择日期'));
      await tester.tap(find.byKey(gridDateYearKey(now.year)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateMonthKey(now.month)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateDayKey(1)));
      await tester.pumpAndSettle();
    }

    testWidgets('竞赛表单要选参赛形式；团体 → 人数步进器 + 队内名次，保存后落库', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await openContestPicker(tester);
      await pickFirstCandidate(tester, '创新大赛');

      // 默认**个人赛**：不出人数步进器；名次可留空。
      expect(find.text('参赛形式'), findsOneWidget);
      expect(find.text('个人赛'), findsOneWidget);
      expect(find.text('团体赛'), findsOneWidget);
      expect(find.byKey(const Key('materialTeamSizeValue')), findsNothing);
      expect(find.text('你的名次（第几名）'), findsOneWidget);

      // 切「团体赛」→ 人数步进器 + 常用档位 + 「你在队内排第几位」。
      await tapVisible(tester, find.text('团体赛'));
      expect(find.byKey(const Key('materialTeamSizeValue')), findsOneWidget);
      expect(find.text('2 人'), findsOneWidget, reason: '团体至少 2 人');
      expect(find.text('你在队内排第几位'), findsOneWidget);
      // 常用档位（用户 2026-10-11：「设置人数时给出一些常见选项，2、3、10人」）：
      // 一键落到 10 人、再一键回到 3 人（步进器仍可微调）。
      expect(find.byKey(const Key('materialTeamSizeQuick-2')), findsOneWidget);
      expect(find.byKey(const Key('materialTeamSizeQuick-3')), findsOneWidget);
      expect(find.byKey(const Key('materialTeamSizeQuick-10')), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const Key('materialTeamSizeQuick-10')),
      );
      expect(find.text('10 人'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('materialTeamSizeQuick-3')));
      expect(find.text('3 人'), findsOneWidget);

      // 先把日期填上（否则保存被「请选择日期」挡着，验不到名次那条）。
      await pickToday(tester);
      expect(saveEnabled(tester), isTrue, reason: '名称 / 类别 / 日期都齐了');

      // 名次填错 → 保存禁用 + 说明（不静默丢弃）。
      await tester.enterText(
        find.widgetWithText(TextField, '你在队内排第几位'),
        '0',
      );
      await tester.pumpAndSettle();
      expect(saveEnabled(tester), isFalse);
      expect(find.textContaining('名次请填 1~99'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, '你在队内排第几位'),
        '2',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('名次请填'), findsNothing);
      expect(saveEnabled(tester), isTrue);

      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials();
      expect(saved, hasLength(1));
      expect(saved.single.isTeam, isTrue);
      expect(saved.single.teamSize, 3);
      expect(saved.single.rank, 2);
      // 桥上立刻生效：这条材料在竞赛奖励里就是「团体 3 人」（÷ 人数只看这一个值）。
      final record = linkedValuesOf(
        materialAwardRecordLinks(saved),
      ).single;
      expect(record.isTeam, isTrue);
      expect(record.effectiveTeamSize, 3);
      expect(record.summary, contains('团体 3 人'));
    });

    testWidgets('个人赛也保存 isTeam=false（明确选择，不是「没填过」）', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await openContestPicker(tester);
      await pickFirstCandidate(tester, '创新大赛');
      await pickToday(tester);
      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials().then((l) => l.single);
      expect(saved.isTeam, isFalse);
      expect(saved.teamSize, isNull);
      expect(saved.rank, isNull);
    });

    testWidgets('老材料备注里写了「共 3 人，队内第 2」→ 编辑时预填出来（认得出就预填）', (
      tester,
    ) async {
      store.items.add(
        const ZcMaterial(
          id: 'legacy',
          typeId: ZcTypeId.contest,
          name: '中国高校计算机大赛',
          cat: 'c2',
          dateIso: '2026-05-01',
          note: '共 3 人，队内第 2',
        ),
      );
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('中国高校计算机大赛'));

      expect(find.text('编辑证明材料'), findsOneWidget);
      // 备注里认出来的值**填进表单**（看得见、可手改），而不是悄悄生效。
      final control = tester.widget<AppSegmentedControl<int>>(
        find.ancestor(
          of: find.text('团体赛'),
          matching: find.byType(AppSegmentedControl<int>),
        ),
      );
      expect(control.selected, {1}, reason: '预填成团体赛');
      expect(find.text('3 人'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, '你在队内排第几位'))
            .controller!
            .text,
        '2',
      );
    });

    testWidgets('非竞赛类型不出现「参赛形式」（论文 / 专利的序位在奖项里）', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加材料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('论文 / 专利'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('直接填写').first);
      await tester.pumpAndSettle();

      expect(find.text('参赛形式'), findsNothing);
      expect(find.byKey(const Key('materialTeamSizeValue')), findsNothing);
    });
  });

  group('★ 次数型材料（思想教育 · 活动参与）能保存（用户 2026-09-27 报的「无法保存」）', () {
    /// 走到「思想教育 · 活动参与」的表单。
    Future<void> openEduPartForm(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加材料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('思想教育 · 活动参与'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('直接填写').first);
      await tester.pumpAndSettle();
    }

    bool saveEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed !=
        null;

    Future<void> pickToday(WidgetTester tester) async {
      final now = DateTime.now();
      await tapVisible(tester, find.text('选择日期'));
      await tester.tap(find.byKey(gridDateYearKey(now.year)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateMonthKey(now.month)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateDayKey(1)));
      await tester.pumpAndSettle();
    }

    testWidgets('没有档位就不画空按钮组；次数填了才可保存，保存后按 0.5 分/次计分', (tester) async {
      await openEduPartForm(tester);

      // 该类型没有 levels（唯一一个）→ 不该出现只有标题、没有选项的「级别 / 档位」。
      expect(find.text('级别 / 档位'), findsNothing);
      expect(find.text('奖项 / 细分'), findsNothing);
      expect(find.textContaining('参与次数'), findsOneWidget, reason: '次数输入框在');
      expect(saveEnabled(tester), isFalse, reason: '名称与日期都没填');

      await tester.enterText(
        find.widgetWithText(TextField, '名称（竞赛/论文/荣誉等）'),
        '思想教育类征文',
      );
      await tester.pumpAndSettle();
      await pickToday(tester);

      // ★ 回归点：名称 + 日期齐了、次数还没填 → 保存禁用，但**必须说明原因**
      // （旧实现是 level 越界判据恒真 → 永远禁用且 `_invalidHint` 为 null，用户
      // 只看到一个灰着的「保存」，这正是「无法保存」的现场）。
      expect(saveEnabled(tester), isFalse);
      expect(find.textContaining('请填写参与次数'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '参与次数（0.5 分/次，上限 2 分）'),
        '4',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('请填写参与次数'), findsNothing);
      expect(saveEnabled(tester), isTrue, reason: '★ 修复点：次数填了就能保存');

      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials();
      expect(saved, hasLength(1));
      expect(saved.single.typeId, ZcTypeId.eduPart);
      expect(saved.single.name, '思想教育类征文');
      expect(saved.single.qty, 4);
      expect(
        zcMaterialValue(saved.single),
        2.0,
        reason: '0.5 分/次 × 4 次（槽位合计封顶 2 分由引擎负责）',
      );
    });

    testWidgets('编辑已有次数型材料：次数清 0 也会提示、填回即可保存', (tester) async {
      store.items.add(
        const ZcMaterial(
          id: 'p1',
          typeId: ZcTypeId.eduPart,
          name: '演讲比赛参与',
          dateIso: '2026-05-01',
          qty: 2,
        ),
      );
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tapVisible(tester, find.text('演讲比赛参与'));
      expect(find.text('编辑证明材料'), findsOneWidget);
      expect(saveEnabled(tester), isTrue, reason: '既有数据（2 次）应当可直接保存');

      await tester.enterText(find.widgetWithText(TextField, '参与次数（0.5 分/次，上限 2 分）'), '');
      await tester.pumpAndSettle();
      expect(saveEnabled(tester), isFalse);
      expect(find.textContaining('请填写参与次数'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '参与次数（0.5 分/次，上限 2 分）'),
        '3',
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);
      final saved = await store.loadMaterials();
      expect(saved.single.qty, 3);
    });
  });

  // 用户 2026-10-12：「材料库-个人荣誉/团体荣誉可以直接给出若干待选项，
  // 参考我们的学校的文件《荣誉体系》」→ 二级页候选 = 文件第六条的荣誉名称
  // （`lib/features/zongce/domain/zc_honor.dart`），点选回填名称 + 预选级别。
  group('★ 荣誉称号候选（按学校《荣誉体系》）', () {
    bool saveEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed !=
        null;

    /// 走进某类荣誉称号的候选页（一级页点类型名）。
    Future<void> openHonorPicker(WidgetTester tester, String typeLabel) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加材料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(typeLabel));
      await tester.pumpAndSettle();
    }

    Future<void> pickToday(WidgetTester tester) async {
      final now = DateTime.now();
      await tapVisible(tester, find.text('选择日期'));
      await tester.tap(find.byKey(gridDateYearKey(now.year)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateMonthKey(now.month)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(gridDateDayKey(1)));
      await tester.pumpAndSettle();
    }

    testWidgets('个人荣誉：候选是荣誉名称（分组 + 可搜别名），点选回填名称并预选级别', (
      tester,
    ) async {
      await openHonorPicker(tester, '荣誉称号 · 个人');

      // 候选页不再是「国家级 / 省部级…」档位，而是《荣誉体系》里的荣誉名称。
      expect(find.textContaining('按学校《荣誉体系》收录'), findsOneWidget);
      expect(find.text('国家级 · 个人'), findsOneWidget);
      expect(find.text('校级 · 个人综合'), findsOneWidget);
      expect(find.text('校级 · 个人单项'), findsOneWidget);
      expect(find.text('国家奖学金'), findsOneWidget);
      // ⚠ 「（标兵）」是另一个荣誉 → 两条都在（2026-11-03 用户要求分开）。
      expect(find.text('优秀学生'), findsOneWidget);
      expect(find.text('优秀学生标兵'), findsOneWidget);
      expect(find.text('优秀学生干部'), findsOneWidget);
      expect(find.text('优秀学生干部标兵'), findsOneWidget);
      expect(find.text('优秀学生（标兵）'), findsNothing);
      expect(find.text('学业之星'), findsOneWidget);

      // 搜索别名（三好学生 → 优秀学生 / 优秀学生标兵 都算命中）。
      await tester.enterText(find.byType(TextField).first, '三好学生');
      await tester.pumpAndSettle();
      expect(find.text('国家奖学金'), findsNothing);
      expect(find.text('优秀学生'), findsOneWidget);
      expect(find.text('优秀学生标兵'), findsOneWidget);

      await tester.tap(find.text('优秀学生'));
      await tester.pumpAndSettle();

      // 表单：名称已回填、级别已预选「校级」（表 6 第 3 档）。
      expect(find.text('添加证明材料'), findsOneWidget);
      final nameField = tester.widget<TextField>(
        find.widgetWithText(TextField, '名称（竞赛/论文/荣誉等）'),
      );
      expect(nameField.controller!.text, '优秀学生');
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('校级（2 分）'))
              .hasFlag(SemanticsFlag.isSelected),
          isTrue,
          reason: '级别按荣誉自动预选，可再改',
        );
      } finally {
        semantics.dispose();
      }
      // ★ 日期不是必填（2026-11-03）：名称 + 级别齐了就能保存。
      expect(saveEnabled(tester), isTrue, reason: '日期可留空，证书没下来也能先登记');

      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials().then((l) => l.single);
      expect(saved.typeId, ZcTypeId.honorP);
      expect(saved.name, '优秀学生');
      expect(saved.level, zcHonorPLevels.indexWhere((h) => h.$1 == '校级'));
      expect(saved.dateIso, isEmpty, reason: '★ 没填日期也能落库');
      expect(zcMaterialValue(saved), 2, reason: '表 6：校级个人荣誉 2 分');
      // 保存后仍停在候选页，可连续添加。
      expect(find.textContaining('按学校《荣誉体系》收录'), findsOneWidget);
    });

    testWidgets('集体荣誉：只列集体项目，点选后级别按表 7 预选', (tester) async {
      await openHonorPicker(tester, '荣誉称号 · 集体');

      expect(find.text('校级 · 集体综合'), findsOneWidget);
      expect(find.text('校级 · 集体单项'), findsOneWidget);
      // 班集体 / 文明寝室的「标兵」也各自独立成条。
      expect(find.text('先进班集体'), findsOneWidget);
      expect(find.text('先进班集体标兵'), findsOneWidget);
      expect(find.text('先进班集体（标兵）'), findsNothing);
      expect(find.text('五四红旗团支部'), findsOneWidget);
      expect(
        find.text('国家奖学金'),
        findsNothing,
        reason: '个人荣誉不能出现在集体候选里',
      );

      await tester.tap(find.text('五四红旗团支部'));
      await tester.pumpAndSettle();

      final nameField = tester.widget<TextField>(
        find.widgetWithText(TextField, '名称（竞赛/论文/荣誉等）'),
      );
      expect(nameField.controller!.text, '五四红旗团支部');
      // 表 7：校级集体 1 分 × 主要负责人 1 = 1 分。
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('校级（1 分）'))
              .hasFlag(SemanticsFlag.isSelected),
          isTrue,
          reason: '级别按荣誉自动预选，可再改',
        );
      } finally {
        semantics.dispose();
      }

      await pickToday(tester);
      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials().then((l) => l.single);
      expect(saved.typeId, ZcTypeId.honorG);
      expect(saved.name, '五四红旗团支部');
      expect(saved.opt, 0, reason: '默认「主要负责人（×1）」');
      expect(zcMaterialValue(saved), 1);
    });
  });

  // 用户 2026-11-03：「现在这些材料填入都需要时间，但是很多时候证书没有下来，
  // 就填不了，所以我们希望支持不填入日期就可以添加材料」。
  group('★ 日期可留空（证书未到也能先登记）', () {
    bool saveEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed !=
        null;

    testWidgets('不选日期也能保存；表单给出「可以先空着」的说明', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加材料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('荣誉称号 · 个人'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('直接填写').first);
      await tester.pumpAndSettle();

      // 名称还没填 → 仍然禁用（日期不是唯一必填）。
      expect(saveEnabled(tester), isFalse);
      expect(find.textContaining('请填写名称'), findsOneWidget);
      expect(
        find.textContaining('请选择日期'),
        findsNothing,
        reason: '日期不再是必填，不许再提示',
      );
      expect(find.textContaining('日期可以先空着'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '名称（竞赛/论文/荣誉等）'),
        '院级优秀志愿者',
      );
      await tester.pumpAndSettle();
      expect(saveEnabled(tester), isTrue, reason: '★ 名称齐了、日期空着也能保存');

      await tapVisible(tester, find.text('保存'));
      await settleSave(tester);

      final saved = await store.loadMaterials().then((l) => l.single);
      expect(saved.name, '院级优秀志愿者');
      expect(saved.dateIso, isEmpty, reason: '★ 没填日期也落库');
      expect(saved.date, isNull, reason: '模型层把空串读成 null');
    });
  });

  // 用户 2026-11-03：「直接上传材料，然后调用 AI 的 API 来自动识图并填入内容」。
  group('★ 上传证书 AI 识别', () {
    testWidgets('一级页有入口且写明图片会发给 AI 服务商；AI 未配置 → 提示去设置', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加材料'));
      await tester.pumpAndSettle();

      expect(find.text('上传证书，AI 识别'), findsOneWidget);
      expect(
        find.textContaining('图片会发送给你在「设置 → AI 助手」配置的服务商'),
        findsOneWidget,
        reason: '图片会上传到第三方，必须明示',
      );

      await tester.tap(find.text('上传证书，AI 识别'));
      await tester.pumpAndSettle();
      expect(find.textContaining('先到「设置 → AI 助手」'), findsOneWidget);
    });

    testWidgets('AI 草稿预填表单：名称 / 级别 / 日期 / 单位 / 备注都带上', (tester) async {
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final draft = MaterialDraft(
        typeId: ZcTypeId.honorP,
        name: '优秀学生',
        dateIso: '2025-06-01',
        org: '江西财经大学',
        level: zcHonorPLevels.indexWhere((h) => h.$1 == '校级'),
        note: 'AI 识别，请核对；证书抬头',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                key: const Key('openAiDraft'),
                onPressed: () => showDialog<MaterialEditResult>(
                  context: ctx,
                  builder: (_) => MaterialEditDialog(
                    existing: null,
                    firstDate: DateTime(2020, 1, 1),
                    initialType: ZcTypeId.honorP,
                    initialDraft: draft,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('openAiDraft')));
      await tester.pumpAndSettle();

      final nameField = tester.widget<TextField>(
        find.widgetWithText(TextField, '名称（竞赛/论文/荣誉等）'),
      );
      expect(nameField.controller!.text, '优秀学生');
      expect(find.text('2025-06-01'), findsOneWidget);
      final orgField = tester.widget<TextField>(
        find.widgetWithText(TextField, '发证/组织单位'),
      );
      expect(orgField.controller!.text, '江西财经大学');
      expect(find.textContaining('AI 识别，请核对'), findsOneWidget);
      // 级别按 AI 给的预选（校级），仍可改。
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('校级（2 分）'))
              .hasFlag(SemanticsFlag.isSelected),
          isTrue,
          reason: '级别按 AI 给的预选（校级），仍可改',
        );
      } finally {
        semantics.dispose();
      }
    });
  });
}
