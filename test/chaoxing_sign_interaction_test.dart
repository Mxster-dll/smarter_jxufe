import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_signs_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/sign_filters.dart';

const _course = ChaoxingCourse(
  courseId: 'course-a', classId: 'class-a', cpi: 'example', name: '示例课程甲',
);
const _unknown = ChaoxingSign(
  activeId: 'activity-a', courseId: 'course-a', courseName: '示例课程甲',
  typeName: '二维码签到',
);

class _SignController extends ChaoxingController {
  _SignController(this.snapshot);
  ChaoxingSnapshot snapshot;
  int refreshes = 0;
  int loads = 0;
  int fullUpdates = 0;
  bool? allCourses;
  ChaoxingCourse? updatedCourse;
  bool succeeds = true;
  Completer<void>? pending;

  @override
  Future<ChaoxingSnapshot> build() async => snapshot;

  @override
  Future<void> refresh({bool force = false}) async { refreshes++; }

  @override
  Future<bool> loadSignDetail(ChaoxingSign sign) async {
    loads++;
    if (pending != null) await pending!.future;
    if (!succeeds) return false;
    snapshot = snapshot.copyWith(signs: [
      for (final current in snapshot.signs)
        if (current.key == sign.key)
          current.copyWith(
            status: ChaoxingSignStatus.signed, statusLoaded: true,
            signedAt: DateTime(2026, 11, 10, 9),
          )
        else current,
    ]);
    state = AsyncData(snapshot);
    return true;
  }

  @override
  Future<void> refreshSignsFull({bool allCourses = false, ChaoxingCourse? course}) async {
    fullUpdates++;
    this.allCourses = allCourses;
    updatedCourse = course;
    if (pending != null) await pending!.future;
  }
}

Widget _app(_SignController controller, Widget child, {double scale = 1}) => ProviderScope(
  overrides: [chaoxingControllerProvider.overrideWith(() => controller)],
  child: MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(body: child),
  ),
);

