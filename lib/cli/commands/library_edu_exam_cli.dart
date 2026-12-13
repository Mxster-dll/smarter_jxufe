import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_exam_run_store.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_answer_bank.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs_storage_keys.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_repository.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';
import 'package:uuid/uuid.dart';

class LibraryEduExamCli {
  static const int _maxProbeRestarts = 10;

  /// CLI equivalent of the GUI batch pass. Chapters are always processed in
  /// server order and the first non-passed result stops the sequence. Re-running
  /// starts at the beginning; already-passed chapters are recognized by the
  /// server after clue verification, while an uncertain active run remains
  /// protected by the ordinary per-chapter checkpoint.
  static Future<CliCommandResult> passAll(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
  ) async {
    final prefs = await ctx.kernel.box(tsgxsPrefsBoxName);
    if (prefs.get(tsgxsAnswerModeKey) != 'backdoor') {
      throw CliException(
        CliErrorCode.unavailable,
        '通过章节需要先在 GUI 设置中启用入馆教育后门模式。',
      );
    }
    final home = await repo.fetchHome(account);
    if (home.chapterIds.isEmpty) {
      throw CliException(CliErrorCode.unavailable, '服务端未返回章节列表。');
    }
    final store = await ctx.kernel.tsgxsExamRunStore(account: account);
    final current = store.load();
    if (store.hasRun && current == null) {
      throw CliException(CliErrorCode.unavailable, '本地考试记录损坏，未发起任何请求。');
    }
    if (current?.pending != null) {
      throw CliException(
        CliErrorCode.outcomeUnknown,
        '本地考试操作结果未确认，批量流程未启动。',
        hint: '先在平台核对当前考试状态，再按检查点章节恢复。',
      );
    }
    final startAt = current == null ? 0 : home.chapterIds.indexWhere(
      (id) => id.toLowerCase() == current.chapterId.toLowerCase(),
    );
    if (startAt < 0) {
      throw CliException(
        CliErrorCode.unavailable,
        '本地考试检查点不在服务端章节列表中，未覆盖检查点。',
      );
    }

    final results = <Map<String, Object?>>[];
    for (var index = startAt; index < home.chapterIds.length; index++) {
      ctx.ensureActive();
      final chapterId = home.chapterIds[index].toLowerCase();
      final result = await LibraryEduExamCli(
        ctx, repo, account, chapterId,
      ).passChapter();
      results.add({
        'chapterIndex': index + 1,
        'chapterId': chapterId,
        'state': result.data['state'],
        if (result.data['message'] case final String message)
          'message': message,
      });
      if (result.data['state'] != 'passed') {
        return CliCommandResult({
          'state': 'stopped',
          'chapterCount': home.chapterIds.length,
          'completedCount': results.length - 1,
          'stoppedAtChapter': index + 1,
          'results': results,
        }, meta: const {'source': 'network', 'view': 'exam-pass-all'});
      }
    }
    return CliCommandResult({
      'state': 'passed',
      'chapterCount': home.chapterIds.length,
      'completedCount': results.length,
      'results': results,
    }, meta: const {'source': 'network', 'view': 'exam-pass-all'});
  }

  LibraryEduExamCli(this.ctx, this.repo, this.account, this.chapter);

  final CliRunContext ctx;
  final TsgxsRepository repo;
  final String account;
  final String chapter;

  String get _pageUrl => 'http://tsgxs.jxufe.cn/Web/Exam?cid=$chapter';

