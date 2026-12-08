/// 目录 / 正文检索的纯函数层（无 IO、无 Flutter 依赖 → 直接单测）。
///
/// 两条搜索路径刻意分开：
/// - [searchTitles] —— 只查目录（**同步、即时**，目录本来就全在内存里）；
/// - [searchBodies] —— 查正文明细（调用方先把要查的正文读进 [bodies]）。
///
/// 为什么正文不给「加载中就搜不了」的体验：全量正文约 6 万字，一次性读进内存
/// 完全可接受，页面在首次搜索时预取一次即可（见 `campus_wiki_repository.dart`）。
library;

import 'campus_wiki_page.dart';

enum WikiBodySearchStatus { complete, partial, unavailable }

/// The GUI warning for a body search whose coverage is incomplete.
String wikiBodySearchCoverageMessage(int unavailablePageCount) =>
    '有 $unavailablePageCount 页正文未能读取，搜索结果可能不完整。';

const wikiTitleHitHeading = '标题命中';
const wikiBodyHitHeading = '正文命中';

String wikiNoSearchMatch(String query) => '没有匹配「${query.trim()}」的条目';

String wikiNoBodySearchMatch(WikiBodySearchStatus status) =>
    status == WikiBodySearchStatus.complete
        ? '正文里没有找到这个关键词'
        : '已读取的正文中没有找到匹配';

typedef WikiSearchDisplay = ({
  String? emptyMessage,
  String? emptySuggestion,
  String? coverageMessage,
  bool showBodyHits,
  String? bodyEmptyMessage,
});

/// Presentation states shared by the GUI and both CLI output formats.
WikiSearchDisplay wikiSearchDisplay(
  String query, {
  required int titleHitCount,
  required int bodyHitCount,
  required int unavailablePageCount,
  required WikiBodySearchStatus? bodyStatus,
}) {
  final empty = titleHitCount == 0 && bodyHitCount == 0 && unavailablePageCount == 0;
  final showBodyHits = !empty && bodyStatus != null &&
      bodyStatus != WikiBodySearchStatus.unavailable;
  return (
    emptyMessage: empty ? wikiNoSearchMatch(query) : null,
    emptySuggestion: !empty ? null : bodyStatus == null
        ? '试试切到「搜正文」' : '试试换个词，或改回「只搜标题」',
    coverageMessage: unavailablePageCount == 0
        ? null : wikiBodySearchCoverageMessage(unavailablePageCount),
    showBodyHits: showBodyHits,
    bodyEmptyMessage: showBodyHits && bodyHitCount == 0
        ? wikiNoBodySearchMatch(bodyStatus) : null,
  );
}

/// Location label used for title hits in both the GUI and CLI.
String wikiTitleHitLocation(CampusWikiCatalog catalog, String pageId) {
  final ancestors = catalog.ancestorsOf(pageId);
  return ancestors.length <= 1
      ? ''
      : ancestors.skip(1).map((page) => page.title).join(' › ');
}

/// An unreadable article is different from a readable article with no hits.
({
  List<CampusWikiHit> hits,
  WikiBodySearchStatus status,
  List<String> unavailablePageIds,
}) searchBodyIndex(
  CampusWikiCatalog catalog,
  String query,
  Map<String, String> bodies, {
  int limit = 60,
}) {
  final pages = catalog.pagesWithContent;
  final unavailable = [
    for (final page in pages)
      if (!bodies.containsKey(page.id)) page.id,
  ];
  return (
    hits: searchBodies(catalog, query, bodies, limit: limit),
    status: unavailable.isEmpty
        ? WikiBodySearchStatus.complete
        : unavailable.length == pages.length
        ? WikiBodySearchStatus.unavailable
        : WikiBodySearchStatus.partial,
    unavailablePageIds: unavailable,
  );
}

/// 目录检索：命中页标题。空查询返回空表（由调用方决定「不显示结果区」）。
List<CampusWikiHit> searchTitles(
  CampusWikiCatalog catalog,
  String query, {
  int limit = 60,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final out = <CampusWikiHit>[];
  for (final p in catalog.allPages) {
    if (p.title.toLowerCase().contains(q)) {
      out.add(CampusWikiHit(page: p, snippet: p.title, inBody: false));
      if (out.length >= limit) break;
    }
  }
  return out;
}

/// 正文检索：在 [bodies]（pageId → 正文）里逐行找，返回命中行作为片段。
///
/// 同一页只出一条（第一条命中），避免一页刷屏；[limit] 封顶。
List<CampusWikiHit> searchBodies(
  CampusWikiCatalog catalog,
  String query,
  Map<String, String> bodies, {
  int limit = 60,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final out = <CampusWikiHit>[];
  for (final p in catalog.pagesWithContent) {
    final body = bodies[p.id];
    if (body == null || body.isEmpty) continue;
    final lines = body.split('\n');
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.toLowerCase().contains(q)) {
        out.add(CampusWikiHit(page: p, snippet: line, inBody: true));
        break;
      }
    }
    if (out.length >= limit) break;
  }
  return out;
}

/// 命中片段居中裁切（给列表行的 `maxLines: 2` 用）。
String hitSnippet(String text, String query, {int radius = 34}) {
  final q = query.trim().toLowerCase();
  final source = _stripMarkdown(text);
  if (q.isEmpty) return source;
  final idx = source.toLowerCase().indexOf(q);
  if (idx < 0) return source;
  var start = idx - radius;
  if (start < 0) start = 0;
  var end = idx + q.length + radius;
  if (end > source.length) end = source.length;
  final head = start > 0 ? '…' : '';
  final tail = end < source.length ? '…' : '';
  return '$head${source.substring(start, end)}$tail';
}

/// 去掉行内的 markdown 记号（图片 / 链接 / 强调），列表里只显示人话。
String _stripMarkdown(String s) {
  var out = s.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '［图片］');
  out = out.replaceAllMapped(
    RegExp(r'\[([^\]]*)\]\(([^)]*)\)'),
    (m) => m.group(1)!.isEmpty ? m.group(2)! : m.group(1)!,
  );
  out = out.replaceAll(RegExp(r'[*`>#]+'), '').trim();
  return out;
}
