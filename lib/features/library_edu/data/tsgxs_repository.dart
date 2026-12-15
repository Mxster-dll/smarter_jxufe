import 'dart:async';

import 'package:smarter_jxufe/features/library_edu/data/tsgxs_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_repository.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_clue_sweep.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';

/// 入馆教育业务仓库:负责「带会话调用 + 会话失效自动刷新重试一次」。
class TsgxsRepository {
  final TsgxsAuthRepository _auth;
  final TsgxsApiRemoteDataSource _api;

  TsgxsRepository({
    required TsgxsAuthRepository auth,
    required TsgxsApiRemoteDataSource api,
  }) : _auth = auth,
       _api = api;

  /// 丢弃指定账号的旧平台会话，再走统一认证，不改应用当前账号。
  Future<void> renewSession(
    String account, {
    bool allowMfa = true,
    bool writeFailureTrace = true,
  }) async {
    await _auth.clearSessionCookie(account);
    final cookie = await _auth.refreshSessionCookie(
      account,
      allowMfa: allowMfa,
      writeFailureTrace: writeFailureTrace,
    );
    if (!TsgxsAuthRemoteDataSource.hasUid(cookie)) {
      throw TsgxsSessionExpiredException('未能建立入馆教育会话');
    }
  }

  Future<T> _withSession<T>(
    String account,
    Future<T> Function(String cookie) run, {
    Future<void> Function()? beforeDispatch,
    bool retrySession = true,
  }) async {
    final cookie = await _auth.getSessionCookie(account);
    if (beforeDispatch != null) {
      // 确认、检查点等只跑一次。请求已发出后不可换证重放有副作用的操作。
      await beforeDispatch();
      return run(cookie);
    }
    if (!retrySession) return run(cookie);
    try {
      return await run(cookie);
    } on TsgxsSessionExpiredException {
      // 会话失效(过期 / 被顶下线 / 服务器轮换)→ 重新走统一认证换取一次。
      final fresh = await _auth.refreshSessionCookie(account);
      return run(fresh);
    }
  }

  /// 首页章节与皮肤。
  Future<({List<String> chapterIds, String? themeId})> fetchHome(
    String account,
  ) => _withSession(account, (cookie) => _api.fetchHome(cookie));

  /// 章节地图。
  Future<TsgxsChapter> fetchChapter(
    String account, {
    required String chapterId,
    required String themeId,
  }) => _withSession(
    account,
    (cookie) =>
        _api.fetchChapter(cookie, chapterId: chapterId, themeId: themeId),
  );

  /// Read a chapter listed by the home page; keep not-yet-unlocked chapters
  /// visible as placeholders, but let network and authentication failures through.
  Future<TsgxsChapter> fetchChapterOrLocked(
    String account, {
    required String chapterId,
    required String themeId,
  }) async {
    try {
      return await fetchChapter(account, chapterId: chapterId, themeId: themeId);
    } on TsgxsAccessDeniedException {
      return TsgxsChapter.locked(chapterId);
    }
  }

  /// Reads only chapter maps and the current grade. The exam page is not a
  /// probe: even a GET there can create an attempt.
  Future<({int passed, int total})?> fetchPassProgress(String account) async {
    final home = await fetchHome(account);
    final theme = home.themeId ?? tsgxsDefaultThemeId;
    var unlocked = 0;
    var foundLocked = false;
    for (final id in home.chapterIds) {
      final chapter = await fetchChapterOrLocked(account, chapterId: id, themeId: theme);
      if (chapter.locked) {
        foundLocked = true;
      } else {
        // Only infer passes for the known per-chapter exam types. A chained
        // lesson can advance without an exam, and unknown types prove nothing.
        if (foundLocked || (chapter.examinations != 1 && chapter.examinations != 4)) {
          return null;
        }
        unlocked++;
      }
    }
    if (unlocked == 0) return null;
    final total = home.chapterIds.length;
    // Opening each successive chapter requires passing its predecessor.
    if (foundLocked) return (passed: unlocked - 1, total: total);
    // With no successor to check, only the current final grade confirms the
    // last chapter. No grade (including a changed page layout) is not a fail.
    final complete = await _withSession(account, _api.hasCurrentGrade);
    return complete ? (passed: total, total: total) : null;
  }

