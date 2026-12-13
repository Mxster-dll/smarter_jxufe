import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_links.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_course_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/editor_work_answers.dart';

const _work = ChaoxingWork(workId: 'work-a', title: '示例作业',
  courseId: 'course-a', courseName: '示例课程', status: ChaoxingWorkStatus.todo);
const _course = ChaoxingCourse(courseId: 'course-a', classId: 'class-a',
  cpi: 'student-a', name: '示例课程');
ChaoxingWorkPaper _paper(String answer, {int questionCount = 1}) => ChaoxingWorkPaper(
  gate: const ChaoxingWorkGate(open: true),
  pageUrl: 'https://example.invalid/sample-work-paper',
  formFields: {
    'courseId': 'course-a', 'classId': 'class-a',
    'workRelationId': 'work-a', 'enc_work': '<REDACTED>',
    'totalQuestionNum': '$questionCount',
    for (var i = 0; i < questionCount; i++) 'answertypequestion-$i': '4',
  },
  questions: [for (var i = 0; i < questionCount; i++) ChaoxingWorkQuestion(
    id: 'question-$i', index: i + 1, typeName: '简答题',
    stems: const ['请说明你的观点。'], myAnswer: answer)],
);

class _SnapshotController extends ChaoxingController {
  @override
  Future<ChaoxingSnapshot> build() async => ChaoxingSnapshot(
    courses: const [_course], works: const [_work]);
}

class _DelayedSnapshotController extends ChaoxingController {
  _DelayedSnapshotController(this.ready);
  final Completer<ChaoxingSnapshot> ready;
  @override
  Future<ChaoxingSnapshot> build() => ready.future;
}

class _UnusedStore implements ChaoxingStore {
  @override
  bool get hasSnapshot => false;
  @override
  Future<ChaoxingSnapshot?> load() async => null;
  @override
  Future<void> save(ChaoxingSnapshot snapshot) async {}
  @override
  Future<void> clear() async {}
}

ChaoxingRepository _unusedRepository() {
  final http = ChaoxingHttpClient(Dio());
  return ChaoxingRepository(
    auth: ChaoxingAuthRemoteDataSource(http),
    mooc: ChaoxingMoocRemoteDataSource(http),
    notice: ChaoxingNoticeRemoteDataSource(http),
    sign: ChaoxingSignRemoteDataSource(http),
    fetchTicket: (_) async => throw StateError('Unexpected network access'),
    store: _UnusedStore(),
  );
}

class _Submit extends ChaoxingWorkSubmitController {
  int calls = 0;
  bool ok = true;
  Object? error;
  ChaoxingWorkSubmitRequest? request;
  Completer<void>? pending;
  @override
  Future<ChaoxingWorkSubmitResult?> build() async => null;
  @override
  Future<ChaoxingWorkSubmitResult?> submit({
    required ChaoxingWorkSubmitRequest request, required String referer,
  }) async {
    calls++;
    this.request = request;
    state = const AsyncLoading();
    await pending?.future;
    if (error != null) {
      state = AsyncError(error!, StackTrace.current);
      return null;
    }
    final result = ChaoxingWorkSubmitResult(ok: ok,
      message: ok ? 'success!' : '提交次数已用完', draft: request.draft);
    state = AsyncData(result);
    return result;
  }
}

Widget _app({Widget? child, _Submit? submit,
  Future<ChaoxingWorkPaper> Function()? loadPaper,
  Future<ChaoxingCourseProgress> Function()? loadChapters,
}) => ProviderScope(overrides: [
  chaoxingControllerProvider.overrideWith(_SnapshotController.new),
  chaoxingWorkPaperProvider.overrideWith((ref, key) =>
    loadPaper?.call() ?? Future.value(_paper('<p>原答案</p>'))),
  chaoxingWorkSubmitProvider.overrideWith(() => submit ?? _Submit()),
  chaoxingCourseProgressProvider.overrideWith((ref, key) =>
    loadChapters?.call() ?? Future.value(const ChaoxingCourseProgress())),
], child: MaterialApp(home: child ?? ChaoxingWorkDetailScreen(
  work: _work, now: DateTime(2026, 11, 10))));

