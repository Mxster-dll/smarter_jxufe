import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_course_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_courses_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';

const _course = ChaoxingCourse(courseId: 'course-a', classId: 'class-a',
  cpi: 'example', name: '示例课程甲');
const _work = ChaoxingWork(workId: 'work-a', title: '示例作业甲',
  courseId: 'course-a', courseName: '示例课程甲', status: ChaoxingWorkStatus.todo);

class _Controller extends ChaoxingController {
  _Controller(this.snapshot);
  final ChaoxingSnapshot snapshot;
  int refreshes = 0;
  @override
  Future<ChaoxingSnapshot> build() async => snapshot;
  @override
  Future<void> refresh({bool force = false}) async { refreshes++; }
}

class _Reads {
  int chapters = 0;
  int materials = 0;
  int study = 0;
  int paper = 0;
  ChaoxingCourseStudy? studyData;
  ChaoxingCourseMaterial? materialData;
  Object? materialError;
  int get courseReads => chapters + materials + study;
}

Finder get _mainRow => find.byKey(ValueKey('chaoxingCourseOpen:${_course.key}'));
Finder get _toggle => find.byKey(ValueKey('chaoxingCourseWorksToggle:${_course.key}'));

Future<void> _mount(WidgetTester tester, _Controller controller, _Reads reads,
  {double width = 900, double scale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(overrides: [
    chaoxingControllerProvider.overrideWith(() => controller),
    chaoxingCourseProgressProvider.overrideWith((ref, key) async {
      reads.chapters++; return const ChaoxingCourseProgress();
    }),
    chaoxingCourseMaterialProvider.overrideWith((ref, key) async {
      reads.materials++;
      if (reads.materialError case final error?) throw error;
      return reads.materialData ?? const ChaoxingCourseMaterial();
    }),
    chaoxingCourseStudyProvider.overrideWith((ref, key) async {
      reads.study++; return reads.studyData ?? const ChaoxingCourseStudy();
    }),
    chaoxingWorkPaperProvider.overrideWith((ref, key) async {
      reads.paper++; return const ChaoxingWorkPaper();
    }),
  ], child: MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android, splashFactory: InkRipple.splashFactory),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context)
      .copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: const ChaoxingCoursesScreen(),
  )));
  await tester.pumpAndSettle();
}

_Controller _controller() => _Controller(const ChaoxingSnapshot(
  courses: [_course], works: [_work]));

