/// 学习通取数编排 —— 会话管理 + 并发扫描 + 缓存。
///
/// 四件事收在这一处：
/// 1. **会话**：首次用到才换票（`TGC → CAS → 超星网关 → 学习空间`），
///    真失效时**只重换一次**再重试（口径同 `libsp_remote_adapter` / §12.2）；
/// 2. **并发**：34 门课 × 2 请求串行要 20 秒以上，这里开 [concurrency]（默认 4）
///    条流水线，并**逐课容错**（某课失败只记进 `failedCourseKeys`，不拖垮整次刷新）；
/// 3. **缓存**：课程清单失败不落盘；逐课失败沿用旧数据后照常落盘（按账号隔离）；
/// 4. **风控**：命中验证码页（见 `ChaoxingHttpClient.ensureUsable`）→ 立刻收手、
///    保留已取得与上次数据、冷却 [challengeCooldown]，期间不自动重试。
///
/// ⚠ 成本控制的第一手段是**缩小范围**（[currentTermCode]：只扫当下学期，
/// 35 门 → 12 门 = 24 个请求），不是分批轮转 —— 作业是学习通里唯一没有统一接口的
/// 数据，逐课 2 请求，全扫必然撞预算。详见 `domain/chaoxing_scan.dart`。
library;

import 'package:dartz/dartz.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';

import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_limits.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_session_coordinator.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_refresh_coordinator.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_progress.dart';

export 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_blocks.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_scan.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_space.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// 取票端口 —— `AuthRepository.getServiceRedirectUrl` 的形状。
///
/// 只取这一个方法而不是整个 `AuthRepository`：仓库要的只是「给我一张带 ticket 的
/// 回调地址」，用函数接缝后单测可以直接喂假票据（`libsp` 那边传整个 repository，
/// 于是它的适配器只能靠真网络验证）。
typedef ChaoxingTicketFetcher =
    Future<Either<Failure, String>> Function(String casLoginUrl);

typedef ChaoxingSignRefreshResult = ({
  ChaoxingSnapshot snapshot,
  List<String> updatedCourseKeys,
  List<String> failedCourseKeys,
  List<String> pendingCourseKeys,
  bool throttled,
});

/// 学习通仓库。
class ChaoxingRepository {
  ChaoxingRepository({
    required ChaoxingAuthRemoteDataSource auth,
    required ChaoxingMoocRemoteDataSource mooc,
    required ChaoxingNoticeRemoteDataSource notice,
    required ChaoxingSignRemoteDataSource sign,
    required ChaoxingTicketFetcher fetchTicket,
    required this.store,
    this.concurrency = 4,
    this.scanWindow = maxCoursesPerScan,
    this.currentTermCode = '',
    List<String>? trace,
    DateTime Function()? now,
  }) : _mooc = mooc,
       _notice = notice,
       _sign = sign,
       _now = now ?? DateTime.now {
    _sessions = ChaoxingSessionCoordinator(
      auth: auth,
      fetchTicket: fetchTicket,
      trace: trace,
    );
  }

  /// 命中风控后的冷却时长。
  ///
  /// 实测（2026-09-19）：突发触发风控后，**每 1 秒探测一次的 60 次全中** —— 窗口至少
  /// 60 秒，且探测本身可能延长它。所以冷却取一倍余量，且期间**一个请求都不发**
  /// （重打既拿不到数据、又让窗口更久）。
  static const Duration challengeCooldown = chaoxingChallengeCooldown;

