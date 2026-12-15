/// 畅想之星「经典阅读」App 内阅读器（原生渲染单页 PDF）。
///
/// 为什么用原生渲染而不是内嵌网页:每页正文是**单页 AES-128 加密 PDF**，
/// 口令 = `md5('<bookId>-<pageno>')`（逆向所得，见 [cxstarPdfPassword]），
/// 因此可以直接用 pdfrx（pdfium）解密渲染，无需 WebView 依赖。
///
/// 阅读时长如何计入（用户硬要求，2026-09-14 实测）:
/// - 时长由**服务端**按在线阅读行为累计，客户端不上报时长；
/// - 取正文（`pdfContent`）与读会话（`/read`）都会触发入账，
///   实测「取 1 页后空闲 120s」与「仅每 30s 调一次 `/read`」都各 +1 分钟；
/// - 因此本页在**前台停留期间每 60 秒发一次 `/read` 心跳**（轻量 JSON，
///   不重复拉正文），并在翻页时上报续读位；离开页面即停心跳。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/cxstar/data/cxstar_page_document.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_reader_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/data/providers/cxstar_providers.dart';
import 'package:smarter_jxufe/features/cxstar/data/providers/cxstar_reader_providers.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/design/app_states.dart';

/// 翻页后上报续读位的防抖时长。
const Duration cxstarReaderProgressDebounce = Duration(seconds: 2);

typedef _CxstarPageOpener = Future<PdfDocument> Function(
  Uint8List bytes, {
  required String bookId,
  required int pageNo,
});

final cxstarReaderPageOpenerProvider = Provider<_CxstarPageOpener>(
  (ref) => (bytes, {required bookId, required pageNo}) async {
    await pdfrxFlutterInitialize();
    return openCxstarPage(bytes, bookId: bookId, pageNo: pageNo);
  },
);

class CxstarReaderScreen extends ConsumerStatefulWidget {
  const CxstarReaderScreen({super.key, required this.bookId, this.title = ''});

  final String bookId;
  final String title;

  @override
  ConsumerState<CxstarReaderScreen> createState() => _CxstarReaderScreenState();
}