  /// 学习内容页。
  Future<TsgxsContent> fetchContent(
    String account, {
    required String nodeId,
    required String themeId,
    Future<void> Function()? beforeDispatch,
  }) => _withSession(
    account,
    (cookie) => _api.fetchContent(cookie, nodeId: nodeId, themeId: themeId),
    beforeDispatch: beforeDispatch,
  );

  /// **后门模式**:逐个「打开」本章线索内容页,诱导服务端把线索记为已学习。
  ///
  /// 实测(2026-09-11):服务端在 GET 内容页时即记账(无独立「标记已学」接口),
  /// 逐节点 GET 一遍后章节地图的 `isVisitAll` 会翻真,答题页随之放行。
  /// 每条线索之间停留 [dwell](默认 [tsgxsClueSweepDwell],2026-09-11 起 0.2 秒);拉完再复核
  /// [tsgxsClueSweepVerifyAttempts] 次(间隔 [tsgxsClueSweepVerifyGap]),把服务端是否真的放行如实返回。
  Future<TsgxsClueSweepResult> sweepClues(
    String account, {
    required String chapterId,
    required String themeId,
    Duration dwell = tsgxsClueSweepDwell,
    Future<void> Function()? onBeforeNodeFetch,
    FutureOr<void> Function(int done, int total, String nodeId)? onNodeFetched,
  }) async {
    final chapter = await fetchChapter(
      account,
      chapterId: chapterId,
      themeId: themeId,
    );
    return _sweepChapterClues(account, chapter, themeId: themeId, dwell: dwell,
      onBeforeNodeFetch: onBeforeNodeFetch, onNodeFetched: onNodeFetched);
  }

  /// A refusal alone does not say why the exam is blocked. Only repair clues
  /// when the listed, unlocked chapter map confirms an unfinished exam chapter.
  /// A successful result permits one further open, not another repair loop.
  Future<TsgxsClueSweepResult?> prepareExamReopenAfterRefusal(
    String account, {
    required String chapterId,
    required TsgxsExamPage refusal,
    required Future<void> Function() onBeforeNodeFetch,
    FutureOr<void> Function(int done, int total, String nodeId)? onNodeFetched,
  }) async {
    if (!refusal.blocked || refusal.passed || refusal.session != null) return null;
    final home = await fetchHome(account);
    if (!home.chapterIds.any((id) => id.toLowerCase() == chapterId.toLowerCase())) {
      return null;
    }
    final themeId = home.themeId ?? tsgxsDefaultThemeId;
    final chapter = await fetchChapterOrLocked(account, chapterId: chapterId, themeId: themeId);
    if (chapter.locked || chapter.isVisitAll || chapter.nodes.isEmpty ||
        (chapter.examinations != 1 && chapter.examinations != 4)) {
      return null;
    }
    return _sweepChapterClues(account, chapter, themeId: themeId,
      dwell: tsgxsClueSweepDwell, requireExamEligibility: true,
      onBeforeNodeFetch: onBeforeNodeFetch, onNodeFetched: onNodeFetched);
  }