  /// 每轮最多扫几门课的作业（**扫描窗口**）。
  ///
  /// 实测（2026-09-19）：风控的触发量是**累计请求数**而不是速率 —— 2 请求/秒
  /// 匀速扫 35 门课，仍然在第 31 门（≈62 个请求）开始整段返回验证码页；
  /// 首版并发 4 更快，同样在末尾 6 门撞上。一次全扫 = 35 × 2 = 70 个请求 > 预算，
  /// **必然撞墙**。
  ///
  /// 2026-09-20 起真正的解法是**缩小范围**（见 [currentTermCode] 与
  /// `chaoxing_scan.dart`）而不是分批：只扫当下学期（实测 12 门 = 24 个请求）时
  /// 这一个窗口**装得下全部目标**，于是游标原地不动 → 每轮都扫同一批全量，
  /// 用户点一次刷新就是完整的。窗口本身留作极端情况（一学期选了 > 20 门课）的
  /// 兜底：那时才恢复「轮转 + 如实标注未扫到」。
  ///
  /// ⚠ 数值定义在 `data/chaoxing_limits.dart`（**纯 Dart**：`tool/chaoxing_smoke.dart`
  /// 也要用它，而那个脚本不能 import 本文件 —— 本文件依赖 `flutter/foundation`）。
  static const int maxCoursesPerScan = chaoxingMaxCoursesPerScan;

  late final ChaoxingSessionCoordinator _sessions;
  late final ChaoxingRefreshCoordinator _refreshCoordinator =
      ChaoxingRefreshCoordinator(
        readWorks: _worksOfCourse,
        readSigns: _signsOfCourse,
        concurrency: concurrency,
        scanWindow: scanWindow,
        currentTermCode: currentTermCode,
      );
  final ChaoxingMoocRemoteDataSource _mooc;
  final ChaoxingNoticeRemoteDataSource _notice;
  final ChaoxingSignRemoteDataSource _sign;
  /// 快照缓存（按账号隔离）。
  final ChaoxingStore store;

  /// 作业扫描的并发流水线条数（1 = 完全串行，测试用）。
  final int concurrency;

  /// 每轮扫描的课程数上限（≤ 0 或 ≥ 课程数 = 不分批，全扫）。
  final int scanWindow;

  /// 当下学期的**学期码**（`261`；见 `school_term.dart` 的 `schoolTermCode`）。
  ///
  /// 非空时**只扫当下学期**（+ 学期前缀认不出的课），其余课沿用缓存、记进
  /// `skippedCourseKeys`。空串 = 不筛（旧行为：全课程按窗口轮转）。
  /// 口径与理由见 `domain/chaoxing_scan.dart`。
  final String currentTermCode;

  final DateTime Function() _now;

  /// 最近一次命中风控的时刻（`null` = 没命中过）。
  DateTime? _challengedAt;

  /// 冷却剩余时长；`null` = 不在冷却期。
  Duration? get challengeCooldownLeft {
    final since = _challengedAt;
    if (since == null) return null;
    final left = challengeCooldown - _now().difference(since);
    return left > Duration.zero ? left : null;
  }

  /// 读缓存（首次进页面先显示这个）。
  Future<ChaoxingSnapshot?> cached() => store.load();

  /// 会话是否已在内存里（界面「会话」状态行用）。
  bool get hasSession => _sessions.hasSession;

  /// Ensure the in-memory Chaoxing session exists and expose only its verified
  /// platform-domain passport cookies for the embedded learning-space browser.
  /// Credentials remain in memory and are never written to the snapshot store.
  Future<List<WebSessionCookie>> learningSpaceBrowserCookies() async {
    final session = await _sessions.getSession();
    final cookies = session.learningSpaceBrowserCookies;
    if (!session.isAlive || cookies.isEmpty) {
      throw ChaoxingSessionException('未取得可用于内嵌学习通的会话 Cookie');
    }
    return cookies;
  }

  /// Reads the menu captured by the same session used to open the GUI WebView.
  Future<ChaoxingSpace> learningSpace() async {
    final session = await _sessions.getSession();
    final space = session.space;
    if (!session.isAlive || space == null) {
      throw ChaoxingPageException('未取得可用的学习空间菜单');
    }
    return space;
  }

  /// Read the inbox and its red-dot status without opening the WebView or
  /// changing read state. Both requests use the same account session.
  Future<({List<ChaoxingNotice> notices, bool? hasNew})> learningSpaceInbox() =>
      _readWithChallengeAccounting((session) async {
        final notices = await _notice.list(session);
        final hasNew = await _notice.hasNew(session);
        return (notices: notices, hasNew: hasNew);
      });

