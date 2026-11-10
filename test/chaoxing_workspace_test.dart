import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_works_screen.dart';

class _Controller extends ChaoxingController {
  _Controller(this.snapshot);
  final ChaoxingSnapshot snapshot;
  int refreshes = 0;
  @override
  Future<ChaoxingSnapshot> build() async => snapshot;
  @override
  Future<void> refresh({bool force = false}) async { refreshes++; }
}

ChaoxingSnapshot _data() => ChaoxingSnapshot(
  courses: const [ChaoxingCourse(courseId: 'c1', classId: 'cl1', cpi: 'cp1', name: '261学期 示例课程')],
  works: [
    for (var i = 0; i < 24; i++) ChaoxingWork(
      workId: 'w$i', title: '练习 $i', courseId: 'c1', courseName: '示例课程',
      status: i == 23 ? ChaoxingWorkStatus.unknown : ChaoxingWorkStatus.todo,
      dueAt: DateTime(2030, 1, i + 1),
    ),
  ],
  fetchedAt: DateTime(2026, 11, 10, 20),
);

ChaoxingSnapshot _dataWithNotices() {
  final base = _data();
  return ChaoxingSnapshot(
    courses: base.courses,
    works: base.works,
    notices: const [
      ChaoxingNotice(id: 'n1', title: '已读通知', content: '旧消息', sender: '老师', read: true),
      ChaoxingNotice(id: 'n2', title: '未读通知', content: '新消息', sender: '老师'),
    ],
    fetchedAt: base.fetchedAt,
  );
}

Future<void> _mount(WidgetTester tester, Widget child, _Controller controller,
  {double width = 900, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [chaoxingControllerProvider.overrideWith(() => controller)],
    child: MaterialApp(builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('全部作业保留未知状态；搜索按多个关键词匹配且不改变原快照', () {
    final data = _data();
    final before = data.toJson();
    expect(chaoxingFilteredWorks(data).length, 24);
    expect(chaoxingFilteredWorks(data, filter: ChaoxingWorkFilter.todo).length, 23);
    expect(chaoxingFilteredWorks(data, query: '示例课程 23').single.workId, 'w23');
    expect(data.toJson(), before);
    expect(chaoxingMatchesQuery('COURSE alpha', ['Alpha', 'Course']), isTrue);
  });

  testWidgets('分类切换往返保留搜索与筛选，指标卡可强制重设筛选', (tester) async {
    await _mount(tester, const ChaoxingScreen(), _Controller(_data()));
    await tester.tap(find.text('作业').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '练习 23');
    await tester.tap(find.text('待做（23）'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Text && w.data == '练习 23'), findsNothing);

    await tester.tap(find.text('通知').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('作业').first);
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Text && w.data == '练习 23'), findsNothing);
    expect(find.text('没有匹配的作业，试试其他关键词'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller?.text ??
      tester.widget<EditableText>(find.byType(EditableText).first).controller.text, '练习 23');

    await tester.tap(find.text('概览').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingTodoCount')));
    await tester.pumpAndSettle();
    expect(find.text('待做（23）'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && w.data == '练习 23'), findsNothing);
  });

  testWidgets('未读通知指标直接进入未读筛选', (tester) async {
    await _mount(tester, const ChaoxingScreen(), _Controller(_dataWithNotices()));
    await tester.tap(find.byKey(const Key('chaoxingUnreadCount')));
    await tester.pumpAndSettle();
    expect(find.text('未读（1）'), findsOneWidget);
    expect(find.text('未读通知'), findsOneWidget);
    expect(find.text('已读通知'), findsNothing);
  });

  testWidgets('主页直接打开完整分类并本地搜索，分类不额外刷新', (tester) async {
    final controller = _Controller(_data());
    await _mount(tester, const ChaoxingScreen(), controller);
    final before = controller.refreshes;
    expect(tester.getTopLeft(find.text('概览')).dy,
      tester.getTopLeft(find.text('课程').first).dy,
      reason: '宽屏分类应同一行，不能每项撑满整行');
    await tester.tap(find.text('作业').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chaoxingListSearch')), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '练习 23');
    await tester.pumpAndSettle();
    expect(find.text('练习 23').last, findsOneWidget);
    expect(find.text('练习 1'), findsNothing);
    expect(controller.refreshes, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('完整作业分类可以滚动到第24条，未知状态不被丢弃', (tester) async {
    await _mount(tester, const ChaoxingWorksScreen(), _Controller(_data()));
    await tester.scrollUntilVisible(find.text('练习 23'), 350, scrollable: find.byType(Scrollable).last);
    expect(find.text('练习 23'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 600.0, 800.0, 1200.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('总览与完整列表 ${width.toInt()} 宽 / $scale倍文字无溢出', (tester) async {
        await _mount(tester, const ChaoxingScreen(), _Controller(_data()), width: width, scale: scale);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('作业').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('通知').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('课程').first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