void _size(WidgetTester tester, {double width = 1000, double height = 2800}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('作业题 Provider 等待控制器完成异步缓存读取', () async {
    final ready = Completer<ChaoxingSnapshot>();
    final container = ProviderContainer(overrides: [
      chaoxingControllerProvider.overrideWith(
        () => _DelayedSnapshotController(ready),
      ),
      chaoxingRepositoryProvider.overrideWith((ref) async => _unusedRepository()),
    ]);
    addTearDown(container.dispose);

    final subscription = container.listen(
      chaoxingWorkPaperProvider((
        courseId: 'course-a', workId: 'work-a', answerId: 'answer-a', redit: '0',
      )),
      (_, _) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(subscription.read().isLoading, isTrue,
      reason: '磁盘缓存尚未读完时不能把已有课程误判成不存在');

    ready.complete(ChaoxingSnapshot(courses: const [_course]));
  });

  group('作业编辑会话', () {
    test('仅有排版的回填在编辑器与初始统计中都不算已答', () {
      final editor = ChaoxingWorkEditor();
      addTearDown(editor.dispose);
      final paper = _paper('<p>&nbsp;<br></p>');
      editor.reconcile(paper);
      expect(editor.field('question-0').text, isEmpty);
      expect(editor.answeredCount(paper), paper.answeredCount);
      expect(paper.answeredCount, 0);
      expect(editor.answers(paper).single.text, '<p>&nbsp;<br></p>');
    });

    test('未编辑富文本原样保留，编辑后屏幕与提交答案来自同一控制器', () {
      final editor = ChaoxingWorkEditor();
      addTearDown(editor.dispose);
      final paper = _paper('<p>原答案</p>');
      editor.reconcile(paper);
      expect(editor.field('question-0').text, '原答案');
      expect(editor.answers(paper).single.text, '<p>原答案</p>');
      editor.field('question-0').text = '新答案';
      expect(editor.dirty, isTrue);
      expect(editor.answers(paper).single.text, '新答案');
      expect(editor.answeredCount(paper), 1);
    });

    test('保留编辑刷新不覆盖，丢弃后服务器答案成为新基线', () {
      final editor = ChaoxingWorkEditor();
      addTearDown(editor.dispose);
      editor.reconcile(_paper('原答案'));
      editor.field('question-0').text = '编辑答案';
      editor.prepareRefresh(keepEdits: true);
      editor.reconcile(_paper('服务器新答案'));
      expect(editor.field('question-0').text, '编辑答案');
      expect(editor.dirty, isTrue);
      editor.prepareRefresh(keepEdits: false);
      editor.reconcile(_paper('服务器新答案'));
      expect(editor.field('question-0').text, '服务器新答案');
      expect(editor.dirty, isFalse);
    });

    test('成功回执后的基线抵御旧回填，明确手动刷新才接受服务器值', () {
      final editor = ChaoxingWorkEditor();
      addTearDown(editor.dispose);
      final paper = _paper('原答案');
      editor.reconcile(paper);
      editor.field('question-0').text = '已保存答案';
      editor.markSaved(paper);
      editor.reconcile(_paper('滞后回填'));
      expect(editor.field('question-0').text, '已保存答案');
      expect(editor.answers(paper).single.text, '<p>已保存答案</p>');
      expect(editor.dirty, isFalse);
      editor.prepareRefresh(keepEdits: true);
      editor.reconcile(_paper('服务器最新答案'));
      expect(editor.field('question-0').text, '服务器最新答案');
    });

    test('门控或空题目不会丢掉已编辑答案', () {
      final editor = ChaoxingWorkEditor();
      addTearDown(editor.dispose);
      editor.reconcile(_paper('原答案'));
      editor.field('question-0').text = '仍需保留';
      editor.reconcile(const ChaoxingWorkPaper());
      editor.reconcile(_paper('旧回填'));
      expect(editor.field('question-0').text, '仍需保留');
      expect(editor.dirty, isTrue);
    });
  });

  testWidgets('确认摘要与未答数可见，取消零请求，失败保留编辑', (tester) async {
    _size(tester);
    final submit = _Submit()..ok = false;
    await tester.pumpWidget(_app(submit: submit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('chaoxingAnswerField_question-0')), '');
    await tester.pump();
    await _tapKey(tester, 'chaoxingSubmitWorkButton');
    expect(find.textContaining('已答 0 / 1 题 · 未答 1 题'), findsOneWidget);
    expect(find.textContaining('不可撤回'), findsWidgets);
    await _tapKey(tester, 'chaoxingSubmitCancel');
    expect(submit.calls, 0);
    await tester.enterText(find.byKey(const Key('chaoxingAnswerField_question-0')), '重试前保留');
    await tester.pump();
    await _tapKey(tester, 'chaoxingSubmitWorkButton');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    expect(submit.calls, 1);
    expect(submit.request!.body['answerquestion-0'], '<p>重试前保留</p>');
    expect(find.textContaining('提交次数已用完'), findsOneWidget);
    expect(find.text('有未暂存的修改'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '重试前保留');
  });

  testWidgets('提交结果未确认时显示原错误并保留编辑，不自动重发', (tester) async {
    _size(tester);
    final submit = _Submit()..error = StateError('示例网络中断');
    await tester.pumpWidget(_app(submit: submit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '结果未知时保留');
    await tester.pump();
    await _tapKey(tester, 'chaoxingSubmitWorkButton');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    expect(submit.calls, 1);
    expect(find.byKey(const Key('chaoxingSubmitErrorBar')), findsOneWidget);
    expect(find.text('尚未确认操作结果'), findsOneWidget);
    expect(find.textContaining('示例网络中断'), findsOneWidget);
    expect(find.textContaining('先重新读取学习通上的状态'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '结果未知时保留');
    expect(find.text('有未暂存的修改'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSubmitResultBar')), findsNothing);
    expect(find.text('暂存成功'), findsNothing);
    expect(find.text('正式提交成功'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(submit.calls, 1);
  });

  testWidgets('另一份作业不显示上一份的本地提交回执', (tester) async {
    _size(tester);
    final submit = _Submit();
    await tester.pumpWidget(_app(submit: submit));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'chaoxingSaveDraftButton');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    expect(find.byKey(const Key('chaoxingSubmitResultBar')), findsOneWidget);
    final context = tester.element(find.text('作业详情'));
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
      ChaoxingWorkDetailScreen(work: const ChaoxingWork(workId: 'work-b',
        title: '另一份作业', courseId: 'course-a', courseName: '示例课程'),
        now: DateTime(2026, 11, 10)))));
    await tester.pumpAndSettle();
    expect(find.text('另一份作业'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSubmitResultBar')), findsNothing);
    expect(find.byKey(const Key('chaoxingSubmitErrorBar')), findsNothing);
    expect(submit.calls, 1);
  });

  testWidgets('提交在飞时输入禁用，成功后本地答案不被滞后回填覆盖', (tester) async {
    _size(tester);
    final submit = _Submit()..pending = Completer<void>();
    await tester.pumpWidget(_app(submit: submit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '确认保存的答案');
    await tester.pump();
    await _tapKey(tester, 'chaoxingSaveDraftButton');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    expect(submit.calls, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    submit.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '确认保存的答案');
    expect(find.text('有未暂存的修改'), findsNothing);
    expect(find.textContaining('已暂存到学习通'), findsOneWidget);
  });

  testWidgets('刷新确认可保留编辑，只有明确刷新才读取新的题目', (tester) async {
    _size(tester);
    var reads = 0;
    await tester.pumpWidget(_app(loadPaper: () async {
      reads++;
      return _paper(reads == 1 ? '原答案' : '服务器最新答案');
    }));
    await tester.pumpAndSettle();
    expect(reads, 1);
    await tester.enterText(find.byType(TextField), '编辑答案');
    await tester.pump();
    await _tapKey(tester, 'chaoxingRefreshPaper');
    expect(reads, 1);
    await _tapKey(tester, 'chaoxingKeepAndRefresh');
    expect(reads, 2);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '编辑答案');
    await _tapKey(tester, 'chaoxingRefreshPaper');
    await _tapKey(tester, 'chaoxingDiscardAndRefresh');
    expect(reads, 3);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '服务器最新答案');
    expect(find.text('有未暂存的修改'), findsNothing);
  });

  testWidgets('返回遇到修改先确认，继续编辑不丢输入', (tester) async {
    _size(tester);
    await tester.pumpWidget(_app(child: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => openChaoxingWorkDetail(context, _work,
        now: DateTime(2026, 11, 10)), child: const Text('打开作业'))))));
    await tester.tap(find.text('打开作业'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '未保存答案');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('还有未暂存的修改'), findsOneWidget);
    await _tapKey(tester, 'chaoxingKeepEditing');
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '未保存答案');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapKey(tester, 'chaoxingDiscardAndLeave');
    expect(find.text('打开作业'), findsOneWidget);
  });

  testWidgets('长作业滚动时行动栏固定可见并实时显示已答未答与修改状态', (tester) async {
    _size(tester, width: 360, height: 760);
    final paper = _paper('', questionCount: 14);
    await tester.pumpWidget(_app(loadPaper: () async => paper));
    await tester.pumpAndSettle();

    final bar = find.byKey(const Key('chaoxingWorkActionBar'));
    expect(bar, findsOneWidget);
    expect(find.text('已答 0 / 14'), findsOneWidget);
    expect(find.text('未答 14'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSaveDraftButton')), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSubmitWorkButton')), findsOneWidget);
    final before = tester.getRect(bar);
    expect(before.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));

    await tester.drag(find.byType(ListView), const Offset(0, -1600));
    await tester.pumpAndSettle();
    final after = tester.getRect(bar);
    expect(after.top, before.top);
    expect(after.bottom, before.bottom);
    expect(find.text('已答 0 / 14'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('chaoxingAnswerField_question-0')), '第一题答案');
    await tester.pump();
    expect(find.text('已答 1 / 14'), findsOneWidget);
    expect(find.text('未答 13'), findsOneWidget);
    expect(find.text('有未暂存的修改'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('暂存后退出先走原确认；取消不离开，明确成功后才离开', (tester) async {
    _size(tester, width: 420, height: 800);
    final submit = _Submit();
    await tester.pumpWidget(_app(submit: submit, child: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => openChaoxingWorkDetail(context, _work,
        now: DateTime(2026, 11, 10)), child: const Text('打开作业'))))));
    await tester.tap(find.text('打开作业'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('chaoxingAnswerField_question-0')), '离开前暂存');
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('还有未暂存的修改'), findsOneWidget);
    await _tapKey(tester, 'chaoxingSaveAndLeave');
    expect(find.text('暂存到学习通？'), findsOneWidget);
    expect(submit.calls, 0);
    await _tapKey(tester, 'chaoxingSubmitCancel');
    expect(find.text('作业详情'), findsOneWidget);
    expect(submit.calls, 0);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '离开前暂存');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapKey(tester, 'chaoxingSaveAndLeave');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    await tester.pumpAndSettle();
    expect(submit.calls, 1);
    expect(submit.request!.draft, isTrue);
    expect(submit.request!.body['answerquestion-0'], '<p>离开前暂存</p>');
    expect(find.text('打开作业'), findsOneWidget);
    expect(find.text('作业详情'), findsNothing);
  });

  testWidgets('暂存结果不明确时保留编辑并留在详情页', (tester) async {
    _size(tester, width: 420, height: 800);
    final submit = _Submit()..error = StateError('暂存响应中断');
    await tester.pumpWidget(_app(submit: submit, child: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => openChaoxingWorkDetail(context, _work,
        now: DateTime(2026, 11, 10)), child: const Text('打开作业'))))));
    await tester.tap(find.text('打开作业'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('chaoxingAnswerField_question-0')), '结果未知');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapKey(tester, 'chaoxingSaveAndLeave');
    await _tapKey(tester, 'chaoxingSubmitConfirm');
    await tester.pumpAndSettle();

    expect(submit.calls, 1);
    expect(find.text('作业详情'), findsOneWidget);
    expect(find.byKey(const Key('chaoxingSubmitErrorBar')), findsOneWidget);
    expect(find.text('暂存成功'), findsNothing);
    expect(find.text('正式提交成功'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, '结果未知');
    expect(find.text('有未暂存的修改'), findsOneWidget);
  });

  testWidgets('课程概览不取章节，切到章节才取且重复切换复用缓存', (tester) async {
    _size(tester);
    var reads = 0;
    await tester.pumpWidget(_app(child: const ChaoxingCourseDetailScreen(course: _course),
      loadChapters: () async { reads++; return const ChaoxingCourseProgress(); }));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    await tester.tap(find.text('概览'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('章节'));
    await tester.pumpAndSettle();
    expect(reads, 1);
  });

  testWidgets('320窄屏和大字号可读取详情，两个提交动作可达', (tester) async {
    _size(tester, width: 320);
    await tester.pumpWidget(ProviderScope(overrides: [
      chaoxingControllerProvider.overrideWith(_SnapshotController.new),
      chaoxingWorkPaperProvider.overrideWith((ref, key) async => _paper('原答案')),
      chaoxingWorkSubmitProvider.overrideWith(_Submit.new),
    ], child: MaterialApp(builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
      child: child!), home: ChaoxingWorkDetailScreen(work: _work,
        now: DateTime(2026, 11, 10)))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('chaoxingSubmitWorkButton')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _tapKey(tester, 'chaoxingSubmitWorkButton');
    expect(find.byKey(const Key('chaoxingSubmitConfirm')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知正文分段仍有16像素间距，读取不请求作业题目', (tester) async {
    _size(tester);
    var paperReads = 0;
    await tester.pumpWidget(_app(child: const ChaoxingNoticeDetailScreen(
      notice: ChaoxingNotice(id: 'notice-a', title: '示例通知',
        content: '第一段\r第二段', sender: '老师甲')),
      loadPaper: () async { paperReads++; return _paper('原答案'); }));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('第二段')).dy -
      tester.getBottomLeft(find.text('第一段')).dy, greaterThanOrEqualTo(16));
    expect(paperReads, 0);
    expect(find.text('老师甲'), findsOneWidget);
  });

  testWidgets('通知只打开同教学班内标识匹配的作业', (tester) async {
    _size(tester);
    var paperReads = 0;
    await tester.pumpWidget(_app(
      child: const ChaoxingNoticeDetailScreen(notice: ChaoxingNotice(
        id: 'notice-a', title: '作业提醒', content: '', sender: '',
        courseId: 'course-a', attachments: [
          ChaoxingNoticeAttachment(title: '示例作业', kind: '作业',
            examOrWorkId: 'work-b', classId: 'class-a'),
          ChaoxingNoticeAttachment(title: '改名前的作业', kind: '作业',
            examOrWorkId: 'work-a', classId: 'class-a'),
        ],
      )),
      loadPaper: () async {
        paperReads++;
        return _paper('原答案');
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('示例作业'));
    await tester.pumpAndSettle();
    expect(paperReads, 0);
    expect(find.text('作业详情'), findsNothing);

    await tester.tap(find.text('改名前的作业'));
    await tester.pumpAndSettle();
    expect(paperReads, 1);
    expect(find.text('作业详情'), findsOneWidget);
    expect(find.text('示例作业'), findsOneWidget);
  });

  test('通知考试标识不与同名作业混用', () {
    final snapshot = ChaoxingSnapshot(courses: const [_course], works: const [_work]);
    const notice = ChaoxingNotice(id: 'notice-a', title: '', content: '', sender: '',
      courseId: 'course-a');
    const attachment = ChaoxingNoticeAttachment(title: '示例作业', kind: '考试',
      examOrWorkId: 'work-a', classId: 'class-a');
    expect(chaoxingNoticeAttachmentWork(snapshot, attachment, notice), isNull);
  });

  test('通知附件缺课程标识不跨课猜测关联', () {
    final snapshot = ChaoxingSnapshot(works: const [_work]);
    final result = chaoxingNoticeAttachmentWork(snapshot,
      const ChaoxingNoticeAttachment(title: '示例作业', kind: '作业'),
      const ChaoxingNotice(id: 'notice-a', title: '', content: '', sender: ''));
    expect(result, isNull);
  });
}