  /// The inbox response already contains the detail. Do not visit a page
  /// that can mark the notice read, or query the unrelated badge endpoint.
  Future<ChaoxingNotice> learningSpaceNotice(String id) =>
      _readWithChallengeAccounting((session) async {
        final notices = await _notice.list(session);
        final matches = notices.where((notice) => notice.id == id).take(2).toList();
        if (matches.length != 1) {
          throw ChaoxingPageException('当前收件箱列表中没有唯一匹配的通知');
        }
        return matches.single;
      });

  /// Read the current course list without scanning homework or updating the snapshot.
  Future<List<ChaoxingCourse>> learningSpaceCourses() =>
      _readWithChallengeAccounting(_mooc.courses);

  /// Resolve a teaching class only from the current account's live course list.
  Future<ChaoxingCourse> learningSpaceCourse(String key) async {
    final courses = await learningSpaceCourses();
    final matches = courses.where((course) => course.key == key).take(2).toList();
    if (matches.length != 1) {
      throw ChaoxingPageException('当前课程清单没有唯一匹配的教学班');
    }
    return matches.single;
  }

  /// Filter the current inbox page after resolving a course for this account.
  /// This does not visit a notice page or read/update badges or snapshots.
  Future<({ChaoxingCourse course, List<ChaoxingNotice> notices, int pageNoticeCount})>
  learningSpaceCourseNotices(String key) async {
    final course = await learningSpaceCourse(key);
    final page = await _readWithChallengeAccounting(_notice.list);
    return (
      course: course,
      notices: chaoxingNoticesOfCourse(page, course),
      pageNoticeCount: page.length,
    );
  }

  /// Read sign statistics without merging them into the local snapshot.
  Future<({ChaoxingCourse course, List<ChaoxingSign> signs})>
  learningSpaceCourseSigns(String key) async {
    if (challengeCooldownLeft != null) {
      throw ChaoxingChallengedException('学习通仍在安全验证冷却期');
    }
    final course = await learningSpaceCourse(key);
    final signs = await _signsOfCourse(course);
    return (course: course, signs: signs);
  }

  /// Resolve the activity in the selected live class before reading its detail.
  Future<ChaoxingSign> learningSpaceSign(String courseKey, String signKey) async {
    final result = await learningSpaceCourseSigns(courseKey);
    final matches = result.signs.where((sign) =>
      sign.classId == result.course.classId && sign.key == signKey,
    ).take(2).toList();
    if (matches.length != 1) {
      throw ChaoxingPageException('指定教学班中没有唯一匹配的签到活动');
    }
    return _signDetail(matches.single);
  }

  /// Read just the requested teaching class's work list, without saving a snapshot.
  Future<({ChaoxingCourse course, List<ChaoxingWork> works})>
  learningSpaceCourseWorks(String key) async {
    if (challengeCooldownLeft != null) {
      throw ChaoxingChallengedException('学习通仍在安全验证冷却期');
    }
    final course = await learningSpaceCourse(key);
    final works = await _readWithChallengeAccounting(
      (session) => _mooc.worksOf(session, course),
    );
    return (course: course, works: works);
  }

  /// Resolve the assignment inside the explicitly chosen live teaching class.
  Future<({ChaoxingCourse course, ChaoxingWork work})> learningSpaceWork(
    String courseKey, String workKey,
  ) async {
    final result = await learningSpaceCourseWorks(courseKey);
    final matches = result.works.where((work) =>
      work.courseId == result.course.courseId && work.key == workKey,
    ).take(2).toList();
    if (matches.length != 1) {
      throw ChaoxingPageException('指定教学班中没有唯一匹配的作业');
    }
    return (course: result.course, work: matches.single);
  }

  /// 丢弃内存会话（退出登录 / 手动「重新登录」时调）。
  void invalidateSession() => _sessions.invalidate();