class _CxstarReaderScreenState extends ConsumerState<CxstarReaderScreen>
    with WidgetsBindingObserver {
  PageController? _controller;
  CxstarReaderContext? _context;
  CxstarReadSession? _session;
  ({String bookId, CxstarReaderRemoteDataSource source})? _reader;
  String? _error;
  String? _resumeWarning;
  bool _loading = true;
  int _currentPage = 1;
  int _lastProgressPage = 1;
  int _navigationLastPage = 1;
  int? _totalPages;
  ({int minutes, DateTime updatedAt})? _creditedTime;

  /// 当前页是否处于放大态：放大时把 `PageView` 的翻页手势关掉，
  /// 让 `InteractiveViewer` 独占拖拽（两者手势会互相抢）。
  bool _zoomed = false;

  Timer? _heartbeat;
  Timer? _progressDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    _progressDebounce?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 只在读屏在前台时计时:切后台就停心跳（服务端按阅读行为累计，不需要空转）。
    if (state == AppLifecycleState.resumed) {
      _startHeartbeat();
      unawaited(_ping());
    } else {
      _heartbeat?.cancel();
    }
  }

  Future<void> _bootstrap() async {
    final bookId = widget.bookId;
    setState(() {
      _loading = true;
      _error = null;
      _resumeWarning = null;
    });
    try {
      final context = await ref.read(cxstarReaderContextProvider.future);
      if (!mounted) return;
      final dataSource = ref.read(cxstarReaderDataSourceProvider);
      final (:session, :paging, :resumeStatus) = await dataSource.openReading(
        context: context,
        bookId: bookId,
      );
      if (!mounted) return;
      setState(() {
        _context = context;
        _session = session;
        _reader = (bookId: bookId, source: dataSource);
        _resumeWarning = resumeStatus.warning;
        _navigationLastPage = paging.navigationLastPage;
        _totalPages = paging.totalPages;
        _currentPage = paging.initialPage;
        _lastProgressPage = paging.initialPage;
        _controller = PageController(initialPage: paging.initialPage - 1);
        _loading = false;
      });
      unawaited(_refreshTodayMinutes());
      _startHeartbeat();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(
      cxstarReaderHeartbeat,
      (_) => unawaited(_ping()),
    );
  }

  /// 心跳:一次轻量 `/read`（服务端据此累计阅读时长）。
  Future<void> _ping() async {
    final context = _context;
    if (context == null || !mounted) return;
    try {
      await ref
          .read(cxstarReaderDataSourceProvider)
          .fetchSession(
            token: context.token,
            bookId: widget.bookId,
            pinst: context.pinst,
            page: _currentPage,
          );
      // 每次心跳（60 秒）都刷新一次「今日已计分钟」。
      //
      // 用户 2026-09-14 要求「阅读页的时长要每分钟更新 1 次」；此前每 5 次心跳
      // 才刷一次（5 分钟），看起来像根本不刷新。⚠ 平台侧统计是**批量结算**的
      // （几分钟不动、然后一次跳好几分钟），所以数值本身不一定每分钟都变，
      // 底部栏因此同时显示「更新于 HH:mm」，用来区分「没刷新」与「还没结算」。
      unawaited(_refreshTodayMinutes());
    } catch (_) {
      // 心跳失败不打扰阅读；下一次心跳或翻页会重试。
    }
  }

  Future<void> _refreshTodayMinutes() async {
    final context = _context;
    if (context == null) return;
    try {
      final stats = await ref
          .read(cxstarRemoteDataSourceProvider)
          .fetchReaderMinutes(context.token);
      if (!mounted) return;
      setState(() {
        _creditedTime = stats;
      });
    } catch (_) {
      // 统计刷新失败忽略。
    }
  }

  /// 翻页回调。
  ///
  /// ⚠️ `PageView.onPageChanged` 给的是**从 0 开始的索引，不是页码**。
  /// 早期直接 `_currentPage = page` 造成 off-by-one（用户 2026-09-14 实测报告
  /// 「只能从第 1 页翻到第 2 页，内容变了但底部页码还是 1，且翻不动、翻不回」）：
  /// `_currentPage` 恒比真实页码小 1 → 底部显示旧页码、`onNext` 恒
  /// `_jumpTo(2)` 停在原页、`onPrev` 的 `_currentPage > 1` 恒 false 而被禁用。
  void _onPageChanged(int index) {
    final page = index + 1;
    if (page == _currentPage) return;
    _progressDebounce?.cancel();
    setState(() {
      _currentPage = page;
      _zoomed = false; // 换页即退出缩放，避免缩放态把翻页手势吃掉
    });
  }

  void _onPageAcquired(
    int page,
    String bookId,
    CxstarReaderContext context,
    CxstarReadSession session,
    CxstarReaderRemoteDataSource source,
  ) {
    if (!mounted || page != _currentPage || page == _lastProgressPage) return;
    _progressDebounce?.cancel();
    _progressDebounce = Timer(cxstarReaderProgressDebounce, () {
      if (!mounted ||
          page != _currentPage ||
          bookId != widget.bookId ||
          !identical(session, _session) ||
          !identical(source, ref.read(cxstarReaderDataSourceProvider))) {
        return;
      }
      final activeContext = ref.read(cxstarReaderContextProvider);
      if (activeContext.isLoading ||
          !identical(activeContext.asData?.value, context)) {
        return;
      }
      _lastProgressPage = page;
      unawaited(_reportProgress(page, bookId, context, session, source));
    });
  }

  Future<void> _reportProgress(
    int page,
    String bookId,
    CxstarReaderContext context,
    CxstarReadSession session,
    CxstarReaderRemoteDataSource source,
  ) async {
    try {
      await source.saveReadingPosition(
        context: context,
        bookId: bookId,
        page: page,
        session: session,
      );
    } catch (_) {
      // 进度上报失败不影响阅读。
    }
  }

  /// 跳到指定页码（**1 起**；按钮 / 目录 / 跳页框 / 方向键共用）。
  ///
  /// 不依赖 `onPageChanged` 回调更新状态：`jumpToPage` 在部分版本/平台上不派发
  /// 滚动通知，这里直接落状态，保证页码与上一页/下一页按钮立刻正确。
  void _jumpTo(int page) {
    if (!cxstarCanNavigateTo(page, _navigationLastPage) || page == _currentPage) {
      return;
    }
    final target = page;
    final controller = _controller;
    if (controller == null) return;
    if (controller.hasClients) controller.jumpToPage(target - 1);
    _onPageChanged(target - 1);
  }

  /// 相对翻页（方向键 / PageUp / PageDown 用）。
  void _step(int delta) => _jumpTo(_currentPage + delta);

  Future<void> _showCatalog() async {
    if (_context == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => Consumer(builder: (_, sheetRef, _) {
        final nodesAsync = sheetRef.watch(cxstarCatalogProvider(widget.bookId));
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (_, scrollController) => nodesAsync.when(
            loading: () => const AppLoadingState(),
            error: (_, _) => AppErrorState(
              error: CxstarCatalogMenu.unavailableNote,
              compact: true,
              onRetry: () =>
                  sheetRef.invalidate(cxstarCatalogProvider(widget.bookId)),
            ),
            data: (nodes) {
              final menu = CxstarCatalogMenu(nodes);
              final emptyNote = menu.emptyNote;
              if (emptyNote != null) {
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(emptyNote),
                );
              }
              return ListView.builder(
                controller: scrollController,
                itemCount: menu.rows.length,
                itemBuilder: (_, i) {
                  final node = menu.rows[i];
                  final canJump = node.canJumpWithin(_navigationLastPage);
                  return ListTile(
                    dense: true,
                    enabled: canJump,
                    title: Text(
                      node.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      node.pageLabel,
                      style: Theme.of(sheetContext).textTheme.bodySmall,
                    ),
                    onTap: canJump
                        ? () {
                            Navigator.of(sheetContext).pop();
                            _jumpTo(node.page);
                          }
                        : null,
                  );
                },
              );
            },
          ),
        );
      }),
    );
  }

  Future<void> _showJumpDialog() async {
    final field = GlobalKey<FormFieldState<String>>();
    final currentPage = _currentPage;
    final lastPage = _navigationLastPage;
    final page = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          final input = field.currentState;
          if (input == null || !input.validate()) return;
          Navigator.of(dialogContext).pop(int.parse(input.value!.trim()));
        }

        return AlertDialog(
          icon: const Icon(Icons.find_in_page_outlined),
          title: const Text('跳转到页'),
          content: TextFormField(
            key: field,
            initialValue: '$currentPage',
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '页码（1 - $lastPage）',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            validator: (value) {
              final target = int.tryParse(value?.trim() ?? '');
              if (target == null) return '请输入整数页码。';
              if (!cxstarCanNavigateTo(target, lastPage)) {
                return '页码超出可导航范围（1–$lastPage）。';
              }
              return null;
            },
            onFieldSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: submit, child: const Text('跳转')),
          ],
        );
      },
    );
    if (mounted && page != null) _jumpTo(page);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = widget.title.isNotEmpty
        ? widget.title
        : (_session?.title.isNotEmpty ?? false)
        ? _session!.title
        : '在线阅读';

    return Scaffold(
      backgroundColor: StatusPalette.readerBackdrop,
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '目录',
            onPressed: _context == null
                ? null
                : () => unawaited(_showCatalog()),
            icon: const Icon(Icons.list_alt_outlined),
          ),
          IconButton(
            tooltip: '跳页',
            onPressed: _controller != null
                ? () => unawaited(_showJumpDialog())
                : null,
            icon: const Icon(Icons.find_in_page_outlined),
          ),
        ],
      ),
      body: _buildBody(scheme),
    );
  }

  Widget _buildBody(ColorScheme scheme) {
    if (_loading) {
      return const AppLoadingState();
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 34, color: Colors.white70),
              const SizedBox(height: 12),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.6),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => unawaited(_bootstrap()),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final context = _context;
    final controller = _controller;
    final reader = _reader;
    final session = _session;
    if (context == null ||
        controller == null ||
        reader == null ||
        session == null) {
      return const AppLoadingState();
    }

    return CallbackShortcuts(
      // 桌面端翻页：← → / PageUp / PageDown（鼠标拖拽与按钮同样可用）。
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _step(1),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            if (_resumeWarning case final warning?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(
                  warning,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  PageView.builder(
                    controller: controller,
                    itemCount: _navigationLastPage,
                    // 放大态把翻页手势让给 InteractiveViewer，否则两者互抢，
                    // 表现为拖不动 / 翻页乱跳。
                    physics: _zoomed
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    onPageChanged: _onPageChanged,
                    itemBuilder: (_, index) => _CxstarPageView(
                      key: ValueKey((session, reader.bookId, index)),
                      bookId: reader.bookId,
                      pageNo: index + 1,
                      context: context,
                      source: reader.source,
                      onAcquired: index + 1 == _currentPage
                          ? () => _onPageAcquired(
                              index + 1,
                              reader.bookId,
                              context,
                              session,
                              reader.source,
                            )
                          : null,
                      onZoomChanged: (zoomed) {
                        if (zoomed != _zoomed) {
                          setState(() => _zoomed = zoomed);
                        }
                      },
                    ),
                  ),
                  if ((_session?.watermark ?? '').isNotEmpty)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Center(
                          child: Transform.rotate(
                            angle: -0.5,
                            child: Text(
                              _session!.watermark,
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w600,
                                color: Colors.black.withValues(alpha: 0.06),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _BottomBar(
              status: CxstarReaderStatus(
                page: _currentPage,
                totalPages: _totalPages,
                navigationLastPage: _navigationLastPage,
                creditedTime: _creditedTime,
              ),
              accent: scheme.primary,
              onPrev: () => _step(-1),
              onNext: () => _step(1),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单页阅读区:按需拉取该页（拉取本身即触发服务端计时），解密后原生渲染。
class _CxstarPageView extends ConsumerStatefulWidget {
  const _CxstarPageView({
    super.key,
    required this.bookId,
    required this.pageNo,
    required this.context,
    required this.source,
    this.onAcquired,
    this.onZoomChanged,
  });

  final String bookId;
  final int pageNo;
  final CxstarReaderContext context;
  final CxstarReaderRemoteDataSource source;
  final VoidCallback? onAcquired;

  /// 放大态变化时通知父级（父级据此开关 `PageView` 的翻页手势）。
  final ValueChanged<bool>? onZoomChanged;

  @override
  ConsumerState<_CxstarPageView> createState() => _CxstarPageViewState();
}

class _CxstarPageViewState extends ConsumerState<_CxstarPageView> {
  final TransformationController _transform = TransformationController();
  PdfDocument? _document;
  String? _error;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _CxstarPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onAcquired == null && _document != null) {
      widget.onAcquired?.call();
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    final document = _document;
    _document = null;
    unawaited(document?.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _document = null;
    });
    try {
      final open = ref.read(cxstarReaderPageOpenerProvider);
      final bytes = await widget.source.fetchPagePdf(
        token: widget.context.token,
        bookId: widget.bookId,
        pinst: widget.context.pinst,
        pageNo: widget.pageNo,
      );
      if (!mounted) return;
      final document = await open(
        bytes,
        bookId: widget.bookId,
        pageNo: widget.pageNo,
      );
      if (!mounted) {
        await document.dispose();
        return;
      }
      setState(() => _document = document);
      widget.onAcquired?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.broken_image_outlined,
                size: 32,
                color: Colors.white70,
              ),
              const SizedBox(height: 10),
              Text(
                '第 ${widget.pageNo} 页加载失败\n$error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => unawaited(_load()),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试本页'),
              ),
            ],
          ),
        ),
      );
    }
    final document = _document;
    if (document == null) {
      return const AppLoadingState();
    }
    return InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 5,
      // 未放大时把水平手势让给 PageView 翻页;放大后才允许拖动查看。
      panEnabled: _zoomed,
      onInteractionUpdate: (_) {
        final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
        if (zoomed != _zoomed) {
          setState(() => _zoomed = zoomed);
          widget.onZoomChanged?.call(zoomed);
        }
      },
      child: PdfPageView(
        document: document,
        pageNumber: 1,
        backgroundColor: Colors.white,
        decoration: const BoxDecoration(color: Colors.white),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.status,
    required this.accent,
    required this.onPrev,
    required this.onNext,
  });

  final CxstarReaderStatus status;
  final Color accent;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: StatusPalette.readerInk,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
          child: Row(
            children: [
              IconButton(
                tooltip: '上一页',
                onPressed: status.canGoPrevious ? onPrev : null,
                icon: const Icon(Icons.chevron_left, color: Colors.white70),
              ),
              Text(
                status.pageLabel,
                key: const Key('cxstar_reader_page_label'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              IconButton(
                tooltip: '下一页',
                onPressed: status.canGoNext ? onNext : null,
                icon: const Icon(Icons.chevron_right, color: Colors.white70),
              ),
              const Spacer(),
              Icon(Icons.timer_outlined, size: 15, color: accent),
              const SizedBox(width: 5),
              Text(
                status.todayLabel,
                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
