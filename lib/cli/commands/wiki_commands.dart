import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/campus_wiki_page.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_search.dart';

class WikiCommand extends CliCommand {
  @override
  String get name => 'wiki';

  @override
  String get summary => '列出、搜索和阅读校园百科（完全离线）';

  @override
  String get usage =>
      'sjxufe wiki [list] [--assets-dir PATH]\n'
      'sjxufe wiki search QUERY [--titles-only] [--limit N]\n'
      'sjxufe wiki read PAGE_ID';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final sub = args.isEmpty ? 'list' : args.first;
    final value = args.length == 2 ? args.last.trim() : '';
    if (sub == 'list' ? args.length > 1 :
        (sub != 'search' && sub != 'read') || value.isEmpty) {
      throw CliUsageException(usage);
    }
    final limit = ctx.options.intOpt('limit');
    if (ctx.options.has('limit') && (limit == null || limit < 1)) {
      throw CliUsageException('--limit 必须是正整数。');
    }
    final library = ctx.kernel.campusWikiLibrary(
      assetsDirOverride: ctx.options.opt('assets-dir'),
    );
    const meta = {'source': 'assets'};
    final CampusWikiCatalog catalog;
    try {
      catalog = await library.catalog();
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '读不到校园百科目录。',
        hint: '请带上随包 assets/，必要时用 --assets-dir 指定。');
    }
    switch (sub) {
      case 'list':
        return CliCommandResult({
          'source': {
            'title': catalog.source.title, 'platform': catalog.source.platform,
            'capturedAt': catalog.source.capturedAt, 'note': catalog.source.note,
          },
          'root': _tree(catalog.root),
        }, meta: meta);
      case 'read':
        final page = catalog.byId(value);
        if (page == null) throw CliUsageException('没有这个百科页面 ID。');
        final String? markdown;
        try {
          markdown = await library.markdown(page);
        } catch (_) {
          throw CliException(CliErrorCode.unavailable, '读不到该页的正文资产。');
        }
        return CliCommandResult({
          ..._tree(page), 'markdown': markdown,
          'path': [for (final part in catalog.pathTo(value)) _page(part)],
        }, meta: meta, human: markdown);
      default:
        final titles = searchTitles(catalog, value, limit: limit ?? 60);
        final bodies = ctx.options.boolOf('titles-only')
            ? const <CampusWikiHit>[]
            : searchBodies(catalog, value, await library.bodies(catalog), limit: limit ?? 60);
        List<Map<String, Object?>> hits(List<CampusWikiHit> items) => [
          for (final hit in items) {
            ..._page(hit.page), 'snippet': hitSnippet(hit.snippet, value),
          },
        ];
        return CliCommandResult({
          'query': value, 'titleHits': hits(titles), 'bodyHits': hits(bodies),
        }, meta: meta);
    }
  }

  static Map<String, Object?> _page(CampusWikiPage page) => {
    'id': page.id, 'title': page.title, 'hasContent': page.hasContent,
  };

  static Map<String, Object?> _tree(CampusWikiPage page) => {
    ..._page(page), 'children': [for (final child in page.children) _tree(child)],
  };
}