  /// 全量取数：课程 + 一批课程的作业 + 通知，写完缓存返回。
  ///
  /// [previous] 非空时：**本轮没扫到 / 扫描失败的课一律沿用它的旧作业**
  /// （分批轮转与风控收手都靠这一条兜底，见 [ChaoxingRefreshCoordinator]）。
  /// [onProgress] 每完成一门课回调一次（界面显示进度用）。
  /// [force] = true 时忽略风控冷却（**手动下拉 / 点刷新**用：用户明确要求就让他试；
  /// 自动刷新不传，免得在风控窗口里反复撞墙）。
  ///
  /// ⚠ **不落盘口径**：课程清单拿不到 → 整次抛错、**不落盘**；作业批次里个别课失败
  /// 或撞风控 → **照常落盘**（因为那些课的数据是从上一份快照里原样搬过来的，
  /// 落盘不会让任何数据变少）。首版是无条件 `store.save`，于是被风控截断的那一次
  /// 会**把好缓存覆盖成缺作业的版本** —— 用户退出重进也回不来（「刷新会刷新没」）。
  Future<ChaoxingSnapshot> refresh({
    ChaoxingSnapshot? previous,
    void Function(ChaoxingProgress progress)? onProgress,
    bool force = false,
  }) async {
    final cooling = challengeCooldownLeft;
    if (!force && cooling != null) {
      throw ChaoxingChallengedException(
        '学习通还在安全验证冷却期（约 ${cooling.inSeconds} 秒后可再自动重试）——'
        '已保留上次数据',
      );
    }
    try {
      return await _fetchSnapshot(previous: previous, onProgress: onProgress);
    } on ChaoxingChallengedException {
      // **所有**风控出口都在这里记账（课程清单命中 / 作业扫描命中 / force 重撞）
      // —— 冷却窗口统一从最后一次命中算起。放在 pre-check 之外，免得每次被冷却
      // 挡回来都把窗口往后推（那样会自动刷新永远解不开）。
      _challengedAt = _now();
      rethrow;
    }
  }

