import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_edu_exam_cli.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/library_edu/data/anti_corruption/tsgxs_exam_parser.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_repository.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// Library education views and explicit learning / exam operations.
class LibraryEduCommand extends CliCommand {
  @override
  String get name => 'library-edu';

  @override
  String get summary => '查看入馆教育进度、阅读线索、导出图片或逐题参加章节考试';

  @override
  String get usage =>
      'sjxufe library-edu [summary|grades|chapters|ranking|profile|bank|content NODE_ID --force|clue-sweep CHAPTER_ID --force|exam-pass CHAPTER_ID --force|exam-pass-all --force|exam-(status|start|probe|finish|forget) CHAPTER_ID --force|exam-question CHAPTER_ID [--question ID]|exam-answer CHAPTER_ID --question ID --answer VALUE [--prop KEY] --force] [--account ID] [--show-sensitive]\n'
      '  summary   独立读取本次成绩与章节进度；单项失败时保留另一项。\n'
      '  sjxufe library-edu screen [--account ID]   分区读取首页学分卡、成绩、章节进度与批量入口状态。\n'
      '  sjxufe library-edu chapter CHAPTER_ID [--account ID]   只读指定章节地图、本机线索进度和入口状态。\n'
      '  sjxufe library-edu exam-preview CHAPTER_ID --force [--account ID]   查看章节页考试状态；访问考试页可能建立平台考试记录，有本机考试检查点时不访问。\n'
      '  sjxufe library-edu relogin --force [--account ID]   重新建立指定账号的入馆教育会话。\n'
      '  sjxufe library-edu image IMAGE_SOURCE --output PATH   导出公开图片，无需登录，不重新记录阅读。\n'
      '  exam-question --question ID   查看有可用道具的前一题。\n'
      '  --prop KEY   使用前一题回执中的道具重答该题，不使用则照常答下一题或交卷。';

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest.firstOrNull) {
    'relogin' => CliCachedMode.writes,
    'bank' => CliCachedMode.readOnly,
    _ => CliCachedMode.unavailable,
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest.isEmpty ? const ['summary'] : ctx.options.rest;
    final view = args.first;
    if (view == 'image') return _exportImage(ctx, args);
    if (ctx.options.has('output')) {
      throw CliUsageException('--output 只能用于 library-edu image。');
    }
    const exam = {'exam-status', 'exam-start', 'exam-question', 'exam-answer', 'exam-probe', 'exam-finish', 'exam-forget'};
    const valid = {
      'summary', 'screen', 'grades', 'chapters', 'chapter', 'ranking', 'profile', 'bank', 'content', 'clue-sweep',
      'exam-preview', 'exam-pass', 'exam-pass-all', 'relogin', ...exam,
    };
    final takesId = const {'chapter', 'content', 'clue-sweep', 'exam-preview', 'exam-pass'}.contains(view) ||
        exam.contains(view);
    if (!valid.contains(view) || args.length != (takesId ? 2 : 1) ||
        (takesId && !isGuid(args[1]))) {
      throw CliUsageException(usage);
    }
    if ((takesId && !const {'chapter', 'exam-question'}.contains(view) ||
            view == 'exam-pass-all') &&
        !ctx.options.boolOf('force')) {
      throw CliUsageException('该操作可能改变学习或考试记录，请显式加 --force。');
    }
    if (ctx.options.has('prop') && view != 'exam-answer') {
      throw CliUsageException('--prop 只能用于 exam-answer。');
    }
    if (view == 'relogin' && !ctx.options.boolOf('force')) {
      throw CliUsageException('重建会话将丢弃旧平台会话，请显式加 --force。');
    }
    if (view == 'bank') {
      final bank = await ctx.kernel.tsgxsAnswerBank();
      return CliCommandResult(
        {'count': bank.count},
        meta: const {'source': 'local', 'view': 'bank'},
      );
    }

    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final repo = await ctx.kernel.tsgxsRepository(account: account);
    if (view == 'relogin') return _relogin(ctx, repo, account);
    if (exam.contains(view) || view == 'exam-pass' || view == 'exam-pass-all') {
      if (view == 'exam-pass-all') {
        return LibraryEduExamCli.passAll(ctx, repo, account);
      }
      final examCli = LibraryEduExamCli(ctx, repo, account, args[1].toLowerCase());
      return view == 'exam-pass'
          ? examCli.passChapter()
          : examCli.run(view);
    }

    switch (view) {
      case 'screen':
        return _screen(ctx, repo, account);
      case 'grades':
        return CliCommandResult(
          _grades(await repo.fetchGrades(account)),
          meta: const {'source': 'network', 'view': 'grades'},
        );
      case 'chapters':
        return CliCommandResult(
          await _chapters(ctx, repo, account),
          meta: const {'source': 'network', 'view': 'chapters'},
        );
      case 'chapter':
      case 'exam-preview':
        final home = await repo.fetchHome(account);
        final requestedId = args[1].toLowerCase();
        final index = home.chapterIds.indexWhere((id) => id.toLowerCase() == requestedId);
        if (index < 0) {
          throw CliException(CliErrorCode.unavailable, '入馆教育首页未列出此章节。');
        }
        ctx.ensureActive();
        final chapter = await repo.fetchChapterOrLocked(
          account,
          chapterId: home.chapterIds[index],
          themeId: home.themeId ?? tsgxsDefaultThemeId,
        );
        if (view == 'exam-preview') {
          return _examPreview(ctx, repo, account, chapter);
        }
        final visited = (await ctx.kernel.tsgxsVisitedStore(account: account)).load();
        final answerMode = await ctx.kernel.libraryEducationAnswerMode();
        return CliCommandResult(
          _chapter(chapter, index, visited, home.chapterIds, answerMode),
          meta: const {'source': 'network', 'view': 'chapter'},
          human: [
            '${chapter.displayTitle(index)} · ${chapter.statusLabel}',
            if (TsgxsChapterEntryPoints(chapter, answerMode).showClues)
              for (final (nodeIndex, node) in chapter.nodes.indexed) ...[
                '${node.name ?? '线索 ${nodeIndex + 1}'} · '
                '${visited.contains(node.id) ? '本机已学习' : '本机无学习记录'}',
                if (_clueOpenArgv(node) case final argv?)
                  '  打开线索：sjxufe ${argv.join(' ')}（同一账号，需显式加 --force）',
              ],
          ].join('\n'),
        );
      case 'ranking':
        final TsgxsRanking ranking;
        try {
          ranking = await repo.fetchRanking(account);
        } on TsgxsApiException {
          throw CliException(CliErrorCode.network, '未能读取入馆教育排行榜。');
        }
        return CliCommandResult({
          'status': ranking.rows.isEmpty ? 'empty' : 'ok',
          'summary': ranking.displaySummary,
          'totalRows': ranking.rows.length,
          'hiddenRowCount': ranking.hiddenRowCount,
          'topRank': ranking.topRank,
          'rows': [
            for (final row in ranking.displayRows)
              {
                'rank': row.rank,
                'name': row.name,
                'score': row.score,
                'elapsed': row.elapsed,
              },
          ],
          'note': ranking.note,
        }, meta: const {'source': 'network', 'view': 'ranking'}, human: [
          ranking.displaySummary,
          if (ranking.rows.isNotEmpty) '名次 · 姓名 · 分数 · 用时',
          for (final row in ranking.displayRows)
            '${row.rank} · ${row.name} · ${row.score} · ${row.elapsed}',
          if (ranking.hiddenRowCount > 0) '另有 ${ranking.hiddenRowCount} 条未展示',
          if (ranking.note.isNotEmpty) ranking.note,
        ].join('\n'));
      case 'profile':
        final TsgxsProfile profile;
        try {
          profile = await repo.fetchProfile(account);
        } on TsgxsApiException {
          throw CliException(CliErrorCode.network, '未能读取入馆教育个人资料。');
        }
        final showSensitive = ctx.options.boolOf('show-sensitive');
        final maskedAccount = profile.account.isEmpty ? '' : _maskAccount(profile.account);
        final visibleAccount = showSensitive ? profile.account : maskedAccount;
        return CliCommandResult({
          'account': visibleAccount,
          'name': profile.name,
          'college': profile.college,
          'accountRedacted': !showSensitive,
          'missingFields': profile.missingFields,
          'phoneBindingNotice': TsgxsProfile.phoneBindingNotice,
          'display': {
            'name': profile.displayName,
            'account': profile.displayAccount(visibleAccount),
            'college': profile.displayCollege,
          },
        }, meta: {
          'source': 'network',
          'view': 'profile',
          'account': showSensitive ? account : _maskAccount(account),
        }, human: [
          profile.displayName,
          profile.displayAccount(maskedAccount),
          '学院：${profile.displayCollege}',
          TsgxsProfile.phoneBindingNotice,
        ].join('\n'));
      case 'clue-sweep':
        final themeId = (await repo.fetchHome(account)).themeId ??
            tsgxsDefaultThemeId;
        final visited = await ctx.kernel.tsgxsVisitedStore(account: account);
        final uncertain = CliException(
          CliErrorCode.outcomeUnknown,
          '线索学习请求已发出，但未能确认本章进度。',
          hint: '先运行 sjxufe library-edu chapters 核对服务端进度，再决定是否重试。',
        );
        var dispatched = false;
        try {
          final result = await repo.sweepClues(
            account,
            chapterId: args[1].toLowerCase(),
            themeId: themeId,
            onBeforeNodeFetch: () async {
              ctx.beginRemoteWrite(uncertain);
              dispatched = true;
            },
            onNodeFetched: (done, total, nodeId) async {
              await visited.markVisited(nodeId);
              ctx.log('已打开线索 $done/$total');
            },
          );
          ctx.endRemoteWrite();
          return CliCommandResult({
            'chapterId': args[1].toLowerCase(),
            'total': result.total,
            'fetched': result.fetched,
            'alreadyLearned': result.alreadyLearned,
            'verified': result.verified,
            'verifyAttempts': result.verifyAttempts,
            'ok': result.ok,
            'summary': result.summary,
          }, meta: const {'source': 'network', 'view': 'clue-sweep'});
        } on Exception {
          if (dispatched) throw uncertain;
          rethrow;
        }
      case 'content':
        final themeId = (await repo.fetchHome(account)).themeId ??
            tsgxsDefaultThemeId;
        final visited = await ctx.kernel.tsgxsVisitedStore(account: account);
        final uncertain = CliException(CliErrorCode.outcomeUnknown,
          '未能确认学习内容或进度是否已记录。', hint: '请先用 chapters 核对学习进度。');
        var dispatched = false;
        final TsgxsContent content;
        try {
          content = await repo.fetchContent(account, nodeId: args[1], themeId: themeId,
            beforeDispatch: () async {
              ctx.beginRemoteWrite(uncertain);
              dispatched = true;
            },
          );
          await visited.markVisited(args[1]);
        } on Exception {
          if (dispatched) throw uncertain;
          rethrow;
        }
        ctx.endRemoteWrite();
        final images = content.imageUris;
        return CliCommandResult({
          'nodeId': content.nodeId,
          'title': content.title,
          'imageUrls': [for (final image in images) image.path],
          'imageSources': [for (final image in images) image.toString()],
          'previousNodeId': content.prevNodeId,
          'nextNodeId': content.nextNodeId,
          'chapterId': content.chapterId,
        }, meta: const {'source': 'network', 'view': 'content'});
      default:
        return _summary(ctx, repo, account);
    }
  }

  Future<CliCommandResult> _exportImage(CliRunContext ctx, List<String> args) async {
    final outputPath = ctx.options.opt('output');
    const flags = {'output', 'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose'};
    if (args.length != 2 || outputPath == null || outputPath.trim().isEmpty ||
        ctx.options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException('用法：sjxufe library-edu image IMAGE_SOURCE --output PATH。');
    }
    final source = args[1];
    if (tsgxsImageUriFromSource(source) == null) {
      throw CliUsageException('请使用 content 或 chapters 返回的入馆教育公开图片地址。');
    }
    final output = File(outputPath);
    try {
      if (await FileSystemEntity.type(output.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw CliUsageException('输出路径已存在，不会覆盖。');
      }
      if (!await output.parent.exists()) {
        throw CliUsageException('请先创建输出文件所在的目录。');
      }
    } on FileSystemException {
      throw CliUsageException('无法检查输出路径。');
    }

    ctx.ensureActive();
    final ({Uint8List bytes, String mimeType}) image;
    try {
      image = await ctx.kernel.fetchTsgxsImage(source);
    } on TsgxsApiException catch (error) {
      throw CliException(CliErrorCode.network, error.message);
    } on DioException {
      throw CliException(CliErrorCode.network, '入馆教育图片下载失败。');
    }
    ctx.ensureActive();
    try {
      await output.create(exclusive: true);
    } on FileSystemException {
      throw CliUsageException('输出文件已存在或无法创建，不会覆盖。');
    }
    try {
      await output.writeAsBytes(image.bytes, flush: true);
    } on FileSystemException {
      throw CliException(CliErrorCode.internal, '未能完整写入图片，请检查输出文件与磁盘空间。');
    }
    return CliCommandResult({
      'path': output.path,
      'mimeType': image.mimeType,
      'byteCount': image.bytes.length,
    }, meta: const {'source': 'network', 'view': 'image'}, human: '已导出图片到 ${output.path}');
  }

  Future<CliCommandResult> _relogin(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
  ) async {
    ctx.ensureActive();
    try {
      await repo.renewSession(account, allowMfa: false, writeFailureTrace: false);
    } on DioException {
      throw _reloginFailure(CliErrorCode.network);
    } on TsgxsSessionExpiredException {
      throw _reloginFailure(CliErrorCode.auth);
    } on TsgxsApiException catch (error) {
      // Do not forward upstream errors containing callback URLs or credentials.
      final code = classifyCliError(error).code;
      throw _reloginFailure(code == CliErrorCode.network ? code : CliErrorCode.auth);
    }
    return CliCommandResult(
      {'renewed': true},
      meta: const {'source': 'network', 'view': 'relogin'},
    );
  }

  CliException _reloginFailure(CliErrorCode code) => CliException(
    code,
    '未能建立入馆教育会话。',
    hint: code == CliErrorCode.auth
        ? '请先完成统一认证，再重试。'
        : '请检查网络连接后重试。',
  );

  Future<CliCommandResult> _summary(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
  ) async {
    final unavailableSources = <String>[];
    (Exception, StackTrace)? firstFailure;
    Future<T?> read<T>(String panel, Future<T> Function() load) async {
      ctx.ensureActive();
      try {
        return await load();
      } on Exception catch (error, stack) {
        if (error is! DioException &&
            error is! TsgxsApiException &&
            error is! TsgxsAccessDeniedException &&
            error is! TsgxsSessionExpiredException) {
          rethrow;
        }
        firstFailure ??= (error, stack);
        unavailableSources.add(panel);
        return null;
      }
    }

    // Keep the requests sequential: either panel may renew the same session.
    final chapters = await read('chapters', () => _chapters(ctx, repo, account));
    final grades = await read('grades', () => repo.fetchGrades(account));
    if (chapters == null && grades == null) {
      final (error, stack) = firstFailure!;
      Error.throwWithStackTrace(error, stack);
    }
    return CliCommandResult({
      if (grades != null) ..._grades(grades),
      if (chapters != null) ...chapters,
      'unavailableSources': unavailableSources,
    }, meta: const {'source': 'network', 'view': 'summary'});
  }

  Future<CliCommandResult> _screen(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
  ) async {
    final answerMode = await ctx.kernel.libraryEducationAnswerMode();
    var chapterCount = 0;
    // Keep same-account platform requests sequential: the session may renew.
    final chapters = await _screenPanel(ctx, '章节进度', () async {
      final (count, data) = await _chapterProgress(ctx, repo, account, answerMode);
      chapterCount = count;
      return (status: 'ok', data: data);
    });
    final grades = await _screenPanel(ctx, '入馆教育成绩', () async {
      final rows = await repo.fetchGrades(account);
      return (status: rows.isEmpty ? 'empty' : 'ok', data: _grades(rows));
    });
    final credit = await _screenPanel(ctx, '入馆教育学分', () async {
      final progress = await ctx.kernel.readCreditProgress(account: account);
      final part = progress.partOf(ReadCreditKind.libraryEdu);
      return part == null
          ? (status: 'empty', data: null)
          : (status: 'ok', data: readCreditPartJson(part));
    });
    return CliCommandResult({
      'readCredit': credit,
      'grades': grades,
      'chapters': chapters,
      'batchPass': {
        'visible': answerMode.showsBatchPass,
        'enabled': answerMode.canStartBatchPass(chapterCount),
      },
    }, meta: const {'source': 'network', 'view': 'screen'});
  }

  Future<Map<String, Object?>> _screenPanel(
    CliRunContext ctx,
    String label,
    Future<({String status, Map<String, Object?>? data})> Function() load,
  ) async {
    ctx.ensureActive();
    try {
      final panel = await load();
      return {'status': panel.status, 'data': panel.data};
    } on Exception catch (error) {
      final code = switch (error) {
        TsgxsSessionExpiredException() || KernelAuthError() => CliErrorCode.auth,
        TsgxsAccessDeniedException() || KernelDataUnavailableError() => CliErrorCode.unavailable,
        ReadCreditApiException() || TsgxsApiException() || DioException() => CliErrorCode.network,
        CliException(:final code) => code,
        _ => CliErrorCode.internal,
      };
      if (code == CliErrorCode.cancelled) rethrow;
      return {
        'status': code == CliErrorCode.unavailable ? 'unavailable' : 'error',
        'error': {'code': code.wire, 'message': '未能读取$label。'},
      };
    }
  }

  Future<Map<String, Object?>> _chapters(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
  ) async {
    final answerMode = await ctx.kernel.libraryEducationAnswerMode();
    return (await _chapterProgress(ctx, repo, account, answerMode)).$2;
  }

  Future<(int, Map<String, Object?>)> _chapterProgress(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
    TsgxsAnswerMode answerMode,
  ) async {
    final home = await repo.fetchHome(account);
    final themeId = home.themeId ?? tsgxsDefaultThemeId;
    final chapters = <TsgxsChapter>[];
    for (final id in home.chapterIds) {
      ctx.ensureActive();
      chapters.add(
        await repo.fetchChapterOrLocked(account, chapterId: id, themeId: themeId),
      );
    }
    final visited = (await ctx.kernel.tsgxsVisitedStore(account: account)).load();
    final visitedCount = chapters.fold<int>(
      0,
      (count, chapter) => count + chapter.nodes.where((node) => visited.contains(node.id)).length,
    );
    final nodeCount = chapters.fold<int>(0, (count, chapter) => count + chapter.nodes.length);
    return (chapters.length, {
      'localProgress': {
        'visitedNodeCount': visitedCount,
        'nodeCount': nodeCount,
        'visitedNodeIds': visited.toList()..sort(),
      },
      'chapters': [
        for (var i = 0; i < chapters.length; i++)
          _chapter(chapters[i], i, visited, home.chapterIds, answerMode),
      ],
    });
  }

  Map<String, Object?> _chapter(
    TsgxsChapter chapter,
    int index,
    Set<String> visited,
    List<String> chapterIds,
    TsgxsAnswerMode answerMode,
  ) {
    final entries = TsgxsChapterEntryPoints(chapter, answerMode);
    return {
      'id': chapter.id,
      'title': chapter.displayTitle(index),
      'statusLabel': chapter.statusLabel,
      'previousChapterId': index == 0 ? null : chapterIds[index - 1],
      'locked': chapter.locked,
      'visitedAll': chapter.isVisitAll,
      'examinations': chapter.examinations,
      'canStartExam': chapter.canStartExam,
      'entryPoints': {
        'showClues': entries.showClues,
        'showPassChapter': entries.showPassChapter,
        'canOpenExamIfNotPassed': entries.canOpenExam(passed: false),
      },
      'visitedNodeCount': chapter.nodes.where((node) => visited.contains(node.id)).length,
      'nodes': [
        for (final node in chapter.nodes) _node(node, visited, showClues: entries.showClues),
      ],
    };
  }

  Future<CliCommandResult> _examPreview(
    CliRunContext ctx,
    TsgxsRepository repo,
    String account,
    TsgxsChapter chapter,
  ) async {
    const meta = {'source': 'network', 'view': 'exam-preview'};
    if (chapter.locked) {
      return CliCommandResult({
        'chapterId': chapter.id,
        'state': 'locked',
        'message': chapter.statusLabel,
        'actionLabel': null,
        'canOpenExam': false,
        'nextChapterId': null,
      }, meta: meta, human: chapter.statusLabel);
    }
    final store = await ctx.kernel.tsgxsExamRunStore(account: account);
    final answerMode = await ctx.kernel.libraryEducationAnswerMode();
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      '未能确认平台是否建立了考试记录。',
      hint: '请先核对平台考试状态。',
    );
    var dispatched = false;
    final TsgxsExamStatus status;
    try {
      status = await repo.fetchExamStatus(
        account,
        chapterId: chapter.id,
        beforeDispatch: () async {
          if (store.hasRun) {
            throw CliException(
              CliErrorCode.unavailable,
              '此账号已有考试检查点，未访问考试页。',
              hint: '用 exam-question 查看本场进度。',
            );
          }
          ctx.beginRemoteWrite(uncertain);
          dispatched = true;
        },
      );
      ctx.endRemoteWrite();
    } on TsgxsSessionExpiredException {
      ctx.endRemoteWrite();
      throw CliException(CliErrorCode.auth, '入馆教育会话已失效，请重新建立会话。');
    } on Exception {
      if (dispatched) throw uncertain;
      rethrow;
    }
    final passed = status.state == TsgxsExamState.passed;
    final String message;
    if (passed) {
      message = '本章考试已通过';
    } else if (chapter.canStartExam) {
      message = '可以开始闯关答题';
    } else {
      message = status.message.isNotEmpty ? status.message : '完成全部线索后可开始答题';
    }
    return CliCommandResult({
      'chapterId': chapter.id,
      'state': status.state.name,
      'message': message,
      'actionLabel': passed ? '查看考试状态' : '开始闯关',
      'canOpenExam': TsgxsChapterEntryPoints(chapter, answerMode).canOpenExam(passed: passed),
      'nextChapterId': status.nextChapterId,
    }, meta: meta, human: [
      message,
      if (status.nextChapterId case final next?) '下一章：$next',
    ].join('\n'));
  }

  List<String>? _clueOpenArgv(TsgxsNode node) =>
      isGuid(node.id) ? ['library-edu', 'content', node.id] : null;

  Map<String, Object?> _node(TsgxsNode node, Set<String> visited, {required bool showClues}) {
    final image = node.imageUri;
    final openArgv = showClues ? _clueOpenArgv(node) : null;
    return {
      'id': node.id,
      'name': node.name,
      'imageUrl': image?.path,
      'imageSource': image?.toString(),
      'visitedLocally': visited.contains(node.id),
      'openArgv': openArgv,
      'openRequiresForce': openArgv != null,
      'openRequiresSameAccount': openArgv != null,
    };
  }

  Map<String, Object?> _grades(List<TsgxsGrade> grades) => {
    'grades': [for (final grade in grades) _grade(grade)],
    // The GUI's 「本次成绩」 card displays the first platform row, not the max.
    'currentGrade': grades.isEmpty ? null : _grade(grades.first),
  };

  Map<String, Object?> _grade(TsgxsGrade grade) => {
    'examTime': grade.examTime,
    'elapsed': grade.elapsed,
    'score': grade.score,
  };

  String _maskAccount(String account) {
    if (account.length <= 4) return '****';
    return account.substring(0, 2) +
        List.filled(account.length - 4, '*').join() +
        account.substring(account.length - 2);
  }
}
