import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/cli_pdfium.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_page_document.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_book_report.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_shelf.dart';

/// The GUI's 畅想之星 overview, bookshelf, and reading position.
class CxstarCommand extends CliCommand {
  @override
  String get name => 'cxstar';

  @override
  String get summary => '查看畅想之星阅读统计、在线书架和续读位置，或管理个人会话与手工令牌';

  @override
  String get usage =>
      'sjxufe cxstar [overview|categories|hot-search|books CATEGORY_ID|search KEYWORD|catalog BOOK_ID|progress BOOK_ID|report BOOK_ID] [--page N] [--account ID]\n'
      'sjxufe cxstar session [status|set-token|clear-token]\n'
      '  手工回退对本安装生效，不接受 --account；status 仅检查本地配置，set-token 只从 stdin 读令牌。\n'
      'sjxufe cxstar session renew [--account ID]\n'
      'sjxufe cxstar page BOOK_ID PAGE --output PATH --force [--format pdf|png] [--account ID]\n'
      '  page 会开启一次阅读会话（可能记入阅读时长），不发送定时心跳或保存续读位；不会覆盖已有文件。默认导出加密 PDF 并返回口令，PNG 需要本机 PDFium。\n'
      'sjxufe cxstar set-progress BOOK_ID PAGE --force [--account ID]\n'
      '  set-progress 会开启一次个人阅读会话（可能记入阅读记录），不取正文、不发送定时心跳。\n'
      'sjxufe cxstar read BOOK_ID --output-dir DIR --force [--account ID]\n'
      '  仅交互式终端可用；命令 next / prev / catalog / goto PAGE / quit。\n'
      '  自动保存每页加密 PDF 与续读位，每 60 秒发一次阅读心跳；quit 或 stdin 关闭后停止。\n'
      '  今日已计阅读分钟数和更新时间在会话中写 stderr，最后一次成功取数也随 JSON 返回。';

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest) {
    ['session'] || ['session', 'status'] => CliCachedMode.readOnly,
    ['session', 'renew' || 'set-token' || 'clear-token'] => CliCachedMode.writes,
    _ => super.cachedModeFor(options),
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final view = args.isEmpty ? 'overview' : args.first;
    if (view == 'session') return _session(ctx);
    if (view == 'read') return _readInteractive(ctx);
    if (view == 'page') return _exportPage(ctx);
    if (view == 'set-progress') return _setProgress(ctx);
    if (ctx.options.has('force')) throw CliUsageException(usage);
    final paged = view == 'books' || view == 'search';
    final bookView = const {'catalog', 'progress', 'report'}.contains(view);
    if (paged || bookView) {
      if (args.length != 2 || args[1].trim().isEmpty ||
          (view != 'search' && !_resourceId.hasMatch(args[1])) ||
          (bookView && ctx.options.has('page'))) {
        throw CliUsageException(usage);
      }
    } else if (args.length > 1 ||
        !const {'overview', 'categories', 'hot-search'}.contains(view) ||
        ctx.options.has('page')) {
      throw CliUsageException(usage);
    }
    final page = ctx.options.has('page') ? ctx.options.intOpt('page') : 1;
    if (page == null || page < 1 || page > 2147483647) {
      throw CliUsageException('--page 必须是有效的正整数。');
    }
    final account = await ctx.ensureAccount();
    try {
      if (view == 'overview') return await _overview(ctx, account);
      if (await ctx.kernel.savedAccount(account) == null) {
        throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
      }
      final session = await ctx.kernel.cxstarReaderContext(account: account);
      final source = ctx.kernel.cxstarDataSource;
      const meta = {'source': 'network', 'personal': true};
      switch (view) {
        case 'categories':
          final categories = await source.fetchShelfCategories(
            session.token, pinst: session.pinst,
          );
          return CliCommandResult({
            'venueName': categories.venueName,
            'total': categories.total,
            'groups': [
              for (final group in categories.groups)
                {
                  'key': group.key,
                  'label': group.label,
                  'roots': group.roots.map(_category).toList(),
                },
            ],
          }, meta: meta);
        case 'hot-search':
          return CliCommandResult({
            'keywords': await source.fetchHotSearch(pinst: session.pinst),
          }, meta: meta);
        case 'catalog':
          final entries = await ctx.kernel.cxstarReaderDataSource.fetchCatalog(
            token: session.token, bookId: args[1],
          );
          return CliCommandResult({
            'bookId': args[1],
            'entries': entries.map(_catalogEntry).toList(),
          }, meta: meta);
        case 'progress':
          final resumePage = await ctx.kernel.cxstarReaderDataSource.fetchProgressOrThrow(
            token: session.token, bookId: args[1],
          );
          return CliCommandResult({'bookId': args[1], 'page': resumePage}, meta: meta);
        case 'report':
          final report = await source.fetchBookReport(session.token, args[1]);
          return CliCommandResult({
            'bookId': args[1],
            'report': report == null ? null : _report(report),
          }, meta: meta);
        default:
          final categoryId = view == 'search' ? '0' : args[1];
          final keyword = view == 'search' ? args[1].trim() : '';
          final result = await source.fetchCategoryBooks(
            session.token,
            categoryId: categoryId,
            pinst: session.pinst,
            page: page,
            keyword: keyword,
          );
          return CliCommandResult({
            'categoryId': categoryId,
            'keyword': keyword,
            'page': result.page,
            'size': result.size,
            'total': result.total,
            'hasMore': result.books.isNotEmpty && result.hasMore,
            'books': [for (final book in result.books) _book(book)],
          }, meta: meta);
      }
    } on CxstarApiException {
      throw CliException(CliErrorCode.network, '畅想之星暂时无法返回数据，请稍后重试。');
    }
  }

  Future<CliCommandResult> _session(CliRunContext ctx) async {
    const flags = {
      'data-dir', 'timeout', 'cached', 'no-refresh', 'json', 'human', 'verbose',
    };
    final args = ctx.options.rest;
    final action = args.length == 1 ? 'status' : args[1];
    final renew = action == 'renew';
    if (args.length > 2 ||
        ctx.options.flags.keys.any((key) =>
            !flags.contains(key) && !(renew && key == 'account')) ||
        (ctx.options.has('account') &&
            (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    switch (action) {
      case 'renew':
        final account = await ctx.ensureAccount();
        if (await ctx.kernel.savedAccount(account) == null) {
          throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
        }
        ctx.ensureActive();
        await ctx.kernel.renewCxstarSession(account: account, allowMfa: false);
        return CliCommandResult({'renewed': true}, meta: {
          'account': account,
          'source': 'network',
        });
      case 'status':
        return _manualTokenResult(await ctx.kernel.cxstarManualTokenConfigured());
      case 'set-token':
        final read = ctx.inputIsTerminal ? ctx.readSecretLine : ctx.readInputLine;
        if (read == null) throw CliUsageException('请从 stdin 提供一行手工令牌。');
        if (ctx.inputIsTerminal) ctx.diagnostics.write('手工令牌（输入不回显）：');
        String? token;
        try {
          token = (await read())?.trim();
        } catch (_) {
          throw CliUsageException('无法读取手工令牌，请检查 stdin。');
        }
        if (token == null || token.isEmpty) {
          throw CliUsageException('手工令牌不能为空；清除请用 cxstar session clear-token。');
        }
        ctx.ensureActive();
        await _storeManualToken(ctx, token);
        return _manualTokenResult(true);
      case 'clear-token':
        ctx.ensureActive();
        await _storeManualToken(ctx, null);
        return _manualTokenResult(false);
      default:
        throw CliUsageException(usage);
    }
  }

  static Future<void> _storeManualToken(CliRunContext ctx, String? token) async {
    try {
      await ctx.kernel.setCxstarManualToken(token);
    } catch (_) {
      throw CliException(CliErrorCode.internal, '无法更新本地手工令牌，请检查数据目录。');
    }
  }

  static CliCommandResult _manualTokenResult(bool configured) => CliCommandResult(
    {'manualTokenConfigured': configured, 'scope': 'installation'},
    meta: const {'source': 'local', 'account': null},
  );

  Future<CliCommandResult> _readInteractive(CliRunContext ctx) async {
    const flags = {
      'output-dir', 'force', 'account', 'data-dir', 'assets-dir', 'timeout',
      'json', 'human', 'verbose',
    };
    final args = ctx.options.rest;
    final outputDir = ctx.options.opt('output-dir')?.trim();
    if (args.length != 2 || !_resourceId.hasMatch(args[1]) ||
        ctx.options.flags.keys.any((key) => !flags.contains(key)) ||
        !ctx.options.boolOf('force') || outputDir == null || outputDir.isEmpty ||
        !ctx.inputIsTerminal || ctx.inputLines == null ||
        (ctx.options.has('account') &&
            (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final bookId = args[1];
    final directory = Directory(outputDir);
    final input = StreamIterator<String>(ctx.inputLines!);
    final reader = ctx.kernel.cxstarReaderDataSource;
    final outputPaths = <int, String>{};
    final passwords = <String, String>{};
    var currentPage = 1;
    var lastProgressSaved = false;
    Timer? heartbeat;
    var heartbeatRunning = false;
    var statsRunning = false;
    var stopped = false;
    CxstarReaderContext? sessionContext;
    CxstarReadSession? readSession;
    List<CxstarCatalogNode>? catalog;
    ({int minutes, DateTime updatedAt})? readingStats;

    Future<void> refreshReadingStats() async {
      if (stopped || statsRunning || sessionContext == null) return;
      statsRunning = true;
      try {
        ctx.ensureActive();
        final stats = await ctx.kernel.cxstarDataSource
            .fetchReaderMinutes(sessionContext.token);
        if (stopped) return;
        ctx.ensureActive();
        readingStats = stats;
        ctx.diagnostics.writeln(
          '今日已计阅读 ${stats.minutes} 分钟（更新于 ${stats.updatedAt.toIso8601String()}）',
        );
      } on TimeoutException {
        // The reader is shutting down; ignore a late status response.
      } on CxstarApiException {
        if (!stopped) ctx.log('今日阅读时长暂未更新；保留上次统计。');
      } finally {
        statsRunning = false;
      }
    }

    Future<void> sendHeartbeat() async {
      if (stopped || heartbeatRunning || sessionContext == null) return;
      heartbeatRunning = true;
      try {
        ctx.ensureActive();
        await reader.fetchSession(
          token: sessionContext.token,
          bookId: bookId,
          pinst: sessionContext.pinst,
          page: currentPage,
        );
        unawaited(refreshReadingStats());
      } on TimeoutException {
        // No new heartbeats once the command has timed out.
      } on CxstarApiException {
        if (!stopped) ctx.log('畅想之星阅读心跳失败；后续心跳会重试。');
      } finally {
        heartbeatRunning = false;
      }
    }

    Future<bool> exportPageIfNeeded(int page, File output) async {
      final activeContext = sessionContext!;
      final type = await FileSystemEntity.type(output.path, followLinks: false);
      if (type == FileSystemEntityType.file && outputPaths.containsKey(page)) {
        return false;
      }
      if (type != FileSystemEntityType.notFound) {
        throw CliException(
          CliErrorCode.usage,
          '输出文件已存在，为保护数据不会覆盖：' + output.path,
        );
      }
      final bytes = await reader.fetchPagePdf(
        token: activeContext.token,
        bookId: bookId,
        pinst: activeContext.pinst,
        pageNo: page,
      );
      ctx.ensureActive();
      await directory.create(recursive: true);
      var created = false;
      RandomAccessFile? handle;
      try {
        await output.create(exclusive: true);
        created = true;
        handle = await output.open(mode: FileMode.writeOnly);
        await handle.writeFrom(bytes);
        await handle.flush();
      } on FileSystemException catch (error) {
        if (created) {
          try {
            await output.delete();
          } on FileSystemException {
            // Preserve the original write failure.
          }
        }
        throw CliException(
          CliErrorCode.usage,
          '输出文件已存在或无法写入，为保护数据不会覆盖：' + output.path + ' (' + error.toString() + ')',
        );
      } finally {
        await handle?.close();
      }
      return true;
    }

    Future<void> showPage(int page) async {
      ctx.ensureActive();
      final activeContext = sessionContext!;
      final activeSession = readSession!;
      if (page < 1 || page > activeSession.totalPage) {
        throw CliUsageException(
          '页码超出该书范围（最多 ' + activeSession.totalPage.toString() + ' 页）。',
        );
      }
      final output = File(
        directory.path + Platform.pathSeparator + bookId + '-' + page.toString() + '.pdf',
      );
      final exported = await exportPageIfNeeded(page, output);
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '未收到明确的续读位置保存回执。',
        hint: '请先用 cxstar progress ' + bookId + ' 核对续读位置。',
      );
      var dispatched = false;
      try {
        await reader.saveReadingPosition(
          context: activeContext,
          bookId: bookId,
          page: page,
          session: activeSession,
          beforeWrite: () {
            ctx.beginRemoteWrite(uncertain);
            dispatched = true;
          },
        );
      } on CxstarApiException {
        if (dispatched) throw uncertain;
        rethrow;
      }
      ctx.endRemoteWrite();
      currentPage = page;
      lastProgressSaved = true;
      outputPaths[page] = output.absolute.path;
      passwords[page.toString()] = cxstarPdfPassword(bookId, page);
      final location = '${activeSession.title} 第 $page/${activeSession.totalPage} 页';
      ctx.diagnostics.writeln(
        exported
            ? '已保存 $location：${output.absolute.path}'
            : '$location（已导出）：${output.absolute.path}',
      );
    }

    Future<void> showCatalog() async {
      try {
        final entries = catalog ??= await reader.fetchCatalog(
          token: sessionContext!.token,
          bookId: bookId,
        );
        ctx.ensureActive();
        if (entries.isEmpty) {
          ctx.diagnostics.writeln('这本书没有可用目录，可用 goto PAGE 跳页。');
          return;
        }
        void printNode(CxstarCatalogNode node, String indent) {
          final target = node.jumpable && node.page <= readSession!.totalPage
              ? '（goto ${node.page}）' : '';
          ctx.diagnostics.writeln('$indent${node.title}$target');
          for (final child in node.children) {
            printNode(child, '$indent  ');
          }
        }

        for (final entry in entries) {
          printNode(entry, '');
        }
      } on CxstarApiException {
        ctx.diagnostics.writeln('暂未取到目录，可继续翻页或稍后重试 catalog。');
      }
    }

    try {
      sessionContext = await ctx.kernel.cxstarReaderContext(account: account);
      readSession = await reader.fetchSession(
        token: sessionContext.token,
        bookId: bookId,
        pinst: sessionContext.pinst,
      );
      if (readSession.totalPage < 1) {
        throw const CxstarApiException('无法确认该书总页数，未导出正文。');
      }
      final resume = await reader.fetchProgress(
        token: sessionContext.token,
        bookId: bookId,
      );
      currentPage = (resume ?? 1).clamp(1, readSession.totalPage);
      ctx.diagnostics.writeln(
        '开始阅读 ' + readSession.title + '，共 ' + readSession.totalPage.toString() +
            ' 页；输入 next / prev / catalog / goto PAGE / quit。平台可能记录阅读时长。',
      );
      unawaited(refreshReadingStats());
      await showPage(currentPage);
      heartbeat = Timer.periodic(cxstarReaderHeartbeat, (_) {
        unawaited(sendHeartbeat());
      });

      while (true) {
        ctx.ensureActive();
        final hasInput = await Future.any<bool>([
          input.moveNext(),
          ctx.whenTimedOut.then((_) => throw TimeoutException('Command timed out')),
        ]);
        if (!hasInput) break;
        final line = input.current.trim();
        if (line == 'quit') break;
        if (line == 'next') {
          if (currentPage >= readSession.totalPage) {
            ctx.diagnostics.writeln('已到最后一页。');
            continue;
          }
          await showPage(currentPage + 1);
        } else if (line == 'prev') {
          if (currentPage <= 1) {
            ctx.diagnostics.writeln('已到第一页。');
            continue;
          }
          await showPage(currentPage - 1);
        } else if (line == 'catalog') {
          await showCatalog();
        } else if (line.startsWith('goto ')) {
          final page = int.tryParse(line.substring(5).trim());
          if (page == null) {
            ctx.diagnostics.writeln('用法：goto PAGE（正整数）。');
            continue;
          }
          if (page < 1 || page > readSession.totalPage) {
            ctx.diagnostics.writeln('页码超出该书范围（1–${readSession.totalPage}）。');
            continue;
          }
          await showPage(page);
        } else {
          throw CliUsageException(
            '不认识的阅读命令：' + line + '。可用 next / prev / catalog / goto PAGE / quit。',
          );
        }
      }
      return CliCommandResult(
        {
          'bookId': bookId,
          'title': readSession.title,
          'totalPages': readSession.totalPage,
          'pages': outputPaths.keys.toList(),
          'files': {for (final entry in outputPaths.entries) '${entry.key}': entry.value},
          'openPasswords': passwords,
          'lastPage': currentPage,
          'progressSaved': lastProgressSaved,
          'todayReadMinutes': readingStats?.minutes,
          'readingStatsUpdatedAt': readingStats?.updatedAt.toUtc().toIso8601String(),
          'heartbeatStarted': true,
          'heartbeatStopped': true,
          'outputDir': directory.absolute.path,
        },
        meta: {'source': 'network', 'personal': true, 'account': account},
      );
    } on CxstarApiException {
      throw CliException(CliErrorCode.network, '畅想之星暂时无法完成在线阅读，请稍后重试。');
    } finally {
      stopped = true;
      heartbeat?.cancel();
      await input.cancel();
    }
  }

  Future<CliCommandResult> _exportPage(CliRunContext ctx) async {
    const flags = {
      'output', 'force', 'account', 'data-dir', 'assets-dir', 'timeout', 'json',
      'human', 'verbose', 'format',
    };
    final args = ctx.options.rest;
    final outputPath = ctx.options.opt('output')?.trim();
    if (args.length != 3 || !_resourceId.hasMatch(args[1]) ||
        ctx.options.flags.keys.any((key) => !flags.contains(key)) ||
        !ctx.options.boolOf('force') || outputPath == null || outputPath.isEmpty ||
        (ctx.options.has('account') &&
            (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    final page = int.tryParse(args[2]);
    if (page == null || page < 1 || page > 2147483647) {
      throw CliUsageException('PAGE 必须是有效的正整数。');
    }
    final format = ctx.options.opt('format')?.trim().toLowerCase() ?? 'pdf';
    if (format != 'pdf' && format != 'png') {
      throw CliUsageException('--format 只接受 pdf 或 png。');
    }
    final asPng = format == 'png';
    final output = File(outputPath);
    if (await FileSystemEntity.type(output.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw CliUsageException('输出文件已存在，为保护数据不会覆盖：$outputPath');
    }
    if (asPng) await configureCliPdfium();
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final session = await ctx.kernel.cxstarReaderContext(account: account);
    ctx.ensureActive();
    try {
      final reader = ctx.kernel.cxstarReaderDataSource;
      final readSession = await reader.fetchSession(
        token: session.token,
        bookId: args[1],
        pinst: session.pinst,
        page: page,
      );
      if (readSession.totalPage < 1) {
        throw const CxstarApiException('无法确认该书总页数，未导出正文。');
      }
      if (page > readSession.totalPage) {
        throw CliUsageException(
          'PAGE 超出该书页数（最多 ${readSession.totalPage} 页）。',
        );
      }
      ctx.ensureActive();
      final pdfBytes = await reader.fetchPagePdf(
        token: session.token,
        bookId: args[1],
        pinst: session.pinst,
        pageNo: page,
      );
      ctx.ensureActive();
      final bytes = asPng
          ? await _renderPagePng(pdfBytes, bookId: args[1], pageNo: page)
          : pdfBytes;
      ctx.ensureActive();
      try {
        await output.parent.create(recursive: true);
      } on FileSystemException catch (error) {
        throw CliException(CliErrorCode.usage, '无法创建输出目录：$error');
      }
      RandomAccessFile? handle;
      var created = false;
      try {
        await output.create(exclusive: true);
        created = true;
        handle = await output.open(mode: FileMode.writeOnly);
        await handle.writeFrom(bytes);
        await handle.flush();
      } on FileSystemException catch (error) {
        if (created) {
          try {
            await output.delete();
          } on FileSystemException {
            // Preserve the original write failure; never touch an uncreated path.
          }
        }
        throw CliException(
          CliErrorCode.usage,
          '输出文件已存在或无法写入，为保护数据不会覆盖：$outputPath ($error)',
        );
      } finally {
        await handle?.close();
      }
      final password = asPng ? null : cxstarPdfPassword(args[1], page);
      return CliCommandResult(
        {
          'bookId': args[1],
          'title': readSession.title,
          'page': page,
          'totalPages': readSession.totalPage,
          'path': output.absolute.path,
          'sizeInBytes': bytes.length,
          'format': format,
          'encrypted': !asPng,
          'openPassword': ?password,
          'heartbeatStarted': false,
          'progressSaved': false,
        },
        meta: {'source': 'network', 'personal': true, 'account': account},
        human:
            '已导出第 $page/${readSession.totalPage} 页 ${format.toUpperCase()}：${output.absolute.path}'
            '${password == null ? '' : '\n口令：$password'}',
      );
    } on CxstarApiException {
      throw CliException(CliErrorCode.network, '畅想之星暂时无法返回该书正文，请稍后重试。');
    }
  }

  Future<Uint8List> _renderPagePng(
    Uint8List bytes, {
    required String bookId,
    required int pageNo,
  }) async {
    try {
      return await renderCxstarPagePng(bytes, bookId: bookId, pageNo: pageNo);
    } on Exception {
      throw CliException(CliErrorCode.network, '无法打开或渲染畅想之星返回的正文。');
    }
  }

  Future<CliCommandResult> _setProgress(CliRunContext ctx) async {
    final args = ctx.options.rest;
    const flags = {
      'force', 'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    if (args.length != 3 || !_resourceId.hasMatch(args[1]) ||
        !ctx.options.boolOf('force') ||
        ctx.options.flags.keys.any((key) => !flags.contains(key)) ||
        (ctx.options.has('account') &&
            (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    final page = int.tryParse(args[2]);
    if (page == null || page < 1 || page > 2147483647) {
      throw CliUsageException('PAGE 必须是有效的正整数。');
    }
    final bookId = args[1];
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final session = await ctx.kernel.cxstarReaderContext(
      account: account, allowManualToken: false,
    );
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      '未收到明确的续读位置保存回执。',
      hint: '请先用 cxstar progress 核对续读位置。',
    );
    var dispatched = false;
    ctx.ensureActive();
    try {
      await ctx.kernel.cxstarReaderDataSource.saveReadingPosition(
        context: session, bookId: bookId, page: page,
        beforeWrite: () {
          ctx.beginRemoteWrite(uncertain);
          dispatched = true;
        },
      );
    } on RangeError catch (error) {
      if (dispatched) throw uncertain;
      throw CliUsageException('PAGE 超出该书页数（最多 ${error.end} 页）。');
    } on CxstarApiException {
      if (dispatched) throw uncertain;
      throw CliException(CliErrorCode.network, '未能开启可用于保存续读位置的阅读会话。');
    }
    ctx.endRemoteWrite();
    return CliCommandResult(
      {'bookId': bookId, 'page': page, 'saved': true},
      meta: {'source': 'network', 'personal': true, 'account': account},
      human: '已将续读位置保存为第 $page 页。',
    );
  }

  static final _resourceId = RegExp(r'^[A-Za-z0-9_-]+$');

  static Map<String, Object?> _catalogEntry(CxstarCatalogNode node) => {
    'title': node.title,
    'page': node.page,
    'jumpable': node.jumpable,
    'children': node.children.map(_catalogEntry).toList(),
  };

  static Map<String, Object?> _report(CxstarBookReport report) => {
    'title': report.title,
    'startReadTime': report.startReadTime,
    'endReadTime': report.endReadTime,
    'finishReadTime': report.finishReadTime,
    'readMinutes': report.readMinutes,
    'readDays': report.readDays,
    'readNo': report.readNo,
    'finishReadNo': report.finishReadNo,
    'longestMinutes': report.longestMinutes,
    'longestDate': report.longestDate,
    'noteCount': report.noteCount,
    'finished': report.finished,
  };

  static Map<String, Object?> _category(CxstarCategoryNode node) => {
    'id': node.id,
    'name': node.name,
    'total': node.total,
    'children': node.children.map(_category).toList(),
  };

  static Map<String, Object?> _book(CxstarBook book) => {
    'id': book.id,
    'title': book.title,
    'author': book.author,
    'cover': book.cover,
    'publisher': book.publisher,
    'publishDate': book.publishDate,
    'intro': book.intro,
    'isbn': book.isbn,
    'readNum': book.readNum,
  };

  Future<CliCommandResult> _overview(CliRunContext ctx, String account) async {
    final overview = await ctx.kernel.cxstarOverview(account: account);
    return CliCommandResult({
      'user': {
        'displayName': overview.user.displayName,
        'schoolName': overview.user.schoolName,
      },
      'personal': overview.personal,
      'source': overview.source.name,
      'fallbackNote': overview.fallbackNote,
      'summary': {
        'readCount': overview.summary.readCount,
        'finishCount': overview.summary.finishCount,
        'noteCount': overview.summary.noteCount,
        'commentCount': overview.summary.commentCount,
        'readMinutes': overview.summary.readMinutes,
        'todayReadMinutes': overview.summary.todayReadMinutes,
        'level': overview.summary.level,
      },
      'records': [
        for (final record in overview.records)
          {
            'id': record.id,
            'bookId': record.bookId,
            'title': record.title,
            'author': record.author,
            'publisher': record.publisher,
            'readingTime': record.readingTime,
            'finished': record.ifReadFinish,
          },
      ],
    }, meta: {'source': 'network', 'personal': overview.personal});
  }
}