  Future<TsgxsClueSweepResult> _sweepChapterClues(
    String account, TsgxsChapter chapter, {
    required String themeId,
    required Duration dwell,
    bool requireExamEligibility = false,
    Future<void> Function()? onBeforeNodeFetch,
    FutureOr<void> Function(int done, int total, String nodeId)? onNodeFetched,
  }) async {
    final total = chapter.nodes.length;
    if (chapter.isVisitAll) {
      return TsgxsClueSweepResult(
        total: total,
        fetched: 0,
        alreadyLearned: true,
        verified: true,
        verifyAttempts: 0,
      );
    }
    var fetched = 0;
    for (var i = 0; i < chapter.nodes.length; i++) {
      final node = chapter.nodes[i];
      await fetchContent(
        account,
        nodeId: node.id,
        themeId: themeId,
        beforeDispatch: onBeforeNodeFetch,
      );
      fetched++;
      await onNodeFetched?.call(fetched, total, node.id);
      if (i < chapter.nodes.length - 1) {
        await Future<void>.delayed(dwell);
      }
    }
    var attempts = 0;
    var verified = false;
    while (attempts < tsgxsClueSweepVerifyAttempts) {
      attempts++;
      await Future<void>.delayed(tsgxsClueSweepVerifyGap);
      final updated = await fetchChapter(
        account,
        chapterId: chapter.id,
        themeId: themeId,
      );
      if (requireExamEligibility ? updated.canStartExam : updated.isVisitAll) {
        verified = true;
        break;
      }
    }
    return TsgxsClueSweepResult(
      total: total,
      fetched: fetched,
      alreadyLearned: false,
      verified: verified,
      verifyAttempts: attempts,
    );
  }

  /// 我的成绩。
  Future<TsgxsGradeReport> fetchGrades(String account) =>
      _withSession(account, (cookie) => _api.fetchGrades(cookie));

  /// 排行榜。
  Future<TsgxsRanking> fetchRanking(String account) =>
      _withSession(account, (cookie) => _api.fetchRanking(cookie));

  /// 个人资料。
  Future<TsgxsProfile> fetchProfile(String account) =>
      _withSession(account, (cookie) => _api.fetchProfile(cookie));

  /// 章节考试状态。
  Future<TsgxsExamStatus> fetchExamStatus(
    String account, {
    required String chapterId,
    Future<void> Function()? beforeDispatch,
  }) => _withSession(
    account,
    (cookie) => _api.fetchExamStatus(cookie, chapterId: chapterId),
    beforeDispatch: beforeDispatch,
  );

  // ---------------- 闯关答题 ----------------

  /// 打开答题页(取本次考试的题目清单)。
  Future<TsgxsExamPage> fetchExamPage(
    String account, {
    required String chapterId,
    Future<void> Function()? beforeDispatch,
  }) => _withSession(
    account,
    (cookie) => _api.fetchExamPage(cookie, chapterId: chapterId),
    beforeDispatch: beforeDispatch,
  );

  /// 取一道题。
  Future<TsgxsQuestion> fetchExamQuestion(
    String account, {
    required String questionId,
    String? examPageUrl,
    bool retrySession = true,
  }) => _withSession(
    account,
    (cookie) => _api.fetchExamQuestion(
      cookie,
      questionId: questionId,
      examPageUrl: examPageUrl,
    ),
    retrySession: retrySession,
  );

  /// 提交单题评分。
  Future<TsgxsAnswerResult> submitAnswer(
    String account, {
    required String questionId,
    required String answer,
    required String chapterId,
    required String examRecordDetailsId,
    required int spendtime,
    String? helpId,
    String? examPageUrl,
    Future<void> Function()? beforeDispatch,
  }) => _withSession(
    account,
    (cookie) => _api.submitAnswer(
      cookie,
      questionId: questionId,
      answer: answer,
      chapterId: chapterId,
      examRecordDetailsId: examRecordDetailsId,
      spendtime: spendtime,
      helpId: helpId,
      examPageUrl: examPageUrl,
    ),
    beforeDispatch: beforeDispatch,
  );

  /// 末题结算。
  Future<TsgxsExamFinishResult> finishExam(
    String account, {
    required String examRecordDetailsId,
    required String chapterId,
    required int spendtime,
    String? examPageUrl,
    Future<void> Function()? beforeDispatch,
  }) => _withSession(
    account,
    (cookie) => _api.finishExam(
      cookie,
      examRecordDetailsId: examRecordDetailsId,
      chapterId: chapterId,
      spendtime: spendtime,
      examPageUrl: examPageUrl,
    ),
    beforeDispatch: beforeDispatch,
  );
}