  /// 真正的一次取数（风控记账由 [refresh] 统一包）。
  Future<ChaoxingSnapshot> _fetchSnapshot({
    ChaoxingSnapshot? previous,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async {
    onProgress?.call(
      const ChaoxingProgress(phase: ChaoxingPhase.session, done: 0, total: 1),
    );
    await _sessions.getSession();
    onProgress?.call(
      const ChaoxingProgress(phase: ChaoxingPhase.courses, done: 0, total: 1),
    );
    // 课程清单失败（含「一门课都没有」与风控页）→ 整次抛错，界面保留上次数据。
    final courses = await _sessions.run(_mooc.courses);
    onProgress?.call(
      const ChaoxingProgress(phase: ChaoxingPhase.courses, done: 1, total: 1),
    );

    // 通知可以立刻起（1 个请求），作业扫描慢慢跑。
    final noticesFuture = _fetchNotices();

    final works = await _refreshCoordinator.scan(courses, previous: previous, onProgress: onProgress);
    final notices = await noticesFuture;

    // 本轮撞了风控 → 记账进冷却（**即使这一次没抛错**：数据是齐的，但接下来
    // 一段时间不该再打，否则自动刷新会在验证码窗口里反复撞墙）。
    if (works.challenged) _challengedAt = _now();

    onProgress?.call(
      const ChaoxingProgress(phase: ChaoxingPhase.done, done: 1, total: 1),
    );

    final snapshot = ChaoxingSnapshot(
      courses: courses,
      works: works.works,
      signs: works.signs,
      // 通知没取到**不是「没有通知」**：沿用上一次的列表，只把可用性降级。
      notices: notices ?? previous?.notices ?? const <ChaoxingNotice>[],
      fetchedAt: _now(),
      failedCourseKeys: works.failedCourseKeys,
      failedSignCourseKeys: works.failedSignCourseKeys,
      confirmedSignCourseKeys: works.confirmedSignCourseKeys,
      pendingCourseKeys: works.pendingCourseKeys,
      skippedCourseKeys: works.skippedCourseKeys,
      throttled: works.challenged,
      noticesAvailable: notices != null,
    );
    await store.save(snapshot);
    return snapshot;
  }

  /// 只取通知（页面里「通知」段单独下拉刷新时用；成本 = 1 个请求）。
  ///
  /// 拿不到通知时返回 null（调用方保留旧列表）。
  Future<List<ChaoxingNotice>?> fetchNoticesOnly() => _fetchNotices();

  Future<List<ChaoxingWork>> _worksOfCourse(ChaoxingCourse course) =>
      _sessions.run((session) => _mooc.worksOf(session, course));

  /// 一门课的签到记录与个人状态（统计接口1个请求）；失效重换口径同作业读取。
  Future<List<ChaoxingSign>> _signsOfCourse(ChaoxingCourse course) async {
    final signs = await _readWithChallengeAccounting(
      (session) => _sign.signsOf(session, course),
    );
    return [for (final sign in signs) if (sign.belongsToCourse(course)) sign];
  }

  /// 一条签到活动的**我的状态**（1 个请求，按需调用）。
  Future<ChaoxingSign> _signDetail(ChaoxingSign sign) =>
      _readWithChallengeAccounting((session) => _sign.detailOf(session, sign));

  /// **提交 / 暂存作业**（2026-10-17 起本模块**唯一**的写操作）。
  ///
  /// ⚠ **不自动重试**：会话过期也只丢弃旧会话并返回错误；用户可重新确认后再试。
  /// 写操作的响应不确定时不能重放，否则可能重复提交。
  /// ⚠ 调用方必须已经过**用户确认**（界面守卫钉着：未确认不许调到这里）。
  Future<ChaoxingWorkSubmitResult> submitWork({
    required ChaoxingWorkSubmitRequest request,
    required String referer,
    void Function()? beforeSend,
  }) async {
    try {
      return await _sessions.runOnce(
        (session) => _mooc.submitWork(
          session,
          request: request,
          referer: referer,
          beforeSend: beforeSend,
        ),
      );
    } on ChaoxingChallengedException {
      _challengedAt = _now();
      rethrow;
    }
  }

  /// **按需**取一门课的**学习记录**（用户打开课程页的「学习记录」分类才走这条；2026-10-17 加）。
  ///
  /// 成本 = **1~2 个请求**（`stat2-ans` 的 `/study-data/index`；缺 `stuenc` 时先取一次章节页）。
  /// 不进刷新链；只读。
  Future<ChaoxingCourseStudy> courseStudy(ChaoxingCourse course) =>
      _readWithChallengeAccounting(
        (session) => _mooc.courseStudy(session, course),
      );

  /// **按需**取一门课的**资料清单**（用户打开课程页的「资料」分类才走这条；2026-10-17 加）。
  ///
  /// 成本 = **1 个请求**（`/mooc2-ans/coursedata/stu-datalist`，HTML）。不进刷新链；只读。
  Future<ChaoxingCourseMaterial> courseMaterial(
    ChaoxingCourse course, {
    ChaoxingCourseMaterial? current,
    ChaoxingMaterialRow? folder,
  }) => _readWithChallengeAccounting(
    (session) => _mooc.courseMaterial(session, course,
      current: current, folder: folder),
  );

  Future<ChaoxingAttachmentFile> downloadCourseMaterial(
    ChaoxingCourse course, {
    required ChaoxingCourseMaterial material,
    required ChaoxingMaterialRow row,
  }) => _readWithChallengeAccounting((session) => _mooc.downloadCourseMaterial(
    session, course: course, material: material, row: row));

  /// Read one complete teaching-slide page using the current Chaoxing session.
  Future<ChaoxingAttachmentFile> downloadTeachingMaterialPage({
    required String url,
    required String referer,
    required int pageNumber,
  }) => _readWithChallengeAccounting((session) =>
      _mooc.downloadTeachingMaterialPage(
        session,
        url: url,
        referer: referer,
        pageNumber: pageNumber,
      ));

  /// **按需**取一门课的**章节与任务点进度**（用户点开课程页才走这条；2026-10-17 加）。
  ///
  /// 成本 = **1 个请求**（`/mooc2-ans/mycourse/studentcourse`，HTML）。
  /// ⚠ 不进刷新链；⚠ 学习通这一页**一次只返回一章**（界面如实写）。
  Future<ChaoxingCourseProgress> courseProgress(ChaoxingCourse course) =>
      _readWithChallengeAccounting(
        (session) => _mooc.courseProgress(session, course),
      );

  /// **按需**看一份作业的**题目**（用户点「查看题目」才走这条；2026-10-17 加）。
  ///
  /// 成本 = **2~4 个请求**：`/work/isExpire` + `/work/doHomeWorkNew`；冷启动还要取课程
  /// 入口和作业列表页，以获得做题页模板专用签名（不能复用课程入口签名）。
  ///
  /// ⚠ **不进刷新链** —— 一次全扫已经 ~24 个请求，逐份 +1 必然撞 ≈60/窗口 的风控。
  /// ⚠ 门控（章节任务点没达标）**不抛**：仓库返回空卷，界面照学习通原话说明原因。
  Future<ChaoxingWorkPaper> workPaper(
    ChaoxingCourse course,
    ChaoxingWork work,
  ) => _readWithChallengeAccounting(
    (session) => _mooc.workPaper(session, course: course, work: work),
  );

  /// 按需下载通知内的普通附件（不写缓存/不改变通知已读状态）。
  Future<ChaoxingAttachmentFile> downloadNoticeAttachment(
    ChaoxingNotice notice,
    ChaoxingNoticeAttachment attachment,
  ) => _readWithChallengeAccounting(
    (session) => _notice.downloadAttachment(
      session,
      notice: notice,
      attachment: attachment,
    ),
  );

  /// 通知正文中的可读取图片地址；调用方不得把它作为机器可读输出。
  static Uri? noticeImageUri(ChaoxingNoticeImage image) =>
      ChaoxingNoticeRemoteDataSource.noticeImageUri(image.url);

  /// 按需读取当前通知正文中的一张图片，不改变已读状态。
  Future<ChaoxingAttachmentFile> downloadNoticeImage(
    ChaoxingNotice notice,
    ChaoxingNoticeImage image,
  ) async {
    final uri = noticeImageUri(image);
    if (uri == null || !chaoxingNoticeBlocks(notice.rtfContent).any((block) =>
        block is ChaoxingNoticeImage && noticeImageUri(block) == uri)) {
      throw ChaoxingPageException('通知正文中没有可下载的这张图片');
    }
    return _readWithChallengeAccounting((session) => _notice.downloadImage(session, uri));
  }

  /// 按需下载作业题页里的附件。
  Future<ChaoxingAttachmentFile> downloadWorkAttachment(
    ChaoxingWorkAttachment attachment, {
    required String referer,
  }) => _readWithChallengeAccounting(
    (session) => _mooc.downloadWorkAttachment(
      session,
      attachment: attachment,
      referer: referer,
    ),
  );

  Future<T> _readWithChallengeAccounting<T>(
    Future<T> Function(ChaoxingSession session) read,
  ) async {
    try {
      return await _sessions.run(read);
    } on ChaoxingChallengedException {
      _challengedAt = _now();
      rethrow;
    }
  }

  /// **按需**取一条签到活动的状态（用户点开某条时调），并把结果并进快照 + 落盘。
  ///
  /// 成本 = **1 个请求**；撞风控时记账并抛（界面提示冷却中）。
  Future<ChaoxingSnapshot> refreshSignDetail(
    ChaoxingSnapshot current,
    ChaoxingSign sign,
  ) async {
    final updated = await _signDetail(sign);
    final next = current.copyWith(signs: _replaceSign(current.signs, updated));
    await store.save(next);
    return next;
  }

  /// 按课程批量读取签到记录与个人状态，每门课一个统计接口请求。
  /// 显式course限定当前课程/班级；兼容旧全课程调用的学期选择。
  /// 未识别的个人状态继续未知，不在此处自动逐活动补查。
  Future<ChaoxingSnapshot> refreshSignsFull(
    ChaoxingSnapshot current, {
    bool allCourses = false,
    ChaoxingCourse? course,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async => (await refreshSignStatistics(
    current, allCourses: allCourses, course: course, onProgress: onProgress,
  )).snapshot;

  /// The snapshot retains cached data. The course lists describe only this run.
  Future<ChaoxingSignRefreshResult> refreshSignStatistics(
    ChaoxingSnapshot current, {
    bool allCourses = false,
    ChaoxingCourse? course,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async {
    // A course page always wins over the legacy allCourses flag. Never widen a
    // targeted request to another class of the same course.
    final pool = course != null ? [course] :
        ChaoxingSignRefreshScope.fromAllCourses(allCourses).targets(
          current.courses, currentTermCode: currentTermCode,
        );
    if (pool.isEmpty || challengeCooldownLeft != null) {
      final cooling = pool.isNotEmpty;
      return (
        snapshot: cooling ? current.copyWith(throttled: true) : current,
        updatedCourseKeys: const <String>[],
        failedCourseKeys: const <String>[],
        pendingCourseKeys: [for (final target in pool) target.key],
        throttled: cooling,
      );
    }
    var merged = current.signs;
    final failedSigns = <String>{};
    final okKeys = <String>{};
    var challenged = false;
    var attempted = 0;

    // ① 清单：逐课（串行 —— 与流水线并发相比，这里更在意「可预期地撞上冷却」）。
    for (var i = 0; i < pool.length; i++) {
      if (challenged) break;
      final course = pool[i];
      onProgress?.call(
        ChaoxingProgress(phase: ChaoxingPhase.signs, done: i, total: pool.length),
      );
      attempted++;
      try {
        final list = await _signsOfCourse(course);
        okKeys.add(course.key);
        merged = [
          for (final s in merged)
            if (!s.belongsToCourse(course)) s,
          ...list,
        ];
      } on ChaoxingChallengedException catch (e) {
        challenged = true;
        failedSigns.add(course.key);
        appLog('[chaoxing] 签到全量更新命中风控，已收手：$e');
      } catch (e) {
        failedSigns.add(course.key);
        appLog('[chaoxing] 课程 ${course.key} 签到清单失败：$e');
      }
    }

    if (challenged) _challengedAt = _now();
    final next = current.copyWith(
      signs: merged,
      // 没扫的课保留上一次的失败标记（否则界面会说「都成功」）。
      failedSignCourseKeys: [
        ...failedSigns,
        ...current.failedSignCourseKeys.where(
          (k) => !okKeys.contains(k) && !failedSigns.contains(k),
        ),
      ],
      confirmedSignCourseKeys: [
        ...okKeys,
        ...current.confirmedSignCourseKeys.where(
          (k) => !okKeys.contains(k) && !failedSigns.contains(k),
        ),
      ],
      throttled: challenged,
    );
    await store.save(next);
    onProgress?.call(ChaoxingProgress(
      phase: ChaoxingPhase.signs, done: attempted, total: pool.length,
    ));
    return (
      snapshot: next,
      updatedCourseKeys: okKeys.toList(),
      failedCourseKeys: failedSigns.toList(),
      pendingCourseKeys: [for (final target in pool.skip(attempted)) target.key],
      throttled: challenged,
    );
  }

  /// 用 [updated] 替换列表里同键的那条（键 = `courseId/activeId`）。
  static List<ChaoxingSign> _replaceSign(
    List<ChaoxingSign> signs,
    ChaoxingSign updated,
  ) => [
    for (final s in signs)
      if (s.key == updated.key && s.classId == updated.classId)
        updated else s,
  ];

  /// 通知：取不到返回 null（不抛 —— 通知挂了不该让整次刷新失败）。
  Future<List<ChaoxingNotice>?> _fetchNotices() async {
    try {
      return await _sessions.run(_notice.list);
    } on ChaoxingChallengedException catch (e) {
      // 通知这条命中了风控也要记账：否则自动刷新会在窗口里继续撞。
      _challengedAt = _now();
      appLog('[chaoxing] 通知命中风控：$e');
      return null;
    } catch (e) {
      appLog('[chaoxing] 通知取数失败：$e');
      return null;
    }
  }


}
