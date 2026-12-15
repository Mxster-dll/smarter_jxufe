/// 学习通**界面**渲染守卫（数据层另有 `chaoxing_data_test.dart`）。
///
/// 为什么要有这一层：数据链路的守卫再多，也拦不住「页面里 provider 读错 / 段标题拼错 /
/// 空态没兜住」。这里用**假控制器**（`ChaoxingController` 子类，只覆盖 `build` 与四个动作）
/// 喂一份固定快照，钉住主页四个区块、三个二级页的筛选与弹层、以及空数据不崩。
///
/// ⚠ 这里**不碰网络与 Hive**：控制器被整体替换，`chaoxingRepositoryProvider` 根本不会被读。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/web/in_app_web_screen.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_attachment_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_courses_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notices_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_signs_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_works_screen.dart';

/// 守卫用的「一张能提交的卷子」：**带 25 个隐藏域里的必要项**，
/// 否则界面会走「这一页不能提交」那条分支、看不到两个按钮。
const _guardPaper = ChaoxingWorkPaper(
  title: '一. 简答题（共1题，100分）',
  scoreText: '共1题，100分',
  gate: ChaoxingWorkGate(open: true, standardEnc: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'),
  pageUrl: 'https://mooc1.chaoxing.com/mooc-ans/work/doHomeWorkNew?x=1',
  formFields: {
    'courseId': '100000002',
    'classId': '200000002',
    'cpi': '900000001',
    'workRelationId': 'w1',
    'workAnswerId': '55614573',
    'standardEnc': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'enc_work': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    'totalQuestionNum': 'cccccccccccccccccccccccccccccccc',
    'answertype215259687': '4',
  },
  questions: [
    ChaoxingWorkQuestion(
      id: '215259687',
      index: 1,
      typeName: '简答题',
      stems: ['题干第一段'],
      myAnswer: '学习通上的旧答案',
    ),
  ],
);

/// 假提交控制器：只记账，**不发网络**（守卫要验「不确认就一个请求都不发」）。
class _FakeSubmit extends ChaoxingWorkSubmitController {
  int calls = 0;
  bool? lastDraft;
  String? lastReferer;
  bool ok = true;

  @override
  Future<ChaoxingWorkSubmitResult?> build() async => null;

  @override
  Future<ChaoxingWorkSubmitResult?> submit({
    required ChaoxingWorkSubmitRequest request,
    required String referer,
  }) async {
    calls++;
    lastDraft = request.draft;
    lastReferer = referer;
    final result = ChaoxingWorkSubmitResult(
      ok: ok,
      message: ok ? 'success!' : '提交次数已用完',
      stuStatus: ok ? 3 : 0,
      draft: request.draft,
    );
    state = AsyncValue<ChaoxingWorkSubmitResult?>.data(result);
    return result;
  }
}

/// 假控制器：`build` 直接给快照，四个动作只记账（**不碰仓库 / 网络 / Hive**）。
class _FakeController extends ChaoxingController {
  _FakeController(this.snapshot);

  ChaoxingSnapshot snapshot;
  int refreshes = 0;
  int noticeRefreshes = 0;
  int clears = 0;

  /// 手动刷新（force: true）的次数 —— 自动刷新不计入。
  int forcedRefreshes = 0;

  /// 签到：点开某条时「查询我的状态」的次数（1 请求/活动）。
  int signDetailCalls = 0;

  /// 签到：手动全量更新的次数与档位（false = 只本学期，true = 含往期）。
  int signFullCalls = 0;
  bool? signFullAllCourses;

  @override
  Future<bool> loadSignDetail(ChaoxingSign sign) async {
    signDetailCalls++;
    snapshot = snapshot.copyWith(
      signs: [
        for (final s in snapshot.signs)
          if (s.key == sign.key)
            s.copyWith(status: ChaoxingSignStatus.signed, statusLoaded: true)
          else
            s,
      ],
    );
    return true;
  }

  @override
  Future<void> refreshSignsFull({bool allCourses = false, ChaoxingCourse? course}) async {
    signFullCalls++;
    signFullAllCourses = allCourses;
  }

  @override
  Future<ChaoxingSnapshot> build() async => snapshot;

  void replaceSnapshot(ChaoxingSnapshot next) {
    snapshot = next;
    state = AsyncData(next);
  }

  @override
  Future<void> refresh({bool force = false}) async {
    refreshes++;
    if (force) forcedRefreshes++;
  }

  @override
  Future<void> refreshNoticesOnly() async {
    noticeRefreshes++;
  }

  @override
  Future<void> clear() async {
    clears++;
    snapshot = ChaoxingSnapshot.empty;
  }
}

const _course = ChaoxingCourse(
  courseId: '100000002',
  classId: '200000002',
  cpi: '900000001',
  name: '261学期 线性代数(工)',
);

ChaoxingSnapshot _snapshot() => ChaoxingSnapshot(
  courses: const [_course],
  works: [
    ChaoxingWork(
      workId: 'w1',
      title: '第一章 行列式',
      courseId: _course.courseId,
      courseName: _course.name,
      dueAt: DateTime(2026, 9, 20, 23, 59),
      status: ChaoxingWorkStatus.todo,
    ),
    ChaoxingWork(
      workId: 'w2',
      title: '第二章 矩阵',
      courseId: _course.courseId,
      courseName: _course.name,
      dueAt: DateTime(2026, 9, 10, 23, 59),
      status: ChaoxingWorkStatus.done,
      score: 90,
    ),
    ChaoxingWork(
      workId: 'w3',
      title: '第三章 向量组',
      courseId: _course.courseId,
      courseName: _course.name,
      status: ChaoxingWorkStatus.pendingReview,
    ),
  ],
  notices: [
    ChaoxingNotice(
      id: 'n1',
      title: '关于期中考试安排的通知',
      content: '期中考试定于第 8 周进行，具体考场另行通知。',
      sender: '教务处',
      sentAt: DateTime(2026, 9, 19, 9, 0),
    ),
    ChaoxingNotice(
      id: 'n2',
      title: '作业提醒',
      content: '你有一份作业即将截止。',
      sender: '线性代数(工)',
      sentAt: DateTime(2026, 9, 18, 9, 0),
      read: true,
      top: true,
      sourceTag: 'courseId${_course.courseId}',
      courseId: _course.courseId,
    ),
  ],
  fetchedAt: DateTime(2026, 9, 19, 20, 30),
);

/// 守卫用的主题：**把 splash 换成 `InkRipple`**。
///
/// ⚠ 为什么必须显式换（2026-10-11 实测）：测试环境里 `defaultTargetPlatform` 是 Android，
/// M3 默认 splash = `InkSparkle`，它要异步加载 GPU 着色器 `shaders/ink_sparkle.frag`；
/// 用例顺序一变，那次加载就可能落在**已经结束的用例**的 zone 里 → 下一个 pump 的用例报
/// `Exception: Asset 'shaders/ink_sparkle.frag' not found`（单独跑必过，全文件跑偶发）。
/// 与本页改版无关，属于测试装置对 GPU 资源的依赖 —— splash 工厂不影响任何断言，故换掉。
final ThemeData _guardTheme = ThemeData(splashFactory: InkRipple.splashFactory);

Widget _app(
  Widget home,
  ChaoxingController controller, {
  /// 覆盖「题目」那个 provider（守卫**只验界面口径，不打网络**）。
  ///
  /// ⚠ 2026-10-17 起作业详情页**进页面就自动取题目**，所以这里**必须默认覆盖**：
  /// 不覆盖的话 `chaoxingWorkPaperProvider` 会去建 `chaoxingRepositoryProvider` 链，
  /// 一路走到 `authBox` → 测试里没初始化 Hive → `HiveError: You need to initialize Hive`。
  ChaoxingWorkPaper? paper,

  /// 覆盖「课程页的章节与任务点进度」（同理：课程页进页面就自动取）。
  ChaoxingCourseProgress? progress,

  /// 覆盖课程页「资料」与「学习记录」两个分类的 provider（守卫不打网络）。
  ChaoxingCourseMaterial? material,
  ChaoxingCourseStudy? study,

  /// 覆盖「提交 / 暂存」控制器（守卫要验确认框与请求次数）。
  ChaoxingWorkSubmitController? submit,
  List<Override> extraOverrides = const <Override>[],
}) => ProviderScope(
  overrides: [
    chaoxingControllerProvider.overrideWith(() => controller),
    chaoxingWorkPaperProvider.overrideWith(
      (ref, key) async => paper ?? _guardPaper,
    ),
    chaoxingCourseProgressProvider.overrideWith(
      (ref, courseId) async =>
          progress ??
          const ChaoxingCourseProgress(courseId: '100000002'),
    ),
    if (submit != null)
      chaoxingWorkSubmitProvider.overrideWith(() => submit),
    ...extraOverrides,
    chaoxingCourseMaterialProvider.overrideWith(
      (ref, courseId) async =>
          material ??
          const ChaoxingCourseMaterial(
            courseId: '100000002',
            rows: [
              ChaoxingMaterialRow(
                name: '第一章 课件.pdf',
                size: '2.4 MB',
                creator: '教师甲',
                time: '2026-09-01 10:00',
              ),
            ],
          ),
    ),
    chaoxingCourseStudyProvider.overrideWith(
      (ref, courseId) async =>
          study ??
          const ChaoxingCourseStudy(
            courseId: '100000002',
            headerText: '学习记录 · 同学甲',
            remindText: '章节任务点完成进度稍显滞后，低于班级 10.1% 的同学。',
            requests: 5,
            cards: [
              ChaoxingStudyCard(
                title: '章节任务点',
                detailText: '详情',
                metrics: [
                  ChaoxingStudyMetric(value: '25', unit: '%', label: '完成率'),
                  ChaoxingStudyMetric(value: '3', unit: '名', label: '当前排名'),
                ],
                rankText: '班级排名 12',
                chartLabel: '任务点',
                chartValue: '10 / 40',
              ),
              ChaoxingStudyCard(
                title: '在线学习',
                metrics: [
                  ChaoxingStudyMetric(value: '2', unit: '次', label: '本周访问'),
                ],
                series: [0, 0, 0, 0, 0, 0, 2],
                seriesLabels: ['10-11', '10-17'],
              ),
            ],
          ),
    ),
  ],
  child: MaterialApp(
    navigatorObservers: [appRouteObserver],
    theme: _guardTheme,
    home: home,
  ),
);

/// **只在弹窗里**找文案：列表行与弹窗经常同文案（标题、状态、课程名都会重复）。
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  group('学习空间内嵌入口', () {
    testWidgets('复用学习通会话 Cookie 打开学习空间 WebView，重复点击不重复开页', (tester) async {
      final cookies = <WebSessionCookie>[
        const WebSessionCookie(
          name: 'UID',
          value: 'synthetic-passport',
          domain: 'chaoxing.com',
        ),
        const WebSessionCookie(
          name: '_uid',
          value: 'synthetic-uid',
          domain: 'chaoxing.com',
        ),
      ];
      var cookieReads = 0;
      final session = Completer<List<WebSessionCookie>>();
      final requests = <EmbeddedWebRequest>[];
      await tester.pumpWidget(_app(
        const ChaoxingScreen(),
        _FakeController(_snapshot()),
        extraOverrides: [
          chaoxingBrowserSessionCookiesProvider.overrideWith((ref) {
            cookieReads++;
            return session.future;
          }),
          webViewScreenBuilderProvider.overrideWithValue((request) {
            requests.add(request);
            return const Scaffold(body: Text('学习空间 WebView 占位'));
          }),
        ],
      ));
      await tester.pumpAndSettle();

      final entry = find.byKey(const Key('chaoxingOpenLearningSpace'));
      expect(entry, findsOneWidget);
      await tester.tap(entry);
      await tester.pump();
      expect(tester.widget<IconButton>(entry).onPressed, isNull);
      await tester.tap(entry);
      expect(requests, isEmpty);
      session.complete(cookies);
      await tester.pumpAndSettle();

      expect(find.text('学习空间 WebView 占位'), findsOneWidget);
      expect(cookieReads, 1, reason: '入口加载中时应屏蔽重复点击');
      expect(requests, hasLength(1));
      expect(requests.single.title, '学习空间');
      expect(requests.single.url, 'https://i.chaoxing.com/base');
      expect(requests.single.cookies.map((cookie) => cookie.name), ['UID', '_uid']);
      expect(requests.single.cookies.every((cookie) => cookie.domain == 'chaoxing.com'), isTrue);
      expect(requests.single.cookies.map((cookie) => cookie.value), [
        'synthetic-passport',
        'synthetic-uid',
      ]);
    });
  });

  group('★ 通知里的作业提醒（用户 2026-09-20 选定的 B 方案）', () {
    /// 一节课 + 两条平台自动发的作业通知：一条**已被作业列表覆盖**（标题包含），
    /// 一条**没扫到**（这才是要显示出来的）。
    ChaoxingSnapshot withHints() => ChaoxingSnapshot(
      courses: const [_course],
      works: [
        ChaoxingWork(
          workId: 'w1',
          title: '第一章 行列式',
          courseId: _course.courseId,
          courseName: _course.name,
          dueAt: DateTime(2026, 9, 20, 23, 59),
          status: ChaoxingWorkStatus.todo,
        ),
      ],
      notices: [
        ChaoxingNotice(
          id: 'dup',
          title: '作业:《261学期 线性代数（工）》第一章 行列式',
          content: '已发布',
          sender: '某老师',
          courseId: _course.courseId,
          sourceTag: 'courseId${_course.courseId}',
          sentAt: DateTime(2026, 9, 17, 9),
        ),
        ChaoxingNotice(
          id: 'gap',
          title: '作业:《261学期 线性代数（工）》第二章 矩阵',
          content: '已发布，请在截止时间前提交。',
          sender: '某老师',
          courseId: _course.courseId,
          sourceTag: 'courseId${_course.courseId}',
          sentAt: DateTime(2026, 9, 18, 9),
        ),
        ChaoxingNotice(
          id: 'ended',
          title: '作业结束提醒',
          content: '作业已结束',
          sender: '某老师',
          courseId: _course.courseId,
          sentAt: DateTime(2026, 9, 16, 9),
        ),
      ],
      fetchedAt: DateTime(2026, 9, 20, 8),
    );

    Finder hintCard() => find.ancestor(
      of: find.text('通知里的作业提醒'),
      matching: find.byType(ChaoxingSectionCard),
    );

    testWidgets('只显示「没扫到」的那条，点开是通知详情', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(withHints());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('通知里的作业提醒'), findsOneWidget);
      expect(
        find.descendant(of: hintCard(), matching: find.byType(ChaoxingNoticeRow)),
        findsOneWidget,
        reason: '已扫到的那条（标题里含作业标题）与「作业结束提醒」都不该进来',
      );
      expect(
        find.descendant(of: hintCard(), matching: find.textContaining('第二章 矩阵')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hintCard(), matching: find.textContaining('第一章 行列式')),
        findsNothing,
      );

      await tester.tap(find.descendant(of: hintCard(), matching: find.byType(ChaoxingNoticeRow)));
      await tester.pumpAndSettle();
      // 2026-10-11：详情是**独立页**（不再是弹窗）
      expect(find.byType(ChaoxingNoticeDetailScreen), findsOneWidget);
      expect(find.text('作业:《261学期 线性代数（工）》第二章 矩阵'), findsOneWidget);
      expect(find.text('已发布，请在截止时间前提交。'), findsOneWidget);
    });

    testWidgets('没有「没扫到」的作业通知时整块不画（不留空卡片）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('通知里的作业提醒'), findsNothing,
          reason: '默认快照里那条「作业提醒」不是 `作业:` 开头，不该被当成发布类通知');
    });

    testWidgets('非当下学期的课：课程页挂「未扫描」备注，而不是「这门课没有作业记录」',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(
        ChaoxingSnapshot(
          courses: const [_course],
          works: const [],
          notices: const [],
          skippedCourseKeys: [_course.key],
          fetchedAt: DateTime(2026, 9, 20, 8),
        ),
      );
      await tester.pumpWidget(_app(const ChaoxingCoursesScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('非当下学期，未扫描（只扫当下学期）'), findsOneWidget);
      expect(find.text('这门课没有作业记录'), findsNothing);
    });
  });

  group('主页', () {
    testWidgets('全部课程：刷新后旧学期不再可选，关键词仍保留', (tester) async {
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingCoursesScreen(), controller));
      await tester.pumpAndSettle();
      expect(find.text('全部（1）'), findsOneWidget);
      expect(find.text('显示 1 / 1 门课程'), findsOneWidget);

      await tester.tap(find.text('261学期'));
      await tester.enterText(find.byType(TextField), '示例');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的课程，试试其他关键词'), findsOneWidget);

      controller.replaceSnapshot(const ChaoxingSnapshot(courses: [
        ChaoxingCourse(courseId: 'old', classId: 'sample', cpi: '', name: '252学期 示例课程'),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('261学期'), findsNothing);
      expect(find.text('显示 1 / 1 门课程'), findsOneWidget);
      expect(find.text('示例课程'), findsOneWidget);
      expect(find.text('示例'), findsOneWidget);
      expect(controller.refreshes, 0);
    });

    testWidgets('概览四区块都渲染，指标卡六个数与角标口径一致', (tester) async {
      // 主页是长滚动页：默认 800×600 视口下第四个区块根本不会被 build
      // （ListView 惰性构建），所以先把视口放大再断言。
      // ⚠ `physicalSize` 是**物理像素**，测试默认 dpr = 3 → 必须同时把 dpr 设成 1，
      // 否则 1000×2400 实际只有 333×800 逻辑像素（比默认还窄）。
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('学习通'), findsOneWidget);

      // 指标卡六个数（Key 是页面自己定的口径；2026-10-11 Fluent 改造后
      // 「进行中 / 已确认未签」进了签到卡的 footer，Key 不变）
      expect(find.byKey(const Key('chaoxingTodoCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingUnreadCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingCourseCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingSignCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingOpenSignCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingAbsentSignCount')), findsOneWidget);
      expect(find.text('1'), findsWidgets, reason: '待做 1 / 未读 1 / 课程 1');

      // 分类条仅今天、作业、通知、课程，签到归属课程
      for (final label in ['今天', '作业', '通知']) {
        expect(find.text(label), findsOneWidget, reason: '分类条要有「$label」');
      }
      expect(find.text('课程'), findsWidgets,
        reason: '分类条课程入口与课程数快捷统计都可见');

      // 今天工作台先呈现当前待办；已完成历史折叠，课程统计为快捷入口。
      expect(find.text('现在要处理'), findsOneWidget);
      expect(find.text('按截止时间排列的待做作业'), findsOneWidget);
      expect(find.text('最近完成'), findsOneWidget);
      expect(find.textContaining('我的课程'), findsNothing);

      // 内容行：待做作业可直接打开，未读通知在后续区块。
      expect(find.text('第一章 行列式'), findsOneWidget);
      expect(find.text('关于期中考试安排的通知'), findsOneWidget);
      expect(find.textContaining('线性代数(工)'), findsWidgets);

      // 切到「课程」分类 → 完整课程列表直接可用，不再先看预览再点“查看全部”。
      await tester.tap(find.text('课程').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chaoxingListSearch')), findsOneWidget);
      expect(find.textContaining('线性代数(工)'), findsWidgets);
      expect(find.text('查看全部作业'), findsNothing);
      expect(find.text('查看全部课程'), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('空快照不崩，且首次进入会自动取数（闸门只拦「有数据」的情形）', (tester) async {
      final controller = _FakeController(ChaoxingSnapshot.empty);
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('学习通'), findsOneWidget);
      // `_autoRefreshAll` 的闸门条件是「快照非空 且 窗口未过」→ **空快照必须放行**，
      // 否则新用户进来永远停在空页面（这条是口径，不是巧合）。
      expect(controller.refreshes, 1);
    });
  });

  group('二级页', () {
    testWidgets('作业页：四档筛选各自只留该档', (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingWorksScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('第一章 行列式'), findsOneWidget);
      expect(find.text('第二章 矩阵'), findsOneWidget);

      await tester.tap(find.text('已完成（1）'));
      await tester.pumpAndSettle();
      expect(find.text('第二章 矩阵'), findsOneWidget);
      expect(find.text('第一章 行列式'), findsNothing);

      await tester.tap(find.text('待做（1）'));
      await tester.pumpAndSettle();
      expect(find.text('第一章 行列式'), findsOneWidget);
      expect(find.text('第二章 矩阵'), findsNothing);
    });

    testWidgets('★ 通知正文按段落渲染，段间有实间距（用户 2026-10-16：「分段不明显，阅读困难」）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);

      // 超星正文用**单个 \r** 分段（实测快照：\r\n 与 \n 各 0 个）
      const notice = ChaoxingNotice(
        id: 'n1',
        title: '多段通知',
        content: '第一段文字\r第二段文字\r\r第三段文字',
        sender: '教务处',
      );
      final controller = _FakeController(
        ChaoxingSnapshot(
          courses: const [_course],
          works: const [],
          notices: const [notice],
          fetchedAt: DateTime(2026, 9, 19, 20, 30),
        ),
      );
      await tester.pumpWidget(
        _app(const ChaoxingNoticeDetailScreen(notice: notice), controller),
      );
      await tester.pumpAndSettle();

      // 三段各是一个独立 Text（不是一整块）
      for (final para in ['第一段文字', '第二段文字', '第三段文字']) {
        expect(find.text(para), findsOneWidget, reason: '「$para」应当独立成段');
      }
      expect(
        find.textContaining('\r'),
        findsNothing,
        reason: 'CR 是控制符，不许漏到界面上（漏了就会糊成一段）',
      );

      // 段间**实间距** ≥ FluentSpacing.lg(16)：靠一行换行凑出来的间距达不到这个值
      final r1 = tester.getRect(find.text('第一段文字'));
      final r2 = tester.getRect(find.text('第二段文字'));
      final r3 = tester.getRect(find.text('第三段文字'));
      expect(r2.top - r1.bottom, greaterThanOrEqualTo(16.0), reason: '一↔二 段间距');
      expect(r3.top - r2.bottom, greaterThanOrEqualTo(16.0), reason: '二↔三 段间距');
    });

    testWidgets('★ 通知详情照原页面：富文本段落 + 附件行（作业类跳我们的作业页）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      const rich = ChaoxingNotice(
        id: 'n1',
        title: '作业发布通知',
        content: '纯文本正文（富文本优先，不该画这个）',
        sender: '学习通知',
        rtfContent: '<p>第一段富文本</p><p>第二段富文本</p>',
        attachments: [
          ChaoxingNoticeAttachment(
            type: 25,
            kind: '作业',
            title: '第一章 行列式',
            summary: '9月20日前提交',
            courseId: '100000002',
          ),
        ],
        recipientNames: ['同学甲'],
        recipientClasses: ['261学期 线性代数(工)'],
        receiverCount: 40,
        readCount: 12,
      );
      final controller = _FakeController(
        ChaoxingSnapshot(
          courses: const [_course],
          works: _snapshot().works,
          notices: const [rich],
          fetchedAt: DateTime(2026, 9, 19, 20, 30),
        ),
      );
      await tester.pumpWidget(
        _app(const ChaoxingNoticeDetailScreen(notice: rich), controller),
      );
      await tester.pumpAndSettle();

      // 富文本正文（不是纯文本那行）
      expect(find.text('第一段富文本'), findsOneWidget);
      expect(find.text('第二段富文本'), findsOneWidget);
      expect(find.textContaining('纯文本正文'), findsNothing);
      // 元信息带收件范围（原页面也有）
      expect(find.text('收件范围'), findsOneWidget);
      expect(find.textContaining('已读 12/40'), findsOneWidget);
      // 附件卡
      expect(find.text('附件与关联（1）'), findsOneWidget);
      expect(find.text('作业 · 9月20日前提交 · 点开看作业详情'), findsOneWidget);
      expect(find.textContaining('要回学习通里打开'), findsNothing,
          reason: '对得上号的作业类附件应当可点，而不是叫用户回学习通');

      // 点附件 → 进我们自己的作业详情页
      await tester.tap(find.text('第一章 行列式').first);
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingWorkDetailScreen), findsOneWidget);
    });

    testWidgets('通知云盘附件可以进入按需预览/下载页，打开详情不自动读取文件', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1800);
      addTearDown(tester.view.reset);
      const fileNotice = ChaoxingNotice(
        id: 'notice-synthetic',
        title: '含附件的通知',
        content: '合成通知正文',
        sender: '学习通知',
        attachments: [ChaoxingNoticeAttachment(
          type: 18,
          title: '课程讲义.pdf',
          cloudObjectId: 'synthetic-object-01',
          cloudResid: 'synthetic-resid-01',
          cloudSuffix: 'pdf',
        ), ChaoxingNoticeAttachment(
          title: '限制.pdf',
          cloudObjectId: 'synthetic-locked',
          cloudResid: 'synthetic-resid-02',
          cloudDownloadForbidden: true,
        )],
      );
      final controller = _FakeController(ChaoxingSnapshot(notices: const [fileNotice]));
      await tester.pumpWidget(_app(
        const ChaoxingNoticeDetailScreen(notice: fileNotice), controller));
      await tester.pumpAndSettle();
      expect(find.text('点开预览或下载'), findsOneWidget);
      expect(find.text('发件人禁止下载'), findsOneWidget);
      await tester.tap(find.text('限制.pdf'));
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingAttachmentScreen), findsNothing);
      await tester.tap(find.text('课程讲义.pdf').last);
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingAttachmentScreen), findsOneWidget);
      expect(find.byKey(const Key('chaoxingAttachmentPreview')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingAttachmentDownload')), findsOneWidget);
      expect(controller.refreshes, 0);
    });

    testWidgets('★ 题目自动取：进页面就有（无需点按钮）；门控时照学习通原话说明', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);
      final todo = _snapshot().works.first;

      // 门控态：自动取 → 直接显示学习通原话（不是「加载失败」，也不再需要点按钮）
      await tester.pumpWidget(
        _app(
          ChaoxingWorkDetailScreen(work: todo, now: DateTime(2026, 9, 19, 10)),
          _FakeController(_snapshot()),
          paper: const ChaoxingWorkPaper(
            gate: ChaoxingWorkGate(finishStandard: 60),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chaoxingLoadPaper')), findsNothing,
          reason: '不再有「查看题目」按钮 —— 进页面自动取');
      expect(find.text('这份作业现在打不开'), findsOneWidget);
      expect(find.textContaining('章节任务点未完成 60%'), findsOneWidget);
      expect(find.textContaining('加载失败'), findsNothing);
    });

    testWidgets('★ 题目自动取拿到卷子：题号 + 题型 + 题干 + 我的作答 + 附件 + 刷新入口', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);
      final todo = _snapshot().works.first;
      await tester.pumpWidget(
        _app(
          ChaoxingWorkDetailScreen(work: todo, now: DateTime(2026, 9, 19, 10)),
          _FakeController(_snapshot()),
          paper: ChaoxingWorkPaper(
            title: '一. 简答题（共1题，100分）',
            scoreText: '共1题，100分',
            gate: const ChaoxingWorkGate(open: true, standardEnc: 'abc'),
            questions: const [
              ChaoxingWorkQuestion(
                id: '215259687',
                index: 1,
                typeName: '简答题',
                stems: ['题干第一段', '题干第二段'],
                myAnswer: '我的答案样例',
              ),
            ],
            attachments: const ['样例附件.pdf'],
            attachmentFiles: const [ChaoxingWorkAttachment(
              name: '样例附件.pdf',
              url: 'https://mooc1.chaoxing.com/workAttach/sample.pdf',
            )],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('第 1 题'), findsOneWidget);
      expect(find.text('简答题'), findsOneWidget);
      expect(find.text('题干第一段'), findsOneWidget);
      expect(find.text('题干第二段'), findsOneWidget);
      expect(find.textContaining('我的作答'), findsWidgets);
      expect(find.text('我的答案样例'), findsOneWidget);
      expect(find.textContaining('已答 1 / 1'), findsOneWidget);
      expect(find.textContaining('作业附件（1）'), findsOneWidget);
      // 进程内已缓存 → 想拿最新状态就点刷新
      expect(find.byKey(const Key('chaoxingRefreshPaper')), findsOneWidget);
      // 只读口径要写在页面上
      expect(find.textContaining('我的作答'), findsWidgets);
      await tester.tap(find.byKey(const Key(
        'chaoxingWorkAttachment:样例附件.pdf')));
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingAttachmentScreen), findsOneWidget);
      expect(find.byKey(const Key('chaoxingAttachmentDownload')), findsOneWidget);
    });

    testWidgets('★ 没有可解析题目时仍显示作业附件', (tester) async {
      final todo = _snapshot().works.first;
      await tester.pumpWidget(
        _app(
          ChaoxingWorkDetailScreen(work: todo, now: DateTime(2026, 9, 19, 10)),
          _FakeController(_snapshot()),
          paper: const ChaoxingWorkPaper(
            gate: ChaoxingWorkGate(open: true, standardEnc: 'abc'),
            attachments: ['课程资料.pdf'],
            attachmentFiles: [ChaoxingWorkAttachment(
              name: '课程资料.pdf',
              url: 'https://mooc1.chaoxing.com/workAttach/material.pdf',
            )],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('没有可显示的题目'), findsOneWidget);
      expect(find.textContaining('作业附件（1）'), findsOneWidget);
      expect(find.text('课程资料.pdf'), findsOneWidget);
    });

    testWidgets('★ 课程页「章节」分类：进度环 + 章进度条 + 节「待完成」', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(
        _app(
          const ChaoxingCoursesScreen(),
          controller,
          progress: const ChaoxingCourseProgress(
            courseId: '100000002',
            enc: 'synthetic-course-enc',
            chapters: [
              ChaoxingChapter(
                index: '1',
                name: '教学大纲、进度表与课件',
                donePoints: 1,
                totalPoints: 4,
                percent: 25,
                sections: [
                  ChaoxingChapterSection(
                    code: '1.1',
                    name: '教学大纲',
                    pendingPoints: 1,
                  ),
                  ChaoxingChapterSection(
                    code: '1.2',
                    name: '课件',
                    knowledgeId: 'synthetic-knowledge-id',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 课程名称/主行就是课程页的主入口，不必展开或点书本图标。
      await tester.tap(find.textContaining('线性代数').first);
      await tester.pumpAndSettle();
      expect(find.text('课程页'), findsOneWidget);

      // ⚠ 2026-10-17：课程页改成**六个分类**，默认落在「概览」——
      // 章节进度要切到「章节」分类才取/才画（这就是「按分类取数」的口径）。
      await tester.tap(find.text('章节'));
      await tester.pumpAndSettle();

      // 章节进度可视化
      expect(find.text('25%'), findsOneWidget);
      expect(find.textContaining('已完成 1 / 4'), findsOneWidget);
      expect(find.text('1. 教学大纲、进度表与课件'), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('1.1 教学大纲'), findsOneWidget);
      expect(find.text('1 个待完成'), findsOneWidget);
      expect(find.text('1.2 课件'), findsOneWidget);
      expect(find.byKey(const Key('chaoxingRefreshCourseProgress')), findsOneWidget);
      // 如实口径要写出来（「一次只返回一章」）
      expect(find.textContaining('一次只返回一章'), findsOneWidget);
      expect(
        find.byKey(const Key('chaoxingOpenTaskPoint:synthetic-knowledge-id')),
        findsOneWidget,
        reason: '章节任务点入口应可用；课件预览加载由独立测试覆盖',
      );
      // 看课程页不该触发整页刷新
      expect(controller.refreshes, 0);
    });

    testWidgets('★ 课程页六个分类：切换才取数，各分类内容按口径渲染', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.reset);
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(
        _app(const ChaoxingCoursesScreen(), controller),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('线性代数').first);
      await tester.pumpAndSettle();
      expect(find.text('课程页'), findsOneWidget);

      // 六个分类条
      for (final label in ['概览', '章节', '作业', '资料', '学习记录', '讨论']) {
        expect(find.text(label), findsWidgets, reason: '分类条要有「$label」');
      }
      // 概览：作业 / 签到 / 通知三行
      expect(find.textContaining('作业'), findsWidgets);
      expect(find.text('签到'), findsOneWidget);

      // 切到「资料」：显示清单 + 只读口径
      await tester.tap(find.text('资料'));
      await tester.pumpAndSettle();
      expect(find.text('第一章 课件.pdf'), findsOneWidget);
      expect(find.textContaining('不会移动或删除'), findsOneWidget);

      // 切到「学习记录」：显示统计卡（真值口径）
      await tester.tap(find.text('学习记录'));
      await tester.pumpAndSettle();
      expect(find.text('智能提醒'), findsOneWidget);
      expect(find.text('章节任务点'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('当前排名'), findsOneWidget);
      expect(find.text('在线学习'), findsOneWidget);
      expect(find.text('10-11 → 10-17'), findsOneWidget, reason: '近 7 天序列要画出来');
      expect(find.textContaining('空占位'), findsOneWidget, reason: '要如实说明真值来自卡接口');

      // 也可从概览进入讨论区，只显示不可用提示，不探测内容。
      await tester.tap(find.text('概览'));
      await tester.pumpAndSettle();
      expect(find.text('讨论页面需要独立权限；目前无法读取话题内容'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chaoxingCourseOpenDiscuss')));
      await tester.pumpAndSettle();
      expect(find.text('讨论话题暂不可读取'), findsOneWidget);
      expect(find.textContaining('你没有权限操作'), findsOneWidget);

      // 全程不触发整页刷新
      expect(controller.refreshes, 0);
    });

    testWidgets('★★ 提交守卫：**不确认就一个请求都不发**；确认后才发且 draft 正确', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.reset);
      final todo = _snapshot().works.first;
      final submit = _FakeSubmit();
      await tester.pumpWidget(
        _app(
          ChaoxingWorkDetailScreen(work: todo, now: DateTime(2026, 9, 19, 10)),
          _FakeController(_snapshot()),
          submit: submit,
        ),
      );
      await tester.pumpAndSettle();

      // ① 两个按钮都在，且**一次都没调**提交
      expect(find.byKey(const Key('chaoxingSubmitWorkButton')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingSaveDraftButton')), findsOneWidget);
      expect(submit.calls, 0, reason: '光打开页面不许发写请求');

      // ② 点「提交作业」→ 弹确认框；**取消** → 仍然一次都没发
      await tester.tap(find.byKey(const Key('chaoxingSubmitWorkButton')));
      await tester.pumpAndSettle();
      expect(find.text('确认提交这份作业？'), findsOneWidget);
      expect(find.textContaining('不可撤回'), findsWidgets);
      await tester.tap(find.byKey(const Key('chaoxingSubmitCancel')));
      await tester.pumpAndSettle();
      expect(submit.calls, 0, reason: '取消确认 → 一个请求都不发');

      // ③ 再点，**确认** → 发一次，draft=false（正式提交）
      await tester.tap(find.byKey(const Key('chaoxingSubmitWorkButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chaoxingSubmitConfirm')));
      await tester.pumpAndSettle();
      expect(submit.calls, 1);
      expect(submit.lastDraft, isFalse, reason: '「提交作业」走 saveStatus=0');
      expect(submit.lastReferer, contains('doHomeWorkNew'), reason: 'Referer = 做题页');
      // 成功回执要显示（学习通原话）
      expect(find.byKey(const Key('chaoxingSubmitResultBar')), findsOneWidget);
      expect(find.text('正式提交成功'), findsOneWidget);

      // ④ 「暂存到学习通」→ 确认后 draft=true
      await tester.tap(find.byKey(const Key('chaoxingSaveDraftButton')));
      await tester.pumpAndSettle();
      expect(find.text('暂存到学习通？'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chaoxingSubmitConfirm')));
      await tester.pumpAndSettle();
      expect(submit.calls, 2);
      expect(submit.lastDraft, isTrue, reason: '「暂存」走 saveStatus=1');
    });

    testWidgets('表单与作业不匹配时，仍可读题但不能暂存或提交', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.reset);
      final snapshot = _snapshot();
      final anotherWork = snapshot.works[1];
      final submit = _FakeSubmit();
      await tester.pumpWidget(_app(
        ChaoxingWorkDetailScreen(work: anotherWork, now: DateTime(2026, 9, 19, 10)),
        _FakeController(snapshot), submit: submit,
      ));
      await tester.pumpAndSettle();
      expect(find.text('题干第一段'), findsOneWidget);
      expect(find.textContaining('无法确认作答表单属于指定作业及教学班'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chaoxingSaveDraftButton')));
      await tester.tap(find.byKey(const Key('chaoxingSubmitWorkButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chaoxingSubmitConfirm')), findsNothing);
      expect(submit.calls, 0);
    });

    testWidgets('★ 提交失败：把学习通原话显示出来（不装作成功）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 3000);
      addTearDown(tester.view.reset);
      final todo = _snapshot().works.first;
      final submit = _FakeSubmit()..ok = false;
      await tester.pumpWidget(
        _app(
          ChaoxingWorkDetailScreen(work: todo, now: DateTime(2026, 9, 19, 10)),
          _FakeController(_snapshot()),
          submit: submit,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chaoxingSubmitWorkButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chaoxingSubmitConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('平台未确认成功'), findsOneWidget);
      expect(find.textContaining('提交次数已用完'), findsOneWidget);
      expect(find.textContaining('提交成功'), findsNothing);
    });

    testWidgets('通知页：点一行进详情页，且不写任何「已读」', (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingNoticesScreen(), controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('关于期中考试安排的通知'));
      await tester.pumpAndSettle();
      // 2026-10-11：详情是**独立页**（不再是弹窗）—— 列表行被新路由盖住且 offstage，
      // `find.text` 默认跳过 offstage，所以这里不必再 `descendant(of: AlertDialog)`。
      expect(find.byType(ChaoxingNoticeDetailScreen), findsOneWidget);
      expect(find.textContaining('期中考试定于第 8 周'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(controller.refreshes, 0, reason: '只读：看通知不触发任何写操作');
    });
    testWidgets('课程页：展开一门课能看到它的作业', (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingCoursesScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.textContaining('线性代数(工)'), findsWidgets);
      await tester.tap(find.byKey(ValueKey('chaoxingCourseWorksToggle:${_course.key}')));
      await tester.pumpAndSettle();
      expect(find.text('第一章 行列式'), findsOneWidget);
      expect(find.text('第三章 向量组'), findsOneWidget);
    });
  });

  group('概览卡动作', () {
    testWidgets('刷新按钮会真的调 refresh（且不抛）', (tester) async {
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      final before = controller.refreshes; // 进入页面时的那一次
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(controller.refreshes, before + 1);
    });

    testWidgets('切换账号后旧清除确认不生效，再次确认才清除', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 1200);
      addTearDown(tester.view.reset);
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller,
        extraOverrides: [currentAccountProvider.overrideWith((ref) => '2202500001')],
      ));
      await tester.pumpAndSettle();

      Future<void> openConfirmation() async {
        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('清除本机数据'));
        await tester.pumpAndSettle();
        expect(find.text('清除本机学习通数据'), findsOneWidget);
      }

      await openConfirmation();
      final scope = ProviderScope.containerOf(tester.element(find.byType(ChaoxingScreen)));
      scope.read(currentAccountProvider.notifier).state = '2202500002';
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();
      expect(controller.clears, 0);

      await openConfirmation();
      await tester.tap(find.text('清除'));
      await tester.pumpAndSettle();
      expect(controller.clears, 1);
    });

    testWidgets('★ 手动刷新带 force（才越得过风控冷却），自动刷新不带', (tester) async {
      // 口径（用户 2026-09-19 报「刷新会刷新没」之后定的）：仓库命中风控会进
      // 冷却窗口，**自动刷新**（进入页面 / 返回 / 回前台）必须尊重它，否则会在
      // 验证码窗口里反复撞墙；**手动**下拉 / 点刷新是用户明确要求，允许越过。
      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(
        controller.refreshes,
        greaterThan(0),
        reason: '进入页面会自动取一次数',
      );
      expect(
        controller.forcedRefreshes,
        0,
        reason: '自动那一次不许带 force',
      );

      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(controller.forcedRefreshes, 1, reason: '点刷新 = 手动 = force');
    });
  });

  group('消息点击看详情（用户 2026-09-19：「我希望消息可以点击看详情」）', () {
    testWidgets('主页「通知消息」区块的行进独立详情页；课程名查得到才印', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();
      // 进入页面本身会自动刷新（次数是页面自己的口径，别钉死）；这里只关心
      // **点消息前后取数次数不变** —— 只读、不改「已读」。
      final before = controller.refreshes;
      // ① 无课程归属的通知（n1）：只有发件人/时间 + 正文，**不印「所属课程」**
      await tester.tap(find.text('关于期中考试安排的通知'));
      await tester.pumpAndSettle();
      // 2026-10-11：详情从弹窗改成**独立页**（用户：「不要显示浮窗，而是显示一个独立页面」）
      expect(find.byType(ChaoxingNoticeDetailScreen), findsOneWidget);
      expect(
        find.textContaining('期中考试定于第 8 周'),
        findsOneWidget,
        reason: '主页不再只是跳「全部通知」，本行就得能看全文',
      );
      expect(find.textContaining('所属课程'), findsNothing);
      expect(find.text('教务处'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingNoticeDetailScreen), findsNothing);

      // ② 带 courseId 的通知（n2）：多一行「所属课程」，且是**课程名**不是裸 id
      await tester.tap(find.text('通知').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('作业提醒'));
      await tester.pumpAndSettle();
      expect(find.text('所属课程'), findsOneWidget);
      expect(find.text(_course.name), findsWidgets);
      expect(
        find.textContaining(_course.courseId),
        findsNothing,
        reason: 'courseId 是内部编号，不许回显给用户',
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      // 2026-09-20 收敛：本页**撤掉了 `subscribeRoute`** —— 详情（也是路由）关掉不再
      // 触发「返回即刷新」，所以计数必须纹丝不动。下面两条同时守住「只读」。
      expect(
        controller.refreshes,
        before,
        reason: '看消息 / 返回都不该取数（一次取数 ~70 个请求）',
      );
      expect(controller.noticeRefreshes, 0);
      expect(controller.clears, 0);
    });

    testWidgets('分类往返保留上下文，子页返回不触发无意义全量扫描', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      final before = controller.refreshes;
      await tester.tap(find.text('作业').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('chaoxingListSearch')), '第一章');
      await tester.pumpAndSettle();
      await tester.tap(find.text('今天').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('作业').first);
      await tester.pumpAndSettle();
      expect(find.text('第一章'), findsWidgets,
        reason: '切换分类再回来应保留搜索内容与筛选上下文');
      expect(controller.refreshes, before,
        reason: '本地分类切换不应重跑约70个请求');
    });

    testWidgets('可点性有可见提示：传了 onTap 才出右箭头', (tester) async {
      const notice = ChaoxingNotice(
        id: 'n9',
        title: '测试通知',
        content: '正文',
        sender: '学习通',
      );
      final now = DateTime(2026, 9, 19, 12);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChaoxingNoticeRow(notice: notice, now: now)),
        ),
      );
      expect(find.byIcon(Icons.chevron_right), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChaoxingNoticeRow(
              notice: notice,
              now: now,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });
  });

  group('作业点击看详情（用户 2026-09-19：「也做」→ 与通知同一套）', () {
    testWidgets('全部作业页：点一行进详情页（状态 / 绝对时刻 / 课程；「剩余」只给待做）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingWorksScreen(), controller));
      await tester.pumpAndSettle();

      // 待做（w1）：开始时间缺失给「—」，有「剩余」行
      await tester.tap(find.text('第一章 行列式'));
      await tester.pumpAndSettle();
      // 2026-10-11：作业详情从弹窗改成**独立页**（用户：「不要显示浮窗」）
      expect(find.byType(ChaoxingWorkDetailScreen), findsOneWidget);
      expect(find.text('待做'), findsOneWidget);
      expect(find.text('2026-09-20 23:59'), findsOneWidget, reason: '截止用绝对时刻');
      expect(find.text('剩余时间'), findsOneWidget);
      expect(find.text('—'), findsOneWidget, reason: '开始时间缺失');
      expect(find.text(_course.name), findsWidgets, reason: '课程名进详情');

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 已完成（w2）：状态自带分数；**没有**「剩余」——
      // 已完成/待批阅谈「已过期 X」是误导（与 `ChaoxingWork.isOverdueAt` 同口径）
      await tester.tap(find.text('第二章 矩阵'));
      await tester.pumpAndSettle();
      expect(find.text('已完成 90 分'), findsWidgets);
      expect(find.text('2026-09-10 23:59'), findsOneWidget);
      expect(find.text('剩余'), findsNothing);
    });

    testWidgets('主页两个作业区块的行直接可点（不必先进「全部作业」）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      // 待做作业区块
      await tester.tap(find.text('第一章 行列式'));
      await tester.pumpAndSettle();
      expect(find.byType(ChaoxingWorkDetailScreen), findsOneWidget);
      expect(find.text('2026-09-20 23:59'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 最近完成是折叠历史区，展开后再检查该作业行可达。
      await tester.tap(find.text('最近完成'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('第二章 矩阵'));
      await tester.pumpAndSettle();
      expect(find.text('已完成 90 分'), findsWidgets);
    });

    testWidgets('作业行同样「传了 onTap 才出右箭头」', (tester) async {
      final work = ChaoxingWork(
        workId: 'w9',
        title: '第九章 二次型',
        courseId: _course.courseId,
        courseName: _course.name,
        dueAt: DateTime(2026, 9, 22, 23, 59),
        status: ChaoxingWorkStatus.todo,
      );
      final now = DateTime(2026, 9, 19, 12);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ChaoxingWorkRow(work: work, now: now)),
        ),
      );
      expect(find.byIcon(Icons.chevron_right), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChaoxingWorkRow(work: work, now: now, onTap: () {}),
          ),
        ),
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });
  });

  group('★ 作业详情页：题目自动取 + **提交/暂存**（2026-10-17 起唯一写操作）', () {
    testWidgets('待做作业：进详情页自动取题目；作答可编辑；**不点按钮不发写请求**', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      final submit = _FakeSubmit();
      await tester.pumpWidget(
        _app(const ChaoxingWorksScreen(), controller, submit: submit),
      );
      await tester.pumpAndSettle();
      final before = controller.refreshes;

      await tester.tap(find.text('第一章 行列式'));
      await tester.pumpAndSettle();

      // 题目自动取 + 作答框（**可编辑**：这是提交功能的基础）+ 两个按钮
      expect(find.text('题目按需读取'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget, reason: '每题一个作答框');
      expect(find.byKey(const Key('chaoxingSaveDraftButton')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingSubmitWorkButton')), findsOneWidget);
      // ⚠ 红线：只是打开页面，**一次写请求都不许发**
      expect(submit.calls, 0);

      // 自动取数**不算「刷新」**：不能因此触发整页重取（一次 ~24 个请求）
      expect(controller.refreshes, before, reason: '看题目不该触发整页刷新');
      expect(controller.noticeRefreshes, 0);
      expect(controller.clears, 0);
    });

    testWidgets('已完成 / 待批阅：给状态条，也仍可改答案（提交区在题目下方）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(_snapshot());
      final submit = _FakeSubmit();
      await tester.pumpWidget(
        _app(const ChaoxingWorksScreen(), controller, submit: submit),
      );
      await tester.pumpAndSettle();

      // 已完成（w2）
      await tester.tap(find.text('第二章 矩阵'));
      await tester.pumpAndSettle();
      expect(find.text('这门作业已完成'), findsOneWidget);
      expect(find.textContaining('未返回已有作答'), findsOneWidget);
      expect(find.byKey(const Key('chaoxingSubmitWorkButton')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 待批阅（w3）
      await tester.tap(find.text('第三章 向量组'));
      await tester.pumpAndSettle();
      expect(find.text('这门作业已提交'), findsOneWidget);
      // 全程没点按钮 → 没发过写请求
      expect(submit.calls, 0);
    });

    test('源码守卫（**新红线**）：写接口只允许两个端点，且只许在提交 domain 里出现', () {
      final dir = Directory('lib/features/chaoxing');
      final files = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      // ⚠ 只扫**代码**：注释里允许点名「我们探索过但**不调用**」的写接口
      // （`chaoxing_endpoints.dart` 就靠注释记着这些，删掉反而丢证据）。
      String codeOf(File f) {
        var text = f.readAsStringSync();
        text = text.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ''); // 块注释
        text = text.replaceAll(RegExp(r'//[^\n]*'), ''); // 行注释 / 文档注释
        return text;
      }

      // ① 只有 `domain/chaoxing_work_submit.dart` 允许出现这两个端点字面量
      const endpoints = [
        'addStudentWorkNew',
        'addStudentWorkNewWeb',
      ];
      for (final f in files) {
        if (f.path.replaceAll('\\', '/').endsWith('domain/chaoxing_work_submit.dart')) {
          continue;
        }
        final text = codeOf(f);
        for (final e in endpoints) {
          expect(
            text.contains(e),
            isFalse,
            reason: '${f.path} 的代码里出现了写端点 $e —— 只许在 domain/chaoxing_work_submit.dart',
          );
        }
      }

      // ② 其余写接口符号：**代码里**全模块一律禁止
      for (final f in files) {
        final text = codeOf(f);
        for (final forbidden in [
          'submitValidate',
          'removeworkreddot',
          'batchDeleteTopics',
          'deleteTopic',
          'addTopicPraise',
          'cancelTopicPraise',
          'uploadEnc',
          'poppptSign',
          'stuSignajax',
        ]) {
          expect(
            text.contains(forbidden),
            isFalse,
            reason: '${f.path} 的代码里出现了写接口符号 $forbidden —— 本模块只允许作业提交两个端点',
          );
        }
      }

      // ③ 界面层：不许自己发请求（只能走 provider），且提交**必须**经过确认
      final screenFile = File(
        'lib/features/chaoxing/presentation/chaoxing_work_detail_screen.dart',
      );
      final screen = screenFile.readAsStringSync();
      final screenCode = codeOf(screenFile);
      for (final forbidden in [
        'chaoxing_mooc_remote_datasource',
        'chaoxing_http_client',
        'Dio',
        'HttpClient',
        '.post(',
        'addStudentWorkNew',
      ]) {
        expect(
          screenCode.contains(forbidden),
          isFalse,
          reason: '界面层不许直接发请求 / 拼端点：$forbidden',
        );
      }
      expect(screen.contains('_confirmSubmit'), isTrue, reason: '提交必须经过确认框');
      expect(
        screen.contains('chaoxingSubmitConfirm'),
        isTrue,
        reason: '确认按钮的 Key 要在（守卫按它点）',
      );
      expect(
        screen.contains('buildChaoxingWorkSubmitRequest'),
        isTrue,
        reason: '请求体只许用唯一的构建函数拼（别再手拼一遍）',
      );
      // ⚠ 「先确认后请求」的**代码次序**：`_doSubmit` 里 `_confirmSubmit` 必须在 submit 之前
      final doSubmit = screenCode.substring(
        screenCode.indexOf('Future<bool> _doSubmit('),
      );
      final confirmAt = doSubmit.indexOf('_confirmSubmit(');
      final submitAt = doSubmit.indexOf('.submit(');
      expect(confirmAt, greaterThanOrEqualTo(0));
      expect(submitAt, greaterThan(confirmAt), reason: '确认必须发生在发请求之前');
    });
  });

  group(
    '★ 未扫到的课如实说（用户 2026-09-20：「我明明有一项线性代数的作业，为什么提示没有作业」）',
    () {
      /// 一门课：作业清单**本轮没扫到**（分批轮转的窗口外 / 撞风控后收手）。
      ChaoxingSnapshot pendingOnly() => ChaoxingSnapshot(
        courses: const [_course],
        pendingCourseKeys: const ['100000002/200000002'],
        fetchedAt: DateTime(2026, 9, 20, 0, 30),
      );

      testWidgets('全部课程页：未扫到写「本轮未扫到」，不写「这门课没有作业记录」', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1000, 1600);
        addTearDown(tester.view.reset);

        final controller = _FakeController(pendingOnly());
        await tester.pumpWidget(_app(const ChaoxingCoursesScreen(), controller));
        await tester.pumpAndSettle();

        expect(find.text('暂无已获取的作业记录'), findsOneWidget,
          reason: '未扫到时不能把旧快照中的零条说成确认没有');
        expect(find.textContaining('本轮未扫到'), findsOneWidget);

        await tester.tap(find.byKey(ValueKey('chaoxingCourseWorksToggle:${_course.key}')));
        await tester.pumpAndSettle();
        expect(find.text('这门课没有作业记录'), findsNothing, reason: '「没扫到」≠「没作业」');
        expect(find.textContaining('本轮未扫到'), findsNWidgets(2), reason: '课程行副标题 + 作业预览');
      });

      testWidgets('主页「待做作业」空态：有未扫到的课就得标注可能有遗漏', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1000, 2400);
        addTearDown(tester.view.reset);

        final controller = _FakeController(pendingOnly());
        await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
        await tester.pumpAndSettle();

        expect(find.textContaining('目前没有进行中的签到或待做作业'), findsOneWidget);
        expect(find.textContaining('另有 1 门课本轮还没跑到'), findsOneWidget);
      });
    },
  );

  group('★ 签到记录（用户 2026-10-09：「我希望还能接入学习通里的签到记录」）', () {
    /// 三条签到：一条**进行中**（未查状态）、一条已签、一条缺勤。
    ///
    /// ⚠ 时间用**相对 now**：页面读的是真实时钟（`_now = DateTime.now()`）。
    ChaoxingSnapshot signSnapshot({List<String> failedSignCourses = const []}) {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      return ChaoxingSnapshot(
        courses: const [_course],
        signs: [
          ChaoxingSign(
            activeId: '6000000000001',
            courseId: _course.courseId,
            classId: '200000002',
            courseName: _course.name,
            typeName: '二维码签到',
            startAt: now.subtract(const Duration(minutes: 5)),
            endAt: now.add(const Duration(minutes: 55)),
            attendCount: 12,
          ),
          ChaoxingSign(
            activeId: '6000000000003',
            courseId: _course.courseId,
            classId: '200000002',
            courseName: _course.name,
            typeName: '手势签到',
            startAt: yesterday,
            endAt: yesterday.add(const Duration(minutes: 13)),
            attendCount: 64,
            status: ChaoxingSignStatus.signed,
            signedAt: yesterday.add(const Duration(seconds: 25)),
            statusLoaded: true,
          ),
          ChaoxingSign(
            activeId: '6000000000004',
            courseId: _course.courseId,
            classId: '200000002',
            courseName: _course.name,
            typeName: '位置签到',
            startAt: yesterday.subtract(const Duration(days: 2)),
            endAt: yesterday.subtract(const Duration(days: 2)),
            attendCount: 60,
            status: ChaoxingSignStatus.absent,
            statusLoaded: true,
          ),
        ],
        failedSignCourseKeys: failedSignCourses,
        fetchedAt: now,
      );
    }

    testWidgets('主页区块：进行中排最前、状态未知写「状态未知」而不是「未签」', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(signSnapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('现在要处理'), findsOneWidget);
      expect(find.text('二维码签到'), findsOneWidget);
      expect(find.text('进行中'), findsWidgets, reason: '当前活动优先并标注进行中');
      expect(find.text('状态未知'), findsOneWidget,
        reason: '清单接口不给我的状态 —— 说「未签」就是骗人');
      expect(find.text('手势签到'), findsNothing,
        reason: '已签历史折叠收纳，不挤占当前待办');

      // 签到快捷指标只代表进行中的场次，记录归属各门课程。
      expect(find.byKey(const Key('chaoxingSignCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingOpenSignCount')), findsOneWidget);
      expect(find.byKey(const Key('chaoxingAbsentSignCount')), findsOneWidget);
    });

    testWidgets('主页区块空态：签到没取到的课要如实说', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(
        signSnapshot(failedSignCourses: const ['100000002/200000002'])
            .copyWith(signs: const []),
      );
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('课程').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('chaoxingCourseOpen:${_course.key}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('签到').first);
      await tester.pumpAndSettle();
      expect(find.text('本课签到记录未更新'), findsOneWidget);
      expect(find.textContaining('签到清单本轮没取到'), findsOneWidget);
    });

    testWidgets('点开一条：弹窗给「查询我的状态」，点了就查（1 请求）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(signSnapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('二维码签到'));
      await tester.pumpAndSettle();

      expect(_inDialog('我的状态'), findsOneWidget);
      expect(_inDialog('状态未知'), findsWidgets);
      final load = find.byKey(const Key('chaoxingSignLoadStatus'));
      expect(load, findsOneWidget, reason: '状态未知时才给这颗按钮');

      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(controller.signDetailCalls, 1, reason: '按需查询 = 1 个请求');
    });

    testWidgets('已查过的条目：详情直接给状态 + 签到时刻，不再给查询按钮', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(signSnapshot());
      await tester.pumpWidget(_app(const ChaoxingScreen(), controller));
      await tester.pumpAndSettle();
      await tester.tap(find.text('课程').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('chaoxingCourseOpen:${_course.key}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('签到').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('手势签到'));
      await tester.pumpAndSettle();

      expect(_inDialog('已签'), findsWidgets);
      expect(_inDialog('签到时间'), findsOneWidget);
      expect(find.byKey(const Key('chaoxingSignLoadStatus')), findsNothing);
    });

    testWidgets('「全部签到」页：按课程分组 + 两个手动按钮（都先确认再跑）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(signSnapshot());
      await tester.pumpWidget(_app(const ChaoxingSignsScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.text('签到记录'), findsOneWidget, reason: '签到分类主标题');
      expect(find.text('261学期 线性代数(工)'), findsOneWidget, reason: '按课程分组');
      expect(find.textContaining('2 次签到'), findsOneWidget,
        reason: '按课程分组后仍显示本课签到总数与状态汇总');

      // 高成本批量补全藏在显式展开的二级操作区。
      await tester.ensureVisible(find.byKey(const Key('chaoxingSignBulkActions')));
      final bulkToggle = find.descendant(
        of: find.byKey(const Key('chaoxingSignBulkActions')),
        matching: find.byIcon(Icons.expand_more),
      );
      await tester.tap(bulkToggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chaoxingSignFillStatus')), findsOneWidget);
      await tester.tap(find.byKey(const Key('chaoxingSignFillStatus')));
      await tester.pumpAndSettle();
      expect(find.text('补全全部签到状态？'), findsOneWidget);
      expect(find.textContaining('当下学期和学期未知的课程'), findsOneWidget);
      expect(controller.signFullCalls, 0);
      await tester.tap(find.byKey(const Key('chaoxingSignFullUpdateConfirm')));
      await tester.pumpAndSettle();
      expect(controller.signFullCalls, 1);
      expect(controller.signFullAllCourses, isFalse, reason: '默认只本学期');

      // 「含往期课程一起更新」→ allCourses = true
      await tester.tap(find.byKey(const Key('chaoxingSignFullUpdate')));
      await tester.pumpAndSettle();
      expect(find.text('含往期课程更新？'), findsOneWidget);
      expect(find.textContaining('全部课程（含往期学期）'), findsOneWidget);
      expect(controller.signFullCalls, 1);
      await tester.tap(find.byKey(const Key('chaoxingSignFullUpdateConfirm')));
      await tester.pumpAndSettle();
      expect(controller.signFullCalls, 2);
      expect(controller.signFullAllCourses, isTrue);
    });

    testWidgets('「全部签到」页：没取到的课要标出来（不静默）', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2600);
      addTearDown(tester.view.reset);

      final controller = _FakeController(
        signSnapshot(failedSignCourses: const ['100000002/200000002']),
      );
      await tester.pumpWidget(_app(const ChaoxingSignsScreen(), controller));
      await tester.pumpAndSettle();

      expect(find.textContaining('签到清单本轮没取到'), findsOneWidget);
    });
  });
}
