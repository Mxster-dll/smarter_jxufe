import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';

import '../data/campus_wiki_repository.dart';
import '../domain/campus_wiki_page.dart';
import '../domain/wiki_block.dart';
import '../domain/wiki_search.dart';
import 'widgets/wiki_article_view.dart';
import 'widgets/wiki_directory_tree.dart';

/// 江财校园百科（随包只读版）：目录 + 检索 + 正文。
///
/// 形态照「规章制度」：**目录 + 检索 + 正文**三段；内容随包进 `assets/`、运行时解析
/// （见 AGENTS.md「资料库运行时解析」），学校改版只换资产、不改代码。
///
/// 三态一律走 `lib/design/app_states.dart`；导航栏一律走 `paneAppBar`。
class CampusWikiScreen extends ConsumerStatefulWidget {
  const CampusWikiScreen({super.key});

  @override
  ConsumerState<CampusWikiScreen> createState() => _CampusWikiScreenState();
}

class _CampusWikiScreenState extends ConsumerState<CampusWikiScreen> {
  final _qCtrl = TextEditingController();
  String _q = '';
  bool _bodyMode = false;
  String? _selectedId;
  final _expanded = <String>{};

  /// 正文字号（阅读视图的「A- / A+」）。
  double _font = 15.5;

  @override
  void dispose() {
    _qCtrl.dispose();
    super.dispose();
  }

  bool get _searching => _q.trim().isNotEmpty;