Future<void> _openDetail(WidgetTester tester, _SignController controller) async {
  await tester.pumpWidget(_app(controller, Builder(builder: (context) =>
    TextButton(
      onPressed: () => showChaoxingSignDetail(
        context, _unknown, now: DateTime(2026, 11, 10),
        onRefresh: () async { await controller.loadSignDetail(_unknown); },
      ),
      child: const Text('打开签到详情'),
    ),
  )));
  await tester.pumpAndSettle();
  await tester.tap(find.text('打开签到详情'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('签到详情原地等待查询，快照更新后显示已签与时刻', (tester) async {
    final controller = _SignController(const ChaoxingSnapshot(signs: [_unknown]))
      ..pending = Completer<void>();
    await _openDetail(tester, controller);
    final query = find.byKey(const Key('chaoxingSignLoadStatus'));
    await tester.tap(query);
    await tester.pump();
    expect(controller.loads, 1);
    expect(find.text('正在查询我的状态…'), findsOneWidget);
    expect(tester.widget<TextButton>(query).onPressed, isNull);
    controller.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('已确认：已签'), findsOneWidget);
    expect(find.text('2026-11-10 09:00'), findsOneWidget);
    expect(query, findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('状态没取到仍保留弹窗，第二次可重试成功', (tester) async {
    final controller = _SignController(const ChaoxingSnapshot(signs: [_unknown]))
      ..succeeds = false;
    await _openDetail(tester, controller);
    final query = find.byKey(const Key('chaoxingSignLoadStatus'));
    await tester.tap(query);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSignLoadError')), findsOneWidget);
    expect(find.text('重试查询我的状态'), findsOneWidget);
    controller.succeeds = true;
    await tester.tap(query);
    await tester.pumpAndSettle();
    expect(controller.loads, 2);
    expect(find.text('已确认：已签'), findsOneWidget);
  });

  test('未知与已知筛选分开，进行中优先且可按课程搜索', () {
    final now = DateTime(2026, 11, 10, 12);
    final active = _unknown.copyWith(
      startAt: now.subtract(const Duration(minutes: 1)),
      endAt: now.add(const Duration(minutes: 10)),
    );
    final known = const ChaoxingSign(
      activeId: 'activity-b', courseId: 'course-b', typeName: '手势签到',
      status: ChaoxingSignStatus.unsigned, statusLoaded: true,
    );
    final parsedUnknown = const ChaoxingSign(
      activeId: 'activity-c', courseId: 'course-c', statusLoaded: true,
    );
    final signs = [known, parsedUnknown, active];
    List<ChaoxingSign> select(ChaoxingSignFilter filter, [String query = '']) =>
        filterChaoxingSigns(signs, query: query, filter: filter, now: now,
          courseNames: const {'course-b': '示例课程乙'});
    expect(select(ChaoxingSignFilter.unknown).map((s) => s.activeId),
        ['activity-a', 'activity-c']);
    expect(select(ChaoxingSignFilter.known), [known]);
    expect(select(ChaoxingSignFilter.ongoing), [active]);
    expect(select(ChaoxingSignFilter.all, '示例课程乙 手势'), [known]);
  });

  testWidgets('嵌入签到不加 Scaffold、不自动刷新，筛选搜索不发请求', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _SignController(ChaoxingSnapshot(
      courses: const [_course], signs: [_unknown,
        _unknown.copyWith(statusLoaded: true, status: ChaoxingSignStatus.signed)],
      fetchedAt: DateTime(2026, 11, 10),
    ));
    await tester.pumpWidget(_app(controller,
      const ChaoxingSignsScreen(embedded: true)));
    await tester.pumpAndSettle();
    expect(find.byType(Scaffold), findsOneWidget);
    expect(controller.refreshes, 0);
    await tester.tap(find.text('状态已知'));
    await tester.pumpAndSettle();
    expect(find.text('显示 1 / 2 条 · 当前活动优先'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('chaoxingListSearch')), '不存在');
    await tester.pumpAndSettle();
    expect(find.text('没有符合搜索或筛选条件的签到记录。'), findsOneWidget);
    expect(controller.loads, 0);
    expect(controller.refreshes, 0);
  });

  testWidgets('单条状态仅由该行明确按钮查询且成功后行内更新', (tester) async {
    final controller = _SignController(ChaoxingSnapshot(
      courses: const [_course], signs: const [_unknown],
    ));
    await tester.pumpWidget(_app(controller,
      const ChaoxingSignsScreen(embedded: true)));
    await tester.pumpAndSettle();
    expect(controller.loads, 0, reason: '列表渲染不自动逐活动查询');
    final query = find.byKey(ValueKey('chaoxingSignQuery:${_unknown.key}'));
    expect(query, findsOneWidget);
    await tester.tap(query);
    await tester.pumpAndSettle();
    expect(controller.loads, 1);
    expect(find.text('已签'), findsOneWidget);
    expect(find.byKey(ValueKey('chaoxingSignQuery:${_unknown.key}')), findsNothing);
  });

  testWidgets('批量更新先确认且等待期间禁止重复触发', (tester) async {
    final controller = _SignController(const ChaoxingSnapshot(signs: [_unknown]))
      ..pending = Completer<void>();
    await tester.pumpWidget(_app(controller,
      const ChaoxingSignsScreen(embedded: true)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chaoxingSignBulkActions')));
    await tester.tap(find.byKey(const Key('chaoxingSignBulkActions')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingSignFullUpdate')));
    await tester.pumpAndSettle();
    expect(controller.fullUpdates, 0);
    await tester.tap(find.byKey(const Key('chaoxingSignFullUpdateConfirm')));
    await tester.pump();
    expect(controller.fullUpdates, 1);
    expect(controller.allCourses, isTrue);
    expect(tester.widget<FluentButton>(find.byKey(
      const Key('chaoxingSignFullUpdate'))).onPressed, isNull);
    expect(find.textContaining('正在更新签到'), findsOneWidget);
    controller.pending!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('本课签到嵌入父ListView，仅显示当前课程班级并兼容旧空班级记录', (tester) async {
    final controller = _SignController(ChaoxingSnapshot(
      courses: const [_course],
      signs: const [
        _unknown,
        ChaoxingSign(activeId: 'same-class', courseId: 'course-a', classId: 'class-a',
          typeName: '本课记录'),
        ChaoxingSign(activeId: 'wrong-class', courseId: 'course-a', classId: 'class-b',
          typeName: '其他班记录'),
        ChaoxingSign(activeId: 'other-course', courseId: 'course-b', classId: 'class-a',
          typeName: '其他课记录'),
      ],
      failedSignCourseKeys: const ['course-b/class-a', 'course-a/class-b'],
      pendingCourseKeys: const ['course-b/class-a'],
      skippedCourseKeys: const ['course-a/class-b'],
      fetchedAt: DateTime(2026, 11, 10),
    ));
    await tester.pumpWidget(_app(controller, ListView(children: const [
      Text('父课程标题'), ChaoxingSignsScreen(course: _course),
    ])));
    await tester.pumpAndSettle();
    expect(find.byType(Scaffold), findsOneWidget);
    expect(controller.refreshes, 0);
    final list = tester.widget<ListView>(find.byKey(
      const PageStorageKey('chaoxingSignsList:course-a/class-a')));
    expect(list.shrinkWrap, isTrue);
    expect(list.physics, isA<NeverScrollableScrollPhysics>());
    expect(find.text('显示 2 / 2 条 · 当前活动优先'), findsOneWidget);
    expect(find.text('其他班记录'), findsNothing);
    expect(find.text('其他课记录'), findsNothing);
    expect(find.text('本课签到记录未更新'), findsNothing);
    expect(find.text('本课签到覆盖范围'), findsNothing);
    expect(find.text('更新本课签到'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSignBulkActions')), findsNothing);

    await tester.enterText(find.byKey(const Key('chaoxingListSearch')), '其他班');
    await tester.pumpAndSettle();
    expect(find.text('显示 0 / 2 条 · 当前活动优先'), findsOneWidget);
    expect(controller.loads, 0);
  });

  testWidgets('本课签到320宽双倍字号在父ListView可滚动且直接更新可达', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1400);
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final controller = _SignController(ChaoxingSnapshot(
      courses: const [_course], signs: [
        _unknown.copyWith(startAt: now.subtract(const Duration(minutes: 1)),
          endAt: now.add(const Duration(minutes: 5))),
        const ChaoxingSign(activeId: 'historic', courseId: 'course-a', classId: 'class-a',
          typeName: '本课历史签到记录较长名称'),
      ],
      failedSignCourseKeys: [_course.key],
    ));
    await tester.pumpWidget(_app(controller, ListView(children: const [
      Text('父课程标题'), ChaoxingSignsScreen(course: _course),
    ]), scale: 2));
    await tester.pumpAndSettle();
    expect(find.text('正在进行的签到'), findsOneWidget);
    expect(find.text('历史签到'), findsOneWidget);
    final update = find.byKey(const Key('chaoxingSignFillStatus'));
    await tester.ensureVisible(update);
    await tester.tap(update);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.fullUpdates, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('本课签到一次刷新且等待期间防重复，course参数正确传递', (tester) async {
    final controller = _SignController(const ChaoxingSnapshot(signs: [_unknown]))
      ..pending = Completer<void>();
    await tester.pumpWidget(_app(controller, ListView(children: const [
      ChaoxingSignsScreen(course: _course, embedded: true),
    ])));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chaoxingSignBulkActions')), findsNothing);
    expect(find.byKey(const Key('chaoxingSignFullUpdate')), findsNothing);
    await tester.tap(find.byKey(const Key('chaoxingSignFillStatus')));
    await tester.pump();
    expect(tester.widget<FluentButton>(find.byKey(const Key('chaoxingSignFillStatus'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('chaoxingSignFillStatus')));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.fullUpdates, 1);
    expect(controller.updatedCourse?.key, _course.key);
    expect(controller.allCourses, isFalse);
    expect(controller.refreshes, 0);
    controller.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('本课批量返回已签状态时不显示逐条查询且无额外请求', (tester) async {
    final known = _unknown.copyWith(statusLoaded: true, status: ChaoxingSignStatus.signed,
      activityStatus: 2);
    final controller = _SignController(ChaoxingSnapshot(signs: [known]));
    await tester.pumpWidget(_app(controller, ListView(children: const [
      ChaoxingSignsScreen(course: _course, embedded: true),
    ])));
    await tester.pumpAndSettle();
    expect(find.text('已签'), findsWidgets);
    expect(find.byKey(ValueKey('chaoxingSignQuery:${known.key}')), findsNothing);
    expect(controller.loads, 0);
    expect(controller.refreshes, 0);
    expect(controller.fullUpdates, 0);
    expect(find.text('正在进行的签到'), findsNothing);
  });
  testWidgets('统计接口未参与显示缺勤(未参与)，而不是未知', (tester) async {
    final absent = _unknown.copyWith(statusLoaded: true,
      status: ChaoxingSignStatus.absentNotParticipating);
    final controller = _SignController(ChaoxingSnapshot(
      courses: const [_course], signs: [absent],
    ));
    await tester.pumpWidget(_app(controller, ListView(children: const [
      ChaoxingSignsScreen(course: _course, embedded: true),
    ])));
    await tester.pumpAndSettle();
    expect(find.text('缺勤(未参与)'), findsOneWidget);
    expect(find.descendant(of: find.byType(ChaoxingSignStatusChip), matching: find.text('状态未知')),
      findsNothing);
    expect(find.byKey(ValueKey('chaoxingSignQuery:${absent.key}')), findsNothing);
    expect(controller.loads, 0);
    expect(controller.fullUpdates, 0);
  });
  for (final coverage in ['failed', 'pending', 'skipped']) {
    testWidgets('本课$coverage覆盖提示不会把空清单当成无签到', (tester) async {
      final controller = _SignController(ChaoxingSnapshot(
        courses: const [_course],
        fetchedAt: DateTime(2026, 11, 10),
        failedSignCourseKeys: coverage == 'failed' ? [_course.key] : [],
        pendingCourseKeys: coverage == 'pending' ? [_course.key] : [],
        skippedCourseKeys: coverage == 'skipped' ? [_course.key] : [],
      ));
      await tester.pumpWidget(_app(controller, ListView(children: const [
        ChaoxingSignsScreen(course: _course),
      ])));
      await tester.pumpAndSettle();
      expect(find.text('本课没有签到记录。'), findsNothing);
      expect(find.text(coverage == 'failed' ? '本课签到记录未更新' : '本课签到覆盖范围'),
        findsOneWidget);
      expect(controller.refreshes, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('课程覆盖未知不写无作业，整行可用键盘进入详情', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChaoxingCourseRow(
      course: _course, workCount: 0, todoCount: 0, note: '本轮未扫到',
      onTap: () => calls++,
    ))));
    expect(find.text('无作业记录'), findsNothing);
    expect(find.text('暂无已获取的作业记录'), findsOneWidget);
    expect(find.text('本轮未扫到'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls, 1);
  });

  testWidgets('课程正常扫过且零条时保留无作业记录', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: ChaoxingCourseRow(
        course: _course, workCount: 0, todoCount: 0,
      ),
    )));
    expect(find.text('无作业记录'), findsOneWidget);
    expect(find.text('暂无已获取的作业记录'), findsNothing);
  });

  testWidgets('已完成作业不显示剩余倒计时', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChaoxingWorkRow(
      work: ChaoxingWork(
        workId: 'work-a', title: '示例作业', courseId: 'course-a',
        courseName: '示例课程甲',
        dueAt: DateTime(2026, 11, 11), status: ChaoxingWorkStatus.done,
      ),
      now: DateTime(2026, 11, 10),
    ))));
    expect(find.textContaining('剩余'), findsNothing);
  });

  testWidgets('Fluent 按钮、图标、分类和行均支持 Tab 与 Enter/Space', (tester) async {
    final calls = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      FluentButton(label: '动作', onPressed: () => calls.add(0)),
      FluentIconButton(icon: Icons.refresh, tooltip: '图标动作',
        onPressed: () => calls.add(1)),
      FluentSelectorItem(label: '分类', selected: true,
        onTap: () => calls.add(2)),
      FluentTappableRow(onTap: () => calls.add(3), child: const Text('行')),
    ]))));
    for (var index = 0; index < 4; index++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(index.isEven
          ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space);
    }
    expect(calls, [0, 1, 2, 3]);
  });

  testWidgets('Android 命中区至少48，留白能用真实touch激活，禁用不激活', (tester) async {
    var calls = 0;
    final semantics = tester.ensureSemantics();
    try {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: Scaffold(body: Column(children: [
        FluentButton(key: const Key('touchButton'), label: '按钮', dense: true,
          onPressed: () => calls++),
        FluentIconButton(key: const Key('touchIcon'), icon: Icons.refresh,
          tooltip: '更新', onPressed: () => calls++),
        FluentSelectorItem(key: const Key('touchSelector'), label: '选项',
          selected: true, onTap: () => calls++),
        FluentTappableRow(key: const Key('touchRow'), minHeight: 32,
          onTap: () => calls++, child: const Text('列表行')),
        const FluentButton(label: '禁用'),
      ])),
    ));
    for (final key in ['touchButton', 'touchIcon', 'touchSelector', 'touchRow']) {
      final rect = tester.getRect(find.byKey(Key(key)));
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(rect.width, greaterThanOrEqualTo(48));
      final gesture = await tester.startGesture(
        rect.topCenter + const Offset(0, 1), kind: PointerDeviceKind.touch,
      );
      await gesture.up();
      await tester.pump();
    }
    expect(calls, 4);
    expect(tester.getSemantics(find.bySemanticsLabel('按钮')),
        matchesSemantics(label: '按钮', isButton: true, hasEnabledState: true,
          isEnabled: true, isFocusable: true, hasTapAction: true));
    await tester.tap(find.text('禁用'));
    await tester.pump();
    expect(calls, 4);
    } finally {
      semantics.dispose();
    }
  });
}
