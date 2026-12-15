import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/cli_pdfium.dart';
import 'package:smarter_jxufe/cli/commands/cxstar_text.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_bookshelf.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_page_document.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_book_report.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_shelf.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_exception.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _CxstarPageRenderException extends AppException {
  const _CxstarPageRenderException() : super('无法渲染畅想之星书页。');
}

/// The GUI's 畅想之星 overview, bookshelf, and reading position.
class CxstarCommand extends CliCommand {
  @override
  String get name => 'cxstar';

  @override
  String get summary => '查看畅想之星阅读统计、在线书架和续读位置，或管理个人会话与手工令牌';

  @override
  String get usage =>
      'sjxufe cxstar [overview|categories|hot-search|books [CATEGORY_ID]|search KEYWORD|catalog BOOK_ID|progress BOOK_ID|report BOOK_ID] [--page N] [--account ID]\n'
      '  overview --with-reports  附加同一个人会话的逐书报告，并据此判定是否读完。\n'
      'sjxufe cxstar overview-report BOOK_ID [--account ID]\n'
      '  仅查看本人阅读总览中已有书目的逐书报告，不读取任意书号。\n'
      '  overview 和 screen 无本地账号时仍尝试手工令牌或校园网公用会话；个人学分需登录。\n'
      '  书架、目录与续读位置无本地账号时可用手工配置的个人令牌；不接受公用会话。\n'
      '  books 不传分类时读取 GUI 书架的默认分类；books 0 读取全库。\n'
      '  books [CATEGORY_ID] --shelf-group clc|subject|college  核对该组可见的根分类或直属子分类；省略 ID 时读取首个根分类。\n'
      'sjxufe cxstar screen [--account ID] [--show-sensitive --force]\n'
      '  分区读取畅想之星统计、阅读报告和学分平台认定明细；不启动阅读会话。\n'
      'sjxufe cxstar session [status|set-token|clear-token]\n'
      '  手工回退对本安装生效，不接受 --account；status 仅检查本地配置，set-token 只从 stdin 读令牌。\n'
      'sjxufe cxstar session renew [--account ID]\n'
      'sjxufe cxstar page BOOK_ID PAGE --output PATH --force [--format pdf|png] [--account ID]\n'
      '  page 会开启一次阅读会话（可能记入阅读时长），不发送定时心跳或保存续读位；不会覆盖已有文件。默认导出加密 PDF 并返回口令，PNG 需要本机 PDFium。\n'
      '  page 和 read 无本地账号时也可用手工配置的个人令牌；不接受公用会话。\n'
      'sjxufe cxstar set-progress BOOK_ID PAGE --force [--account ID]\n'
      '  set-progress 会开启一次个人阅读会话（可能记入阅读记录），不取正文、不发送定时心跳。\n'
      'sjxufe cxstar read BOOK_ID --output-dir DIR --force [--format pdf|png] [--stdin] [--account ID]\n'
      '  在交互式终端输入命令；管道或重定向须显式加 --stdin，每行一条。\n'
      '  命令 next / prev / catalog / goto PAGE / status / retry / quit；quit 或 stdin 关闭后停止。\n'
      '  默认保存加密 PDF；PNG 需要本机 PDFium，保存的是可直接查看的图片。\n'
      '  成功切换到不同页时保存续读位；打开起始页不改续读位。每 60 秒发一次阅读心跳，可能计入阅读时长。\n'
      '  今日已计阅读分钟数和更新时间在会话中写 stderr，最后一次成功取数也随 JSON 返回。';

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest) {
    ['session'] || ['session', 'status'] => CliCachedMode.readOnly,
    ['session', 'renew' || 'set-token' || 'clear-token'] => CliCachedMode.writes,
    _ => super.cachedModeFor(options),
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final result = await _execute(ctx);
    if (result.human != null || ctx.options.boolOf('json')) return result;
    final args = ctx.options.rest;
    final view = args.isEmpty ? 'overview' : args.first;
    final human = cxstarText(view, result.data);
    final overview = switch (view) {
      'overview' => result.data,
      'screen' => (result.data['overview'] as Map)['data'],
      _ => null,
    };
    return CliCommandResult(
      result.data,
      meta: result.meta,
      human: overview is Map
          ? '$human\n\n${_sessionPanelText(overview['sessionPanel'] as Map)}'
          : human,
    );
  }

  static String _sessionPanelText(Map panel) {
    final actions = panel['actions'] as Map;
    return [
      '阅读会话 · ${panel['accountLabel']}',
      if (panel['renewalNote'] case final String note) note,
      "${actions['renew']}：sjxufe cxstar session renew [--account ID]（需本机保存账号）",
      "${actions['setToken']}：sjxufe cxstar session set-token",
      if (actions['clearToken'] case final String label)
        '$label：sjxufe cxstar session clear-token',
    ].join('\n');
  }

  Future<CliCommandResult> _execute(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final view = args.isEmpty ? 'overview' : args.first;
    if (view != 'overview' && ctx.options.has('with-reports')) {
      throw CliUsageException('--with-reports 只能用于 cxstar overview。');
    }
    final shelfGroup = ctx.options.opt('shelf-group');
    if (ctx.options.has('shelf-group') &&
        (view != 'books' || !cxstarCategoryGroupLabels.containsKey(shelfGroup))) {
      throw CliUsageException('--shelf-group 仅用于 books，取值为 clc、subject 或 college。');
    }
    if (view == 'read') return _readInteractive(ctx);
    if (ctx.options.has('stdin')) throw CliUsageException(usage);
    if (view == 'session') return _session(ctx);
    if (view == 'page') return _exportPage(ctx);
    if (view == 'set-progress') return _setProgress(ctx);
    if (ctx.options.has('show-sensitive') &&
        (!const {'screen'}.contains(view) ||
            !ctx.options.boolOf('show-sensitive') || !ctx.options.boolOf('force'))) {
      throw CliUsageException('cxstar 屏幕的学分平台身份信息须同时确认并核验账号。', hint: usage);
    }
    if (ctx.options.boolOf('force') != ctx.options.boolOf('show-sensitive')) {
      throw CliUsageException('cxstar --force 仅可与 screen --show-sensitive 配合。', hint: usage);
    }
    final paged = view == 'books' || view == 'search';
    final bookView = const {'catalog', 'progress', 'report', 'overview-report'}.contains(view);
    final defaultShelf = view == 'books' && args.length == 1;
    if (paged || bookView) {
      if (!defaultShelf &&
          (args.length != 2 || args[1].trim().isEmpty ||
              (view != 'search' && !isCxstarResourceId(args[1])) ||
              (bookView && ctx.options.has('page')))) {
        throw CliUsageException(usage);
      }
    } else if (args.length > 1 ||
        !const {'overview', 'screen', 'categories', 'hot-search'}.contains(view) ||
        ctx.options.has('page')) {
      throw CliUsageException(usage);
    }
    final page = ctx.options.has('page') ? ctx.options.intOpt('page') : 1;
    if (page == null || page < 1 || page > 2147483647) {
      throw CliUsageException('--page 必须是有效的正整数。');
    }
    final allowsGuest = view == 'overview' || view == 'screen';
    final allowsManualOnly = const {
      'categories', 'hot-search', 'books', 'search', 'catalog', 'progress',
      'overview-report',
    }.contains(view);
    final account = await _resolveCxstarAccount(
      ctx, allowGuest: allowsGuest, allowManualOnly: allowsManualOnly,
    );
    try {
      if (view == 'overview') {
        return await _overview(ctx, account, withReports: ctx.options.boolOf('with-reports'));
      }
      if (view == 'screen') return await _screen(ctx, account);
      if (view == 'overview-report') return await _overviewReport(ctx, account, args[1]);
      final session = await ctx.kernel.cxstarReaderContext(account: account);
      const meta = {'source': 'network', 'personal': true};
      switch (view) {
        case 'categories':
          final categories = await ctx.kernel.cxstarBookshelf(session).categories();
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
          final panel = await ctx.kernel.cxstarBookshelf(session).hotSearch();
          return CliCommandResult({
            'keywords': panel.keywords,
            'title': CxstarHotSearchPanel.title,
            'emptyText': panel.emptyText,
            'guidance': CxstarHotSearchPanel.guidance,
            'suggestions': [
              for (final keyword in panel.keywords)
                {'keyword': keyword, 'argv': ['cxstar', 'search', '--', keyword]},
            ],
          }, meta: meta, human: [
            CxstarHotSearchPanel.title,
            if (panel.emptyText case final message?) message else ...panel.keywords,
            CxstarHotSearchPanel.guidance,
          ].join('\n'));
        case 'catalog':
          final reader = ctx.kernel.cxstarReaderDataSource;
          final entries = await reader.fetchCatalog(
            token: session.token, bookId: args[1],
          );
          final menu = CxstarCatalogMenu(entries);
          var navigationLastPage = 0;
          if (menu.rows.isNotEmpty) {
            ctx.ensureActive();
            final opened = await reader.openReading(
              context: session, bookId: args[1],
            );
            navigationLastPage = opened.paging.navigationLastPage;
          }
          final human = menu.emptyNote ?? menu.rows
              .map((row) => '${row.title} · ${row.pageLabel}').join('\n');
          return CliCommandResult({
            'bookId': args[1],
            'entries': [
              for (final entry in entries) _catalogEntry(entry, navigationLastPage),
            ],
            'display': {
              'rows': [
                for (final row in menu.rows)
                  {
                    'title': row.title,
                    'page': row.page,
                    'pageLabel': row.pageLabel,
                    'jumpable': row.canJumpWithin(navigationLastPage),
                  },
              ],
              'emptyNote': menu.emptyNote,
            },
          }, meta: meta, human: human);
        case 'progress':
          final resumePage = await ctx.kernel.cxstarReaderDataSource.fetchProgressOrThrow(
            token: session.token, bookId: args[1],
          );
          return CliCommandResult({'bookId': args[1], 'page': resumePage}, meta: meta);
        case 'report':
          final report = await ctx.kernel.cxstarDataSource.fetchBookReport(session.token, args[1]);
          return CliCommandResult({
            'bookId': args[1],
            'report': report == null ? null : _report(report),
          }, meta: meta);
        default:
          final bookshelf = ctx.kernel.cxstarBookshelf(session);
          String? selectedId;
          CxstarCategoryGroup? selectedGroup;
          CxstarShelfSelection? selection;
          if (defaultShelf || shelfGroup != null) {
            final categories = await bookshelf.categories();
            ctx.ensureActive();
            final browse = CxstarBookshelf.selectBrowse(
              categories, groupKey: shelfGroup,
              categoryId: defaultShelf ? null : args[1],
            );
            selectedGroup = browse.group;
            selection = browse.selection;
            selectedId = selection?.child?.id ?? selection?.root.id;
          } else if (view == 'books') {
            selectedId = args[1];
          }
          final (:categoryId, :keyword, :result) = await bookshelf.books(
            selectedId: selectedId,
            page: page,
            keyword: view == 'search' ? args[1] : '',
          );
          final emptyReason = result.emptyReason(keyword: keyword);
          final child = selection?.child;
          // A raw category ID deliberately skips discovery, so its label is
          // unknown. Don't describe that query as the whole bookshelf.
          final resultTitle = keyword.isNotEmpty || categoryId == '0' || selection != null
              ? cxstarShelfResultTitle(
                  total: result.total,
                  keyword: keyword,
                  categoryName: child?.name ?? selection?.root.name,
                )
              : null;
          return CliCommandResult({
            'categoryId': categoryId,
            'resultTitle': resultTitle,
            if (selectedGroup != null)
              'group': {'key': selectedGroup.key, 'label': selectedGroup.label},
            if (selection != null)
              'selection': {
                'root': {'id': selection.root.id, 'name': selection.root.name},
                'child': child == null ? null : {'id': child.id, 'name': child.name},
                'title': resultTitle,
              },
            'keyword': keyword,
            'page': result.page,
            'size': result.size,
            'total': result.total,
            'hasMore': result.hasMore,
            'emptyReason': emptyReason?.code,
            'emptyText': emptyReason?.text,
            'books': [for (final book in result.books) _book(book)],
          }, meta: meta);
      }
    } on CxstarShelfSelectionException catch (e) {
      throw CliException(CliErrorCode.unavailable, e.message, details: e.details);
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
      'json', 'human', 'verbose', 'stdin', 'format',
    };
    final args = ctx.options.rest;
    final outputDir = ctx.options.opt('output-dir')?.trim();
    final piped = ctx.options.boolOf('stdin');
    if (args.length != 2 || !isCxstarResourceId(args[1]) ||
        ctx.options.flags.keys.any((key) => !flags.contains(key)) ||
        !ctx.options.boolOf('force') || outputDir == null || outputDir.isEmpty ||
        ctx.inputLines == null ||
        (ctx.options.has('stdin') && !piped) ||
        ctx.inputIsTerminal == piped ||
        (ctx.options.has('account') &&
            (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    final format = _pageFormat(ctx.options);
    final asPng = format == 'png';
    if (asPng) await configureCliPdfium();
    final account = await _resolveCxstarAccount(ctx, allowManualOnly: true);
    final bookId = args[1];
    final directory = Directory(outputDir);
    final input = StreamIterator<String>(ctx.inputLines!);
    final reader = ctx.kernel.cxstarReaderDataSource;
    final outputPaths = <int, String>{};
    final passwords = <String, String>{};
    var currentPage = 1;
    int? failedPage;
    var lastProgressSaved = false;
    var progressStatus = 'not_attempted';
    int? unconfirmedProgressPage;
    String? progressWarning;
    Timer? heartbeat;
    var heartbeatRunning = false;
    var statsRunning = false;
    var stopped = false;
    CxstarReaderContext? sessionContext;
    CxstarReadSession? readSession;
    late final CxstarReaderPaging paging;
    List<CxstarCatalogNode>? catalog;
    ({int minutes, DateTime updatedAt})? readingStats;

    CxstarReaderStatus currentStatus() => CxstarReaderStatus(
      page: currentPage,
      totalPages: paging.totalPages,
      navigationLastPage: paging.navigationLastPage,
      creditedTime: readingStats,
    );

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
      final pdf = await reader.fetchPagePdf(
        token: activeContext.token,
        bookId: bookId,
        pinst: activeContext.pinst,
        pageNo: page,
      );
      ctx.ensureActive();
      final bytes = asPng
          ? await _renderPagePng(pdf, bookId: bookId, pageNo: page)
          : pdf;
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
      if (!cxstarCanNavigateTo(page, paging.navigationLastPage)) {
        throw CliUsageException(
          '页码超出本次可导航范围（1–${paging.navigationLastPage}）。',
        );
      }
      final output = File(
        '${directory.path}${Platform.pathSeparator}$bookId-$page.$format',
      );
      final bool exported;
      try {
        exported = await exportPageIfNeeded(page, output);
      } on CxstarApiException {
        ctx.ensureActive();
        failedPage = page;
        ctx.diagnostics.writeln('第 $page 页未取到；输入 retry 重试，或继续导航。');
        return;
      } on _CxstarPageRenderException {
        ctx.ensureActive();
        failedPage = page;
        ctx.diagnostics.writeln('第 $page 页无法渲染；输入 retry 重试，或继续导航。');
        return;
      }
      final changedPage = page != currentPage;
      failedPage = null;
      currentPage = page;
      outputPaths[page] = output.absolute.path;
      if (!asPng) passwords[page.toString()] = cxstarPdfPassword(bookId, page);
      if (changedPage) {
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
          ctx.ensureActive();
          ctx.endRemoteWrite();
          lastProgressSaved = true;
          progressStatus = 'saved';
          // A later explicit navigation with a confirmed receipt supersedes
          // the earlier uncertain position. Same-page visits never resend it.
          unconfirmedProgressPage = null;
          progressWarning = null;
        } on CxstarApiException {
          // Do not clear the in-flight guard after the command timed out.
          ctx.ensureActive();
          ctx.endRemoteWrite();
          lastProgressSaved = false;
          progressStatus = dispatched ? 'unknown' : 'not_saved';
          if (dispatched) unconfirmedProgressPage = page;
          progressWarning = '第 $page 页续读位置未确认；已导出的书页可继续阅读。'
              '请先用 cxstar progress $bookId 核对；不会自动重发，retry 只重试取页。'
              '后续明确导航到不同页会保存新位置，成功回执将取代此前未确认状态。';
          ctx.diagnostics.writeln(progressWarning);
        }
      }
      final total = paging.totalPages;
      final location = '${activeSession.title} 第 $page${total == null ? '' : '/$total'} 页';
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
        final menu = CxstarCatalogMenu(entries);
        if (menu.rows.isEmpty) {
          ctx.diagnostics.writeln('这本书没有可用目录，可用 goto PAGE 跳页。');
          return;
        }
        void printRow(CxstarCatalogNode row, [String indent = '']) {
          final target = row.canJumpWithin(paging.navigationLastPage)
              ? 'goto ${row.page}' : row.pageLabel;
          ctx.diagnostics.writeln('$indent${row.title}（$target）');
        }

        void printDescendants(CxstarCatalogNode row, String indent) {
          for (final child in row.children) {
            printRow(child, indent);
            printDescendants(child, '$indent  ');
          }
        }

        for (final entry in entries) {
          printRow(entry);
          for (final child in entry.children) {
            printRow(child);
            printDescendants(child, '  ');
          }
        }
      } on CxstarApiException {
        ctx.diagnostics.writeln('${CxstarCatalogMenu.unavailableNote} 输入 catalog 重试。');
      }
    }

    try {
      sessionContext = await ctx.kernel.cxstarReaderContext(account: account);
      final opened = await reader.openReading(
        context: sessionContext,
        bookId: bookId,
      );
      readSession = opened.session;
      paging = opened.paging;
      currentPage = paging.initialPage;
      final resumeWarning = opened.resumeStatus.warning;
      if (resumeWarning != null) ctx.diagnostics.writeln(resumeWarning);
      final total = paging.totalPages;
      final rangeLabel = total == null
          ? '总页数未知，本次可导航至第 ${paging.navigationLastPage} 页'
          : '共 $total 页';
      ctx.diagnostics.writeln(
        '开始阅读 ${readSession.title}，$rangeLabel；'
        '输入 next / prev / catalog / goto PAGE / status / retry / quit。平台可能记录阅读时长。',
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
          if (!currentStatus().canGoNext) {
            ctx.diagnostics.writeln(total == null
                ? '已到本次可导航的最后一页（总页数未知）。'
                : '已到最后一页。');
            continue;
          }
          await showPage(currentPage + 1);
        } else if (line == 'prev') {
          if (!currentStatus().canGoPrevious) {
            ctx.diagnostics.writeln('已到第一页。');
            continue;
          }
          await showPage(currentPage - 1);
        } else if (line == 'catalog') {
          await showCatalog();
        } else if (line == 'status') {
          final status = currentStatus();
          ctx.diagnostics.writeln(
            '阅读状态：${status.pageLabel} · ${status.todayLabel}',
          );
        } else if (line == 'retry') {
          final page = failedPage;
          if (page == null) {
            ctx.diagnostics.writeln('没有需要重试的书页。');
          } else {
            await showPage(page);
          }
        } else if (line.startsWith('goto ')) {
          final page = int.tryParse(line.substring(5).trim());
          if (page == null) {
            ctx.diagnostics.writeln('用法：goto PAGE（正整数）。');
            continue;
          }
          if (!cxstarCanNavigateTo(page, paging.navigationLastPage)) {
            final scope = total == null ? '本次可导航' : '该书';
            ctx.diagnostics.writeln('页码超出$scope范围（1–${paging.navigationLastPage}）。');
            continue;
          }
          await showPage(page);
        } else {
          throw CliUsageException(
            '不认识的阅读命令：' + line + '。可用 next / prev / catalog / goto PAGE / status / retry / quit。',
          );
        }
      }
      if (outputPaths.isEmpty && failedPage != null) {
        throw const CxstarApiException('本次阅读未成功取到书页。');
      }
      final status = currentStatus();
      return CliCommandResult(
        {
          'bookId': bookId,
          'title': readSession.title,
          'totalPages': total,
          if (total == null) 'navigationLastPage': paging.navigationLastPage,
          'format': format,
          'pages': outputPaths.keys.toList(),
          'files': {for (final entry in outputPaths.entries) '${entry.key}': entry.value},
          if (!asPng) 'openPasswords': passwords,
          'lastPage': currentPage,
          if (failedPage != null) 'failedPage': failedPage,
          'resumeStatus': opened.resumeStatus.code,
          'resumeWarning': resumeWarning,
          'progressSaved': lastProgressSaved,
          'progressStatus': progressStatus,
          'unconfirmedProgressPage': unconfirmedProgressPage,
          'progressWarning': progressWarning,
          'todayReadMinutes': readingStats?.minutes,
          'readingStatsUpdatedAt': readingStats?.updatedAt.toUtc().toIso8601String(),
          'readerStatus': {
            'pageLabel': status.pageLabel,
            'todayLabel': status.todayLabel,
            'canGoPrevious': status.canGoPrevious,
            'canGoNext': status.canGoNext,
          },
          'heartbeatStarted': true,
          'heartbeatStopped': true,
          'outputDir': directory.absolute.path,
        },
        meta: {
          'source': 'network', 'personal': true,
          'account': account.isEmpty ? null : account,
        },
      );
    } on CxstarApiException {
      throw CliException(CliErrorCode.network, '畅想之星暂时无法完成在线阅读，请稍后重试。');
    } finally {
      stopped = true;
      heartbeat?.cancel();
      await input.cancel();
    }
  }

  Future<String> _resolveCxstarAccount(
    CliRunContext ctx, {
    bool allowGuest = false,
    required bool allowManualOnly,
  }) async {
    final explicit = ctx.options.opt('account');
    if (ctx.options.has('account') && (explicit?.trim().isEmpty ?? true)) {
      throw CliUsageException('--account 必须指定已保存的账号。', hint: usage);
    }
    final account = await ctx.kernel.resolveAccount(explicit: explicit);
    if (account.isEmpty && !allowGuest &&
        (!allowManualOnly || !await ctx.kernel.cxstarManualTokenConfigured())) {
      throw CliException(
        CliErrorCode.notLoggedIn,
        allowManualOnly ? '请先登录或配置畅想之星个人令牌。' : '请先登录。',
      );
    }
    if (account.isNotEmpty && await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
  }

  Future<CliCommandResult> _exportPage(CliRunContext ctx) async {
    const flags = {
      'output', 'force', 'account', 'data-dir', 'assets-dir', 'timeout', 'json',
      'human', 'verbose', 'format',
    };
    final args = ctx.options.rest;
    final outputPath = ctx.options.opt('output')?.trim();
    if (args.length != 3 || !isCxstarResourceId(args[1]) ||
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
    final format = _pageFormat(ctx.options);
    final asPng = format == 'png';
    final output = File(outputPath);
    if (await FileSystemEntity.type(output.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw CliUsageException('输出文件已存在，为保护数据不会覆盖：$outputPath');
    }
    if (asPng) await configureCliPdfium();
    final account = await _resolveCxstarAccount(ctx, allowManualOnly: true);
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
        meta: {
          'source': 'network', 'personal': true,
          'account': account.isEmpty ? null : account,
        },
        human:
            '已导出第 $page/${readSession.totalPage} 页 ${format.toUpperCase()}：${output.absolute.path}'
            '${password == null ? '' : '\n口令：$password'}',
      );
    } on CxstarApiException {
      throw CliException(CliErrorCode.network, '畅想之星暂时无法返回该书正文，请稍后重试。');
    } on _CxstarPageRenderException {
      throw CliException(CliErrorCode.network, '无法打开或渲染畅想之星返回的正文。');
    }
  }

  static String _pageFormat(CliOptions options) {
    final format = options.opt('format')?.trim().toLowerCase() ?? 'pdf';
    if (format != 'pdf' && format != 'png') {
      throw CliUsageException('--format 只接受 pdf 或 png。');
    }
    return format;
  }

  Future<Uint8List> _renderPagePng(
    Uint8List bytes, {
    required String bookId,
    required int pageNo,
  }) async {
    try {
      return await renderCxstarPagePng(bytes, bookId: bookId, pageNo: pageNo);
    } on Exception {
      throw const _CxstarPageRenderException();
    }
  }

  Future<CliCommandResult> _setProgress(CliRunContext ctx) async {
    final args = ctx.options.rest;
    const flags = {
      'force', 'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    if (args.length != 3 || !isCxstarResourceId(args[1]) ||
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

  static Map<String, Object?> _catalogEntry(
    CxstarCatalogNode node, int navigationLastPage,
  ) => {
    'title': node.title,
    'page': node.page,
    'jumpable': node.canJumpWithin(navigationLastPage),
    'children': [
      for (final child in node.children) _catalogEntry(child, navigationLastPage),
    ],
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
    'display': {
      'readDuration': report.readDurationText,
      'readDays': report.readDaysText,
      'readCount': report.readCountText,
      'firstRead': report.firstReadText,
      'lastRead': report.lastReadText,
      'completion': report.completionText,
      'longestRead': report.longestReadText,
      'noteCount': report.noteCountText,
      'recordSummary': report.recordSummaryText,
      'durationPrecision': CxstarBookReport.durationPrecision,
      'durationNote': CxstarBookReport.durationNote,
    },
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
    'displaySubtitle': book.displaySubtitle,
    'canOpenReader': book.canOpenReader,
    'cover': book.cover,
    'publisher': book.publisher,
    'publishDate': book.publishDate,
    'intro': book.intro,
    'isbn': book.isbn,
    'readNum': book.readNum,
  };

  Future<CliCommandResult> _screen(CliRunContext ctx, String account) async {
    final overview = await _screenPanel(ctx, '畅想之星统计', () async {
      final result = await _overview(ctx, account, withReports: true);
      return (status: 'ok', data: result.data);
    });
    const creditLabel = '学分平台经典阅读明细';
    final credit = account.isEmpty
        ? _screenError(creditLabel, CliErrorCode.notLoggedIn)
        : await _screenPanel(ctx, creditLabel, () async {
            final repository = await ctx.kernel.readCreditRepository(account: account);
            final detail = await repository.fetchDetail(account, ReadCreditKind.classic);
            final showSensitive = ctx.options.boolOf('show-sensitive');
            if (showSensitive && !readCreditIdentityMatches(detail, account)) {
              throw const ReadCreditIdentityMismatchException();
            }
            return (
              status: detail.isEmpty ? 'empty' : 'ok',
              data: readCreditDetailJson(detail, showSensitive: showSensitive),
            );
          });
    return CliCommandResult({
      'overview': overview,
      'classicCredit': credit,
    }, meta: const {'source': 'network', 'view': 'screen'});
  }

  Future<Map<String, Object?>> _screenPanel(
    CliRunContext ctx,
    String label,
    Future<({String status, Map<String, Object?> data})> Function() load,
  ) async {
    ctx.ensureActive();
    try {
      final panel = await load();
      return {'status': panel.status, 'data': panel.data};
    } on AppException catch (error) {
      final code = switch (error) {
        ReadCreditSessionExpiredException() || KernelAuthError() => CliErrorCode.auth,
        CxstarApiException() || ReadCreditApiException() || KernelNetworkError() => CliErrorCode.network,
        KernelDataUnavailableError() => CliErrorCode.unavailable,
        ReadCreditIdentityMismatchException() => CliErrorCode.unavailable,
        _ => null,
      };
      if (code == null) rethrow;
      return _screenError(label, code);
    } on DioException {
      return _screenError(label, CliErrorCode.network);
    }
  }

  static Map<String, Object?> _screenError(String label, CliErrorCode code) => {
    'status': code == CliErrorCode.unavailable ? 'unavailable' : 'error',
    'error': {'code': code.wire, 'message': '未能读取$label。'},
  };

  Future<CliCommandResult> _overviewReport(
    CliRunContext ctx, String account, String bookId,
  ) async {
    final read = await ctx.kernel.cxstarOverviewRead(account: account);
    if (!read.canReadReport(bookId)) {
      final personal = read.overview.personal;
      throw CliException(
        CliErrorCode.unavailable,
        personal ? '该书目不在当前个人阅读总览中。' : '公用阅读总览不提供个人阅读报告。',
        details: {'reason': personal ? 'not_in_overview' : 'not_personal'},
      );
    }
    ctx.ensureActive();
    final report = await read.readReport(bookId);
    return CliCommandResult({
      'bookId': bookId,
      'source': read.overview.source.name,
      'reportStatus': report == null ? 'no_report' : 'available',
      'report': report == null ? null : _report(report),
    }, meta: const {'source': 'network', 'personal': true});
  }

  Future<CliCommandResult> _overview(
    CliRunContext ctx,
    String account, {
    required bool withReports,
  }) async {
    final enriched = withReports
        ? await ctx.kernel.cxstarOverviewWithReports(
            account: account, beforeReport: ctx.ensureActive,
          )
        : null;
    final overview = enriched?.overview ??
        await ctx.kernel.cxstarOverview(account: account);
    final panel = overview.sessionPanel;
    final summary = overview.summary;
    final summaryDisplay = summary.display;
    return CliCommandResult({
      'user': {
        'displayName': overview.user.displayName,
        'schoolName': overview.user.schoolName,
      },
      'personal': overview.personal,
      'source': overview.source.name,
      'fallbackNote': overview.fallbackNote,
      'sessionPanel': {
        'accountLabel': panel.accountLabel,
        'sourceDescription': panel.sourceDescription,
        'sharedDataNotice': panel.sharedDataNotice,
        'renewalNote': panel.renewalNote,
        'actions': {
          'renew': panel.renewLabel,
          'setToken': panel.setTokenLabel,
          'clearToken': panel.clearTokenLabel,
        },
      },
      'summary': {
        'readCount': summary.readCount,
        'finishCount': summary.finishCount,
        'noteCount': summary.noteCount,
        'commentCount': summary.commentCount,
        'readMinutes': summary.readMinutes,
        'todayReadMinutes': summary.todayReadMinutes,
        'level': summary.level,
        'display': {
          'finishCount': summaryDisplay.finishCount,
          'readDuration': summaryDisplay.readDuration,
          'todayReadDuration': summaryDisplay.todayReadDuration,
          'notesAndComments': summaryDisplay.notesAndComments,
        },
      },
      'records': [
        for (final record in overview.records)
          _record(record, overview, enriched?.reports),
      ],
    }, meta: {'source': 'network', 'personal': overview.personal});
  }

  static Map<String, Object?> _record(
    CxstarReadRecord record,
    CxstarOverview overview,
    Map<String, CxstarBookReport?>? reports,
  ) {
    final report = reports?[record.bookId];
    final status = switch (record.bookId) {
      final id when !isCxstarResourceId(id) => 'not_applicable',
      _ when !overview.canReadPersonalReports => 'not_personal',
      _ when report != null => 'available',
      final id when reports?.containsKey(id) == true => 'no_report',
      _ => 'unavailable',
    };
    return {
      'id': record.id,
      'bookId': record.bookId,
      // A row is already in this overview. Opening a reader is a separate
      // decision from requesting a personal report; neither starts a read.
      'canOpenReader': isCxstarResourceId(record.bookId),
      'canRequestReport': status != 'not_applicable' && status != 'not_personal',
      'title': record.title,
      'author': record.author,
      'publisher': record.publisher,
      'readingTime': record.readingTime,
      'finished': record.finishedWith(report),
      'display': {
        'title': record.displayTitle,
        'subtitle': record.displaySubtitle,
        'statusLabel': record.statusLabelWith(report),
      },
      if (reports != null) ...{
        'reportStatus': status,
        'report': report == null ? null : _report(report),
      },
    };
  }
}