  /// 打开某一页：**同时退出检索态**。
  ///
  /// ⚠ 2026-10-11 实测踩过：早先只设 `_selectedId`，而检索态下右栏会给「结果在左侧」
  /// 的提示 —— 于是从搜索结果点一条，正文**根本不显示**（要点两次才出来，
  /// 第二次还得先把搜索框清空）。这是页面级 widget 测试抓出来的。
  void _openPage(CampusWikiPage page) {
    setState(() {
      _selectedId = page.id;
      _q = '';
      _qCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalogAsync = ref.watch(campusWikiCatalogProvider);
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text(
          '江财校园百科',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: '刷新百科内容',
            onPressed: _refreshCatalog,
            icon: const Icon(Icons.refresh, size: 20),
          ),
          IconButton(
            tooltip: '减小字号',
            onPressed: _font > 13 ? () => setState(() => _font -= 1) : null,
            icon: const Icon(Icons.text_decrease, size: 20),
          ),
          IconButton(
            tooltip: '增大字号',
            onPressed: _font < 21 ? () => setState(() => _font += 1) : null,
            icon: const Icon(Icons.text_increase, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          if (catalogAsync.isRefreshing)
            const AppRefreshIndicator()
          else if (catalogAsync.hasError && catalogAsync.hasValue)
            const AppRefreshIndicator(
              message: '刷新失败，仍显示已加载内容',
              active: false,
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= Breakpoints.wide;
                final nav = catalogAsync.when(
                  data: (catalog) => _buildNav(context, catalog),
                  loading: () => _buildLoadingNav(context),
                  error: (e, _) => catalogAsync.hasValue
                      ? _buildNav(context, catalogAsync.value!)
                      : _buildErrorNav(context, e),
                );
                final content = catalogAsync.when(
                  data: (catalog) => _buildContent(context, catalog),
                  loading: () => const AppLoadingState(),
                  error: (e, _) => catalogAsync.hasValue
                      ? _buildContent(context, catalogAsync.value!)
                      : AppErrorState(
                          error: e,
                          onRetry: _refreshCatalog,
                        ),
                );
                if (!wide) {
                  return _selectedId == null || _searching
                      ? nav
                      : Stack(
                          children: [
                            content,
                            Positioned(
                              left: 8,
                              bottom: 8,
                              child: _backToDirectoryButton(),
                            ),
                          ],
                        );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 288, child: nav),
                    VerticalDivider(
                      width: 1,
                      thickness: 0.6,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    Expanded(child: content),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshCatalog() async {
    ref.invalidate(campusWikiCatalogProvider);
    try {
      await ref.read(campusWikiCatalogProvider.future);
    } catch (_) {
      // The provider error state presents the failure and retry action.
    }
  }

  Widget _buildLoadingNav(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _buildSearchControls(context),
      Divider(
        height: 1,
        thickness: 0.6,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
      const Expanded(child: AppLoadingState(compact: true)),
    ],
  );

  Widget _buildErrorNav(BuildContext context, Object error) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _buildSearchControls(context),
      Divider(
        height: 1,
        thickness: 0.6,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
      Expanded(
        child: AppErrorState(
          error: error,
          compact: true,
          onRetry: _refreshCatalog,
        ),
      ),
    ],
  );

  Widget _backToDirectoryButton() {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: const CircleBorder(),
      child: IconButton(
        key: const Key('wikiBackToDirectory'),
        tooltip: '回到目录',
        onPressed: () => setState(() {
          _selectedId = null;
          _q = '';
          _qCtrl.clear();
        }),
        icon: const Icon(Icons.menu_book_outlined, size: 20),
      ),
    );
  }

  Widget _buildSearchControls(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            key: const Key('wikiSearchField'),
            controller: _qCtrl,
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(
              hintText: '搜索标题与正文',
              prefixIcon: const Icon(Icons.search, size: 19),
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空',
                      icon: const Icon(Icons.close, size: 17),
                      onPressed: () {
                        _qCtrl.clear();
                        setState(() => _q = '');
                      },
                    ),
              isDense: true,
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: AppSegmentedControl<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('只搜标题')),
                ButtonSegment(value: true, label: Text('搜正文')),
              ],
              selected: {_bodyMode},
              onSelectionChanged: (selection) =>
                  setState(() => _bodyMode = selection.single),
            ),
          ),
      ],
    );
  }

  // ---------------- 左栏：检索 + 目录 ----------------

  Widget _buildNav(BuildContext context, CampusWikiCatalog catalog) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchControls(context),
        Divider(height: 1, thickness: 0.6, color: scheme.outlineVariant),
        Expanded(
          child: _searching
              ? _searchResultList(context, catalog)
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 24),
                  child: WikiDirectoryTree(
                    root: catalog.root,
                    expanded: _expanded,
                    selectedId: _selectedId,
                    onSelect: (p) => setState(() => _selectedId = p.id),
                    onToggle: (p) => setState(() {
                      if (!_expanded.remove(p.id)) _expanded.add(p.id);
                    }),
                  ),
                ),
        ),
      ],
    );
  }

  // ---------------- 检索结果 ----------------

  Widget _searchResultList(BuildContext context, CampusWikiCatalog catalog) {
    final titleHits = searchTitles(catalog, _q);
    if (!_bodyMode) {
      return _hitList(context, catalog, titleHits, bodyHits: const []);
    }
    final bodiesAsync = ref.watch(campusWikiBodiesProvider);
    return bodiesAsync.when(
      loading: () => const AppLoadingState(compact: true),
      error: (e, _) => AppErrorState(
        error: e,
        compact: true,
        onRetry: () => ref.invalidate(campusWikiBodiesProvider),
      ),
      data: (bodies) {
        final result = searchBodyIndex(catalog, _q, bodies);
        return _hitList(
          context, catalog, titleHits,
          bodyHits: result.hits,
          unavailableBodies: result.unavailablePageIds.length,
          bodySearchStatus: result.status,
        );
      },
    );
  }

  Widget _hitList(
    BuildContext context,
    CampusWikiCatalog catalog,
    List<CampusWikiHit> titleHits, {
    required List<CampusWikiHit> bodyHits,
    int unavailableBodies = 0,
    WikiBodySearchStatus? bodySearchStatus,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final display = wikiSearchDisplay(_q,
      titleHitCount: titleHits.length,
      bodyHitCount: bodyHits.length,
      unavailablePageCount: unavailableBodies,
      bodyStatus: bodySearchStatus,
    );
    if (display.emptyMessage case final message?) {
      return AppEmptyState(
        compact: true,
        icon: Icons.search_off_outlined,
        message: message,
        action: Text(
          display.emptySuggestion!,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        if (display.coverageMessage case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              message,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        if (titleHits.isNotEmpty) ...[
          _hitHeader(context, wikiTitleHitHeading, titleHits.length),
          for (final h in titleHits) _hitTile(context, catalog, h),
          const SizedBox(height: 10),
        ],
        if (display.showBodyHits) ...[
          _hitHeader(context, wikiBodyHitHeading, bodyHits.length),
          if (display.bodyEmptyMessage case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                message,
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            ),
          for (final h in bodyHits) _hitTile(context, catalog, h, snippetQuery: _q),
        ],
      ],
    );
  }

  Widget _hitHeader(BuildContext context, String text, int count) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _hitTile(
    BuildContext context,
    CampusWikiCatalog catalog,
    CampusWikiHit h, {
    String snippetQuery = '',
  }) {
    final scheme = Theme.of(context).colorScheme;
    final where = h.inBody ? '' : wikiTitleHitLocation(catalog, h.page.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: appCardColor(context),
        borderOnForeground: false,
        shape: appCardShape(context),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openPage(h.page),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (h.page.icon.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Text(
                          h.page.icon,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        h.page.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (h.inBody)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      hitSnippet(h.snippet, snippetQuery),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (where.isNotEmpty && !h.inBody)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      where,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- 右栏：正文 ----------------

  Widget _buildContent(BuildContext context, CampusWikiCatalog catalog) {
    if (_searching) {
      // 检索态：右栏给一句提示（宽屏）；窄屏则整屏都是结果列表。
      return MediaQuery.sizeOf(context).width >= Breakpoints.wide
          ? _welcome(context, catalog, searching: true)
          : _searchResultList(context, catalog);
    }
    final id = _selectedId;
    if (id == null) return _welcome(context, catalog);
    final page = catalog.byId(id);
    if (page == null) return _welcome(context, catalog);
    return _article(context, catalog, page);
  }

  Widget _article(
    BuildContext context,
    CampusWikiCatalog catalog,
    CampusWikiPage page,
  ) {
    final articleAsync = ref.watch(campusWikiArticleProvider(page));
    final path = catalog.ancestorsOf(page.id);
    return articleAsync.when(
      loading: () => const AppLoadingState(),
      error: (e, _) => AppErrorState(
        error: e,
        onRetry: () => ref.invalidate(campusWikiArticleProvider(page)),
      ),
      data: (blocks) => ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
        children: [
          // ⚠ **每一块正文各自成一项**（而不是整篇塞进一个 Column）—— 有意为之
          // （2026-10-11 实测踩过「有些页面的图片消失了」）：`ListView` 只构建可见项，
          // 屏幕外的图片**根本不会被解码**。原先整篇一个 Column 时，「吃在江财」
          // 71 张图会一次性全解码（≈166MB），远超 Flutter 默认 100MB 的 imageCache
          // → 旧图被逐出、滚回来重新解码，表现就是图片时有时无。
          Center(
            child: _articleHead(
              context,
              catalog,
              page,
              path,
              page.articleEmptyState(hasBlocks: blocks.isNotEmpty),
            ),
          ),
          for (final b in blocks) Center(child: _articleBlock(b)),
          Center(child: _articleFoot(context, catalog)),
        ],
      ),
    );
  }

  /// 正文列宽上限（与阅读宽度口径一致；`cacheWidth` 那条注释引用它）。
  static const double _articleMaxWidth = 880;

  Widget _articleHead(
    BuildContext context,
    CampusWikiCatalog catalog,
    CampusWikiPage page,
    List<CampusWikiPage> path,
    WikiArticleEmptyState? emptyState,
  ) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _articleMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _breadcrumb(context, path),
          const SizedBox(height: 4),
          Row(
            children: [
              if (page.icon.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(page.icon, style: const TextStyle(fontSize: 22)),
                ),
              Expanded(
                child: Text(
                  page.title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (emptyState != null)
            Text(
              '${emptyState.message}${page.hasChildren ? '可从目录进入子页。' : ''}',
              style: TextStyle(
                fontSize: _font - 1.5,
                height: 1.7,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _articleBlock(WikiBlock b) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _articleMaxWidth),
    child: SelectionArea(child: WikiArticleView(blocks: [b], fontSize: _font)),
  );

  Widget _articleFoot(BuildContext context, CampusWikiCatalog catalog) =>
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _articleMaxWidth),
        child: Padding(
          padding: const EdgeInsets.only(top: 22),
          child: _sourceFooter(context, catalog),
        ),
      );

  Widget _breadcrumb(BuildContext context, List<CampusWikiPage> path) {
    if (path.length <= 1) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final names = path.sublist(1, path.length - 1).map((p) => p.title).toList();
    if (names.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        names.join(' › '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _welcome(
    BuildContext context,
    CampusWikiCatalog catalog, {
    bool searching = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final pages = catalog.allPages.length - 1;
    final withContent = catalog.pagesWithContent.length;
    final areas = catalog.root.children.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.tint(context, scheme.primary, 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.menu_book_outlined,
                        color: scheme.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            catalog.source.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$areas 大节 · $pages 页 · $withContent 页含正文',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  searching
                      ? '检索结果在左侧目录区里 —— 点一条即可在右侧看正文。'
                      : '从左侧目录选一页开始看。目录可逐级展开；也可以直接搜标题或正文。',
                  style: TextStyle(fontSize: 13.5, height: 1.7),
                ),
                const SizedBox(height: 18),
                _sourceFooter(context, catalog),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 页脚出处（本仓规矩：知识性内容要能追源）。
  Widget _sourceFooter(BuildContext context, CampusWikiCatalog catalog) {
    final scheme = Theme.of(context).colorScheme;
    final src = catalog.source;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.tint(context, scheme.primary, 0.04),
        borderRadius: BorderRadius.circular(kAppCardRadius),
        border: Border.all(color: scheme.outlineVariant, width: 0.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.source_outlined,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                '内容出处',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '腾讯文档《${src.title}》· 导出/抓取日期 ${src.capturedAt}',
            style: const TextStyle(fontSize: 12.5, height: 1.6),
          ),
          const SizedBox(height: 3),
          Text(
            src.note,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.6,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