Future<void> _focusAndActivate(WidgetTester tester, Finder control,
  LogicalKeyboardKey key) async {
  final gesture = find.descendant(of: control, matching: find.byType(GestureDetector)).last;
  Focus.of(tester.element(gesture)).requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('课程内签到仅展示本课本班，不因打开分类请求远端', (tester) async {
    final reads = _Reads();
    final controller = _Controller(const ChaoxingSnapshot(
      courses: [_course], works: [_work],
      signs: [
        ChaoxingSign(activeId: 'a1', courseId: 'course-a', classId: 'class-a',
          typeName: '本课签到甲'),
        ChaoxingSign(activeId: 'a2', courseId: 'course-b', classId: 'class-b',
          typeName: '其它课签到'),
        ChaoxingSign(activeId: 'a3', courseId: 'course-a', classId: 'other-class',
          typeName: '同课另一班签到'),
      ],
    ));
    await _mount(tester, controller, reads);
    await tester.tap(find.text('示例课程甲'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chaoxingCourseOpenSigns')));
    await tester.tap(find.byKey(const Key('chaoxingCourseOpenSigns')));
    await tester.pumpAndSettle();
    expect(find.text('本课签到甲'), findsOneWidget);
    expect(find.text('其它课签到'), findsNothing);
    expect(find.text('同课另一班签到'), findsNothing);
    expect(reads.courseReads, 0);
    expect(controller.refreshes, 0);
    expect(find.byKey(const Key('chaoxingSignFullUpdate')), findsNothing,
      reason: '课程页不能触发含往期课程的跨课扫描');
    expect(tester.takeException(), isNull);
  });
  testWidgets('课程名称直接进入工作区，概览只读快照，分类显式进入才加载', (tester) async {
    final reads = _Reads();
    final controller = _controller();
    await _mount(tester, controller, reads);
    expect(find.textContaining('点书本图标'), findsNothing);
    expect(find.text('示例作业甲'), findsNothing);
    await tester.tap(find.text('示例课程甲'));
    await tester.pumpAndSettle();
    expect(find.byType(ChaoxingCourseDetailScreen), findsOneWidget);
    expect(reads.courseReads, 0);
    expect(reads.paper, 0);
    expect(controller.refreshes, 0);
    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(reads.chapters, 1);
    expect(reads.materials, 0);
    expect(reads.study, 0);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(reads.materials, 1);
    expect(reads.study, 0);
    await tester.tap(find.text('学习记录'));
    await tester.pumpAndSettle();
    expect(reads.study, 1);
    expect(controller.refreshes, 0);
  });

  testWidgets('课程概览显式提供章节、学习记录、资料和讨论入口且按需读取', (tester) async {
    final reads = _Reads();
    final controller = _controller();
    await _mount(tester, controller, reads);
    await tester.tap(find.text('示例课程甲'));
    await tester.pumpAndSettle();

    for (final key in [
      'chaoxingCourseOpenChapters',
      'chaoxingCourseOpenStudy',
      'chaoxingCourseOpenMaterials',
      'chaoxingCourseOpenDiscuss',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }
    expect(reads.courseReads, 0, reason: '课程概览仍然只显示入口，不发章节/资料/学习记录请求');

    await tester.tap(find.byKey(const Key('chaoxingCourseOpenChapters')));
    await tester.pumpAndSettle();
    expect(reads.chapters, 1);
    expect(reads.study, 0);

    // 通过章节内的主分类即可继续访问学习记录；只有点入该页才读取。
    await tester.tap(find.text('学习记录'));
    await tester.pumpAndSettle();
    expect(reads.study, 1);
    expect(reads.materials, 0);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('示例课程甲'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingCourseOpenDiscuss')));
    await tester.pumpAndSettle();
    expect(find.text('讨论话题暂不可读取'), findsOneWidget);
    expect(find.textContaining('没有权限操作'), findsOneWidget);
    expect(controller.refreshes, 0, reason: '讨论说明和课程分类导航不能暗发扫描或写操作');
  });

  testWidgets('课程作业待做优先，同组按截止时间排序，最后显示无截止日期', (tester) async {
    ChaoxingWork work(String id, String title, {int? day, bool done = false}) =>
      ChaoxingWork(workId: id, title: title, courseId: _course.courseId,
        courseName: _course.name, dueAt: day == null ? null : DateTime(2026, 11, day),
        status: done ? ChaoxingWorkStatus.done : ChaoxingWorkStatus.todo);
    final controller = _Controller(ChaoxingSnapshot(courses: const [_course], works: [
      work('done', '已完成示例', day: 1, done: true),
      work('undated', '无截止时间示例'),
      work('later', '稍晚截止示例', day: 8),
      work('earlier', '较早截止示例', day: 5),
    ]));
    final reads = _Reads();
    await _mount(tester, controller, reads);
    await tester.tap(_mainRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('作业').first);
    await tester.pumpAndSettle();
    final positions = [for (final title in ['较早截止示例', '稍晚截止示例', '无截止时间示例', '已完成示例'])
      tester.getTopLeft(find.text(title)).dy];
    expect(positions, orderedEquals([...positions]..sort()));
    expect(positions.toSet(), hasLength(4));
    expect(reads.courseReads, 0);
    expect(controller.refreshes, 0);
  });

  testWidgets('课程学习记录保留真实零值并单独说明缺项', (tester) async {
    final reads = _Reads()
      ..studyData = const ChaoxingCourseStudy(
        cards: [
          ChaoxingStudyCard(title: '章节任务点', metrics: [
            ChaoxingStudyMetric(value: '0', unit: '个', label: '已完成任务点'),
          ]),
          ChaoxingStudyCard(title: '在线学习', series: [1, 0]),
        ],
        unavailableCards: [
          ChaoxingUnavailableStudyCard('course-points', '课程积分'),
          ChaoxingUnavailableStudyCard('attendance', '签到'),
        ],
      );
    final controller = _controller();
    await _mount(tester, controller, reads);
    await tester.tap(_mainRow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('学习记录').first);
    await tester.pumpAndSettle();
    expect(reads.study, 1);
    expect(find.text('章节任务点'), findsOneWidget);
    expect(find.text('0 个'), findsOneWidget);
    expect(find.text('已完成任务点'), findsOneWidget);
    expect(find.text('部分统计没取到'), findsOneWidget);
    expect(find.text('课程积分、签到'), findsOneWidget);
    await tester.tap(find.text('查看每日数据'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 天：1 次'), findsOneWidget);
    expect(find.text('第 2 天：0 次'), findsOneWidget);
    expect(find.text('学习记录页里没有可解析的统计卡。'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('课程资料读取失败可重试，成功查空才显示空目录', (tester) async {
    final reads = _Reads()..materialError = StateError('示例读取失败');
    await _mount(tester, _controller(), reads);
    await tester.tap(_mainRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingCourseOpenMaterials')));
    await tester.pumpAndSettle();
    expect(find.text('资料没取到'), findsOneWidget);
    const emptyText = '这个资料夹里没有可解析的条目。';
    expect(find.text(emptyText), findsNothing);
    reads.materialError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(reads.materials, 2);
    expect(find.text('资料没取到'), findsNothing);
    expect(find.text(emptyText), findsOneWidget);
  });

  testWidgets('课程资料行显示按权限启用的下载和资料夹入口', (tester) async {
    final reads = _Reads()..materialData = const ChaoxingCourseMaterial(rows: [
      ChaoxingMaterialRow(name: '讲义.pdf', size: '1 MB', dataId: 'file-1',
        type: 'pdf', downloadAllowed: true),
      ChaoxingMaterialRow(name: '受限.pdf', dataId: 'file-2', type: 'pdf'),
      ChaoxingMaterialRow(name: '课件', dataId: 'folder-1', type: 'afolder'),
      ChaoxingMaterialRow(name: '未取得入口', type: 'afolder'),
    ]);
    await _mount(tester, _controller(), reads, width: 320, scale: 2);
    await tester.tap(_mainRow);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('资料').first);
    await tester.tap(find.text('资料').first);
    await tester.pumpAndSettle();
    expect(reads.materials, 1);
    await tester.ensureVisible(find.byTooltip('下载 讲义.pdf'));
    expect(find.text('讲义.pdf'), findsOneWidget);
    expect(find.text('课件'), findsOneWidget);
    expect(find.byTooltip('下载 讲义.pdf'), findsOneWidget);
    expect(find.byTooltip('该资料不可下载'), findsOneWidget);
    final downloadButton = find.ancestor(of: find.byTooltip('下载 讲义.pdf'), matching: find.byType(IconButton));
    final blockedButton = find.ancestor(of: find.byTooltip('该资料不可下载'), matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(downloadButton.first).onPressed, isNotNull);
    expect(tester.widget<IconButton>(blockedButton.first).onPressed, isNull);
    expect(find.byTooltip('打开资料夹'), findsOneWidget);
    final unavailableFolder = find.ancestor(
      of: find.byTooltip('无法打开资料夹'), matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(unavailableFolder.first).onPressed, isNull);
    expect(find.text('无法打开资料夹'), findsOneWidget);
    expect(find.text('1 MB'), findsOneWidget);
    expect(find.textContaining('文件本体要回学习通下载'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('章节和学习记录课程入口都在320窄屏/2倍字号仍能到达', (tester) async {
    final reads = _Reads();
    await _mount(tester, _controller(), reads, width: 320, scale: 2);
    await tester.tap(find.text('示例课程甲'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chaoxingCourseOpenChapters')));
    await tester.tap(find.byKey(const Key('chaoxingCourseOpenChapters')));
    await tester.pumpAndSettle();
    expect(reads.chapters, 1);
    await tester.ensureVisible(find.text('学习记录'));
    await tester.tap(find.text('学习记录'));
    await tester.pumpAndSettle();
    expect(reads.study, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主行留白真实触摸进入工作区，书本仅为装饰图标', (tester) async {
    final reads = _Reads();
    await _mount(tester, _controller(), reads);
    expect(find.descendant(of: _mainRow, matching: find.byType(IconButton)), findsNothing);
    final rect = tester.getRect(_mainRow);
    final gesture = await tester.startGesture(rect.bottomLeft + const Offset(8, -3),
      kind: PointerDeviceKind.touch);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(ChaoxingCourseDetailScreen), findsOneWidget);
    expect(reads.courseReads, 0);
  });

  testWidgets('独立尾部只展开快照作业，作业行直达详情且无重复课程按钮', (tester) async {
    final reads = _Reads();
    final controller = _controller();
    await _mount(tester, controller, reads);
    expect(find.text('作业 1 条'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    final rect = tester.getRect(_toggle);
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(rect.width, greaterThanOrEqualTo(48));
    final gesture = await tester.startGesture(rect.center, kind: PointerDeviceKind.touch);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(ChaoxingCourseDetailScreen), findsNothing);
    expect(find.text('示例作业甲'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingOpenCoursePage')), findsNothing);
    expect(reads.courseReads, 0);
    expect(reads.paper, 0);
    await tester.tap(find.text('示例作业甲'));
    await tester.pumpAndSettle();
    expect(find.byType(ChaoxingWorkDetailScreen), findsOneWidget);
    expect(reads.paper, 1);
    expect(reads.courseReads, 0);
    expect(controller.refreshes, 0);
  });

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets('课程主行支持${key.keyLabel}直接打开，尾部支持独立展开收起', (tester) async {
      final reads = _Reads();
      await _mount(tester, _controller(), reads);
      await _focusAndActivate(tester, _toggle, key);
      expect(find.text('示例作业甲'), findsOneWidget);
      expect(find.byType(ChaoxingCourseDetailScreen), findsNothing);
      await _focusAndActivate(tester, _toggle, key);
      expect(find.text('示例作业甲'), findsNothing);
      await _focusAndActivate(tester, _mainRow, key);
      expect(find.byType(ChaoxingCourseDetailScreen), findsOneWidget);
      expect(reads.courseReads, 0);
    });
  }

  testWidgets('Tab依次访问搜索、课程主行与独立作业开关', (tester) async {
    final reads = _Reads();
    await _mount(tester, _controller(), reads);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(ChaoxingCourseDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('示例作业甲'), findsOneWidget);
    expect(find.byType(ChaoxingCourseDetailScreen), findsNothing);
    expect(reads.courseReads, 0);
  });

  testWidgets('两个动作有独立无障碍语义，展开状态可读取', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _mount(tester, _controller(), _Reads());
      final mainAction = find.descendant(of: _mainRow, matching: find.byType(FluentKeyboardAction));
      final mainData = tester.getSemantics(mainAction).getSemanticsData();
      expect(mainData.flagsCollection.isButton, isTrue);
      expect(mainData.hasAction(SemanticsAction.tap), isTrue);
      final toggleNode = tester.getSemantics(_toggle);
      expect(toggleNode.getSemanticsData().label, contains('展开示例课程甲的作业预览'));
      expect(toggleNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(_toggle).getSemanticsData().label,
        contains('收起示例课程甲的作业预览'));
      final expanded = find.byWidgetPredicate((w) => w is Semantics &&
        w.properties.expanded == true);
      expect(expanded, findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  for (final failed in [false, true]) {
    testWidgets('${failed ? '失败' : '未扫描'}状态在主行和作业预览如实保留', (tester) async {
      final reads = _Reads();
      final controller = _Controller(ChaoxingSnapshot(courses: const [_course],
        pendingCourseKeys: failed ? const [] : [_course.key],
        failedCourseKeys: failed ? [_course.key] : const []));
      await _mount(tester, controller, reads);
      expect(find.text('暂无已获取的作业记录'), findsOneWidget);
      expect(find.text('无作业记录'), findsNothing);
      final note = failed ? '本轮扫描失败' : '本轮未扫到';
      expect(find.textContaining(note), findsOneWidget);
      await tester.tap(_toggle);
      await tester.pumpAndSettle();
      expect(find.textContaining(note), findsNWidgets(2));
      expect(find.text('这门课没有作业记录'), findsNothing);
      expect(reads.courseReads, 0);
      expect(reads.paper, 0);
      expect(controller.refreshes, 0);
    });
  }

  testWidgets('快照没有取数完成时间时，不把空预览当成没有作业', (tester) async {
    final controller = _Controller(const ChaoxingSnapshot(courses: [_course]));
    await _mount(tester, controller, _Reads());
    expect(find.text('暂无已获取的作业记录'), findsOneWidget);
    expect(find.text('无作业记录'), findsNothing);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.text('尚未确认作业扫描结果'), findsNWidgets(2));
    expect(find.text('这门课没有作业记录'), findsNothing);
  });

  testWidgets('320宽双倍字号课程主行与作业开关都能显示和操作', (tester) async {
    await _mount(tester, _controller(), _Reads(), width: 320, scale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.text('示例作业甲'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