  Future<CliCommandResult> run(String action) async {
    final store = await ctx.kernel.tsgxsExamRunStore(account: account);
    final current = store.load();
    if (action == 'exam-forget') {
      if (current == null || current.chapterId != chapter) throw _noRun();
      ctx.ensureActive();
      await store.clear();
      return _result(action, {'state': 'forgotten'}, source: 'local');
    }
    if (store.hasRun && current == null) {
      throw CliException(CliErrorCode.unavailable, '本地考试记录损坏，未发起任何请求。');
    }
    if (current?.pending case final String pending) {
      if (current!.chapterId == chapter) throw _uncertain(pending);
    }
    if (action == 'exam-start' || action == 'exam-status') {
      if (current != null) {
        throw CliException(CliErrorCode.unavailable, '此账号已有考试记录；未再次打开开考页。',
          hint: '用 exam-question 查看本场进度。');
      }
      final statusOnly = action == 'exam-status';
      final pending = statusOnly ? 'status' : 'start';
      final run = TsgxsExamRun(chapter, ctx.now);
      final page = await _once(pending, store, run, (beforeDispatch) =>
        repo.fetchExamPage(account, chapterId: chapter, beforeDispatch: beforeDispatch));
      if (page.passed || page.blocked) {
        await _checkpoint(pending, store.clear);
        return _result(action, {
          'state': page.passed ? 'passed' : 'blocked',
          'message': page.message,
          'nextChapterId': page.nextChapterId,
        });
      }
      final session = page.session;
      if (session == null || session.chapterId.toLowerCase() != chapter ||
          session.length != session.questionIds.length ||
          session.questionIds.map((id) => id.toLowerCase()).toSet().length != session.length) {
        throw _uncertain(pending);
      }
      final opened = TsgxsExamRun(chapter, run.started,
        recordId: session.examRecordDetailsId, order: session.questionIds);
      await _checkpoint(pending, () => store.save(opened));
      if (statusOnly) return _result(action, {
        'state': 'ready', 'message': '平台已返回考试记录，可用 exam-question 查看。',
        'nextChapterId': null, ..._progress(opened),
      });
      return _showQuestion(action, opened);
    }
    if (current == null || current.chapterId != chapter) throw _noRun();
    if (action == 'exam-question') return _showQuestion(action, current);
    if (action == 'exam-answer') return _answer(action, store, current);
    if (action == 'exam-probe') return _probe(action, store, current);
    return _finish(action, store, current);
  }

  /// CLI equivalent of the GUI's single-chapter "pass this chapter" flow.
  /// Clues are learned and verified before an exam is opened; all answers still
  /// use the ordinary durable exam checkpoints and the shared answer bank.
  Future<CliCommandResult> passChapter() async {
    const action = 'exam-pass';
    final prefs = await ctx.kernel.box(tsgxsPrefsBoxName);
    if (prefs.get(tsgxsAnswerModeKey) != 'backdoor') {
      throw CliException(
        CliErrorCode.unavailable,
        '通过章节需要先在 GUI 设置中启用入馆教育后门模式。',
      );
    }

    final store = await ctx.kernel.tsgxsExamRunStore(account: account);
    final current = store.load();
    if (store.hasRun && current == null) {
      throw CliException(CliErrorCode.unavailable, '本地考试记录损坏，未发起任何请求。');
    }
    if (current?.pending case final String pending) {
      if (current!.chapterId == chapter) throw _uncertain(pending);
    }
    if (current != null && current.chapterId != chapter) {
      throw CliException(
        CliErrorCode.unavailable,
        '此账号已有其他章节的考试记录；未覆盖本地检查点。',
        hint: '先用 library-edu exam-question 查看当前场次，完成后再运行 exam-pass。',
      );
    }

    Map<String, Object?>? clueResult;
    if (current == null) {
      final home = await repo.fetchHome(account);
      final themeId = home.themeId ?? tsgxsDefaultThemeId;
      final chapterState = await repo.fetchChapter(
        account,
        chapterId: chapter,
        themeId: themeId,
      );
      if (chapterState.locked) {
        return _result(action, {
          'state': 'blocked',
          'chapterId': chapter,
          'message': '本章仍受前置章节顺序锁限制。',
        });
      }

      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '线索学习请求已发出，但未能确认本章进度。',
        hint: '先运行 sjxufe library-edu chapters 核对服务端进度，再决定是否重试。',
      );
      var dispatched = false;
      try {
        final swept = await repo.sweepClues(
          account,
          chapterId: chapter,
          themeId: themeId,
          onBeforeNodeFetch: () async {
            ctx.beginRemoteWrite(uncertain);
            dispatched = true;
          },
          onNodeFetched: (done, total, _) => ctx.log('已打开线索 $done/$total'),
        );
        ctx.endRemoteWrite();
        clueResult = {
          'total': swept.total,
          'fetched': swept.fetched,
          'alreadyLearned': swept.alreadyLearned,
          'verified': swept.verified,
          'verifyAttempts': swept.verifyAttempts,
          'ok': swept.ok,
          'summary': swept.summary,
        };
        if (!swept.ok) {
          return _result(action, {
            'state': 'blocked',
            'chapterId': chapter,
            'clues': clueResult,
            'message': '线索尚未通过服务端复核，未开考。',
          });
        }
      } on Exception {
        if (dispatched) throw uncertain;
        rethrow;
      }

      final started = await run('exam-start');
      if (started.data['state'] != 'in_progress' &&
          started.data['state'] != 'ready_to_finish') {
        return _result(action, {
          ...started.data,
          'chapterId': chapter,
          'clues': clueResult,
        });
      }
    }

    final probed = await run('exam-probe');
    return _result(action, {
      ...probed.data,
      'chapterId': chapter,
      if (clueResult != null) 'clues': clueResult,
    });
  }

  /// Probe the remaining questions in the active run, reusing the GUI answer bank.
  /// Every answer passes through the same durable write-ahead checkpoint as manual CLI answers.
  Future<CliCommandResult> _probe(
    String action,
    TsgxsExamRunStore store,
    TsgxsExamRun run,
  ) async {
    final bank = TsgxsAnswerBank(await ctx.kernel.box('tsgxs'));
    var current = run;
    var submitted = 0;
    var learned = 0;
    var restarts = 0;
    final backdoorMode =
        (await ctx.kernel.box(tsgxsPrefsBoxName)).get(tsgxsAnswerModeKey) ==
        'backdoor';
    while (!current.readyToFinish) {
      ctx.ensureActive();
      final question = await _question(current.questionId);
      final entry = bank.entryFor(question.id);
      final answer = entry != null && entry.answer.trim().isNotEmpty
          ? entry.answer
          : question.kind.isText
          ? '探底'
          : question.options.isNotEmpty
          ? question.options.first.code
          : '';
      if (answer.isEmpty) {
        throw CliException(CliErrorCode.unavailable, '当前题目没有可用于探底的答案或选项。');
      }
      final result = await _answer(
        action,
        store,
        current,
        questionIdOverride: question.id,
        answerOverride: entry == null ? answer : null,
        payloadOverride: entry?.answer,
      );
      submitted++;
      if (result.data['correctAnswer'] case final String correctAnswer
          when correctAnswer.isNotEmpty) {
        learned++;
      }
      final state = result.data['state'];
      if (state == 'passed') {
        return _result(action, {
          'state': state,
          'submittedCount': submitted,
          'learnedCount': learned,
          'restartCount': restarts,
          'message': '本章已通过。',
        });
      }
      if (state == 'restart_required') {
        if (!backdoorMode || restarts >= _maxProbeRestarts) {
          return _result(action, {
            'state': state,
            'submittedCount': submitted,
            'learnedCount': learned,
            'restartCount': restarts,
            'message': backdoorMode
                ? '已自动重开 $_maxProbeRestarts 轮仍未通过；已停止探底。'
                : '本轮未通过；已停止探底，请核对状态后重新开考。',
          });
        }
        restarts++;
        final pendingStart = TsgxsExamRun(chapter, ctx.now);
        final page = await _once(
          'start',
          store,
          pendingStart,
          (beforeDispatch) => repo.fetchExamPage(
            account,
            chapterId: chapter,
            beforeDispatch: beforeDispatch,
          ),
        );
        if (page.passed || page.blocked) {
          await _checkpoint('start', store.clear);
          return _result(action, {
            'state': page.passed ? 'passed' : 'blocked',
            'submittedCount': submitted,
            'learnedCount': learned,
            'restartCount': restarts,
            'message': page.message,
          });
        }
        final session = page.session;
        if (session == null ||
            session.chapterId.toLowerCase() != chapter ||
            session.length != session.questionIds.length ||
            session.questionIds.map((id) => id.toLowerCase()).toSet().length !=
                session.length) {
          throw _uncertain('start');
        }
        current = TsgxsExamRun(
          chapter,
          pendingStart.started,
          recordId: session.examRecordDetailsId,
          order: session.questionIds,
        );
        await _checkpoint('start', () => store.save(current));
        continue;
      }
      final next = store.load();
      if (next == null || next.chapterId != chapter || next.pending != null) {
        throw CliException(CliErrorCode.unavailable, '考试检查点发生变化，已停止探底。');
      }
      current = next;
    }
    final finished = await _finish(action, store, current);
    return _result(action, {
      ...finished.data,
      'submittedCount': submitted,
      'learnedCount': learned,
      'restartCount': restarts,
    });
  }

  Future<CliCommandResult> _showQuestion(String action, TsgxsExamRun run) async {
    String? questionId;
    if (action == 'exam-question' && ctx.options.has('question')) {
      questionId = run.retryQuestionId;
      if (questionId == null ||
          ctx.options.opt('question')?.toLowerCase() != questionId.toLowerCase()) {
        throw CliUsageException('--question 只能查看有可用道具的前一题。');
      }
    } else if (run.readyToFinish) {
      return _result(action, {'state': 'ready_to_finish', ..._progress(run)}, source: 'local');
    } else {
      questionId = run.questionId;
    }
    final question = await _question(questionId);
    final mode = await ctx.kernel.libraryEducationAnswerMode();
    final prefill = mode == TsgxsAnswerMode.backdoor
        ? question.bankPrefill(
            (await ctx.kernel.tsgxsAnswerBank()).entryFor(question.id),
          )
        : null;
    return _result(action, {
      'state': run.readyToFinish ? 'ready_to_finish' : 'in_progress',
      ..._progress(run),
      'question': {
        'id': question.id,
        'kind': question.kind.name,
        'kindName': question.kindName,
        'content': question.content,
        'answerTip': question.answerTip,
        'options': [for (final o in question.options) {'code': o.code, 'content': o.content}],
        'prefill': prefill == null ? null : {
          'text': prefill.text,
          'optionCodes': [for (final option in prefill.options) option.code],
        },
      },
    });
  }

  Future<TsgxsQuestion> _question(String questionId) async {
    try {
      final question = await repo.fetchExamQuestion(account,
        questionId: questionId, examPageUrl: _pageUrl, retrySession: false);
      if (question.id.toLowerCase() == questionId.toLowerCase()) return question;
    } on Exception {
      // Never surface a remote response body or session metadata.
    }
    throw CliException(CliErrorCode.network, '无法读取本场当前题目；未重新开考。');
  }

  Future<CliCommandResult> _answer(
    String action, TsgxsExamRunStore store, TsgxsExamRun run, {
    String? questionIdOverride,
    String? answerOverride,
    String? payloadOverride,
  }) async {
    final id = questionIdOverride ?? ctx.options.opt('question');
    final input = answerOverride ?? ctx.options.flags['answer']?.trim() ?? '';
    final retried = questionIdOverride == null && ctx.options.has('prop');
    final prop = run.retryProps[ctx.options.opt('prop')];
    final questionId = retried
        ? run.retryQuestionId
        : run.readyToFinish ? null : run.questionId;
    if (retried && (prop == null || id?.toLowerCase() != questionId?.toLowerCase())) {
      throw CliUsageException('重答必须指定前一题及其最新回执中的可用道具键。');
    }
    if (questionId == null || id?.toLowerCase() != questionId.toLowerCase() ||
        (input.isEmpty && payloadOverride == null)) {
      throw CliUsageException('必须用 --question 和 --answer 指定要提交的题目及答案。');
    }
    final question = await _question(questionId);
    final payload = payloadOverride ?? _payload(question, input);
    final receipt = await _once('answer', store, run, (beforeDispatch) => repo.submitAnswer(
      account, questionId: question.id, answer: payload, chapterId: chapter,
      examRecordDetailsId: run.recordId!, spendtime: _elapsed(run), examPageUrl: _pageUrl,
      helpId: prop?.id,
      beforeDispatch: beforeDispatch,
    ));
    if (!receipt.chapterPassed && !(receipt.graded && receipt.hasGradingResult)) {
      throw _uncertain('answer');
    }
    if (receipt.correctRaw.trim().isNotEmpty) {
      try {
        final bank = TsgxsAnswerBank(await ctx.kernel.box('tsgxs'));
        final codes = question.kind.isText
            ? const <String>[]
            : question.codesOf(
                receipt.correctRaw.split(',').map((value) => value.trim()),
              ).split('、').where((value) => value.isNotEmpty).toList();
        await bank.record(TsgxsBankEntry(
          questionId: question.id,
          answer: receipt.correctRaw,
          codes: codes,
          kind: question.kind.name,
          updatedAt: ctx.now.toIso8601String(),
        ));
      } on Exception {
        throw _uncertain('answer');
      }
    }
    final advance = run.graded(retried: retried, retryProps: {
      for (final prop in receipt.retryProps) const Uuid().v4(): prop,
    });
    final done = receipt.chapterPassed || receipt.failedChapter;
    await _checkpoint('answer', done ? store.clear : () => store.save(advance));
    return _result(action, {
      'state': receipt.chapterPassed ? 'passed' : receipt.failedChapter ? 'restart_required'
          : advance.readyToFinish ? 'ready_to_finish' : 'in_progress',
      ..._progress(advance),
      'questionId': question.id,
      'correct': receipt.graded ? receipt.isCorrect : null,
      'correctAnswer': question.kind.isText ? receipt.correctRaw
          : question.codesOf(receipt.correctRaw.split(',').map((id) => id.trim())),
      'analysis': receipt.analysis,
      'message': receipt.message,
      'nextChapterId': receipt.nextChapterId,
    });
  }

  Future<CliCommandResult> _finish(String action, TsgxsExamRunStore store, TsgxsExamRun run) async {
    if (!run.readyToFinish) throw CliUsageException('请先完成本场所有题目。');
    final receipt = await _once('finish', store, run, (beforeDispatch) => repo.finishExam(
      account, chapterId: chapter, examRecordDetailsId: run.recordId!,
      spendtime: _elapsed(run), examPageUrl: _pageUrl, beforeDispatch: beforeDispatch,
    ));
    if (!receipt.passed && !receipt.needRestart) throw _uncertain('finish');
    await _checkpoint('finish', store.clear);
    return _result(action, {
      'state': receipt.passed ? 'passed' : 'restart_required',
      'message': receipt.message,
      'nextChapterId': receipt.nextChapterId,
      'props': [for (final prop in receipt.props) {'title': prop.title, 'path': prop.path}],
    });
  }

  String _payload(TsgxsQuestion question, String input) {
    if (question.kind.isText) return input;
    // The GUI renders any non-text question as selectable options; when the
    // upstream adds a new tid, preserve that single-choice fallback rather
    // than blocking an otherwise usable question. Never guess when it has no
    // options to select.
    if (question.kind == TsgxsQuestionKind.unknown && question.options.isEmpty) {
      throw CliException(CliErrorCode.unavailable, '暂不支持提交此题型。');
    }
    final codes = input.split(',').map((code) => code.trim().toUpperCase()).toList();
    if ((question.kind != TsgxsQuestionKind.multi && codes.length != 1) ||
        codes.toSet().length != codes.length || codes.contains('')) {
      throw CliUsageException('请输入有效选项代号；多选使用逗号分隔。');
    }
    final ids = <String>[];
    for (final code in codes) {
      final matches = question.options.where((o) => o.code.trim().toUpperCase() == code);
      if (matches.length != 1) throw CliUsageException('答案中有无效或不唯一的选项代号。');
      ids.add(matches.single.id);
    }
    return ids.join(',');
  }

  Future<T> _once<T>(String operation, TsgxsExamRunStore store, TsgxsExamRun run,
      Future<T> Function(Future<void> Function()) invoke) async {
    var dispatched = false;
    try {
      return await invoke(() async {
        ctx.ensureActive();
        final current = store.load();
        if (run.recordId == null
            ? store.hasRun
            : current == null || !run.sameCheckpoint(current)) {
          throw CliException(CliErrorCode.unavailable, '本地考试状态已改变，本次未发送。');
        }
        await store.save(run.begin(operation));
        ctx.beginRemoteWrite(_uncertain(operation));
        dispatched = true;
      });
    } on Exception {
      if (dispatched) throw _uncertain(operation);
      rethrow;
    }
  }

  Future<void> _checkpoint(String operation, Future<void> Function() save) async {
    try {
      await save();
    } on Exception {
      throw _uncertain(operation);
    }
    ctx.endRemoteWrite();
  }

  int _elapsed(TsgxsExamRun run) => ctx.now.difference(run.started).inSeconds.clamp(0, 2147483647);

  Map<String, Object?> _progress(TsgxsExamRun run) => {
    'answeredCount': run.cursor, 'questionCount': run.order.length,
    if (run.retryQuestionId case final String questionId) 'retry': {
      'questionId': questionId,
      'props': [for (final entry in run.retryProps.entries) {
        'key': entry.key, 'title': entry.value.title,
      }],
    },
  };

  CliCommandResult _result(String action, Map<String, Object?> data, {String source = 'network'}) =>
      CliCommandResult({'chapterId': chapter, ...data}, meta: {'source': source, 'view': action});

  CliException _noRun() => CliException(CliErrorCode.unavailable, '此账号没有该章的本地考试记录。');

  CliException _uncertain(String operation) => CliException(CliErrorCode.outcomeUnknown,
    '未取得明确回执，服务器可能已处理；已停止本场后续操作。',
    hint: '先在平台核对考试状态。确认不再继续此记录后，才运行 exam-forget CHAPTER_ID --force 清除本地指针；不会撤销任何服务器变更。',
    details: {'chapterId': chapter, 'operation': operation});
}
