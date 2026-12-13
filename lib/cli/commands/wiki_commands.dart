import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/campus_wiki_page.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_block.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_search.dart';

class WikiCommand extends CliCommand {
  @override
  String get name => 'wiki';

  @override
  String get summary => '列出、搜索和阅读校园百科（完全离线）';

  @override
  String get usage =>
      'sjxufe wiki [list [PAGE_ID]] [--assets-dir PATH] [--human]\n'
      'sjxufe wiki search QUERY [--titles-only] [--limit N] [--human]\n'
      'sjxufe wiki read PAGE_ID [--human]  带图正文附页内图片序号及查看命令\n'
      'sjxufe wiki image PAGE_ID INDEX [--preview --json]\n'
      '  --preview --json  返回单张随包 WebP 的 Base64（最多 4 MiB），不返回本机路径。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final sub = args.isEmpty ? 'list' : args.first;
    final value = args.length > 1 ? args[1].trim() : '';
    final imageIndex = args.length == 3 ? int.tryParse(args[2]) : null;
    final valid = switch (sub) {
      'list' => args.length <= 1 || (args.length == 2 && value.isNotEmpty),
      'search' || 'read' => args.length == 2 && value.isNotEmpty,
      'image' => value.isNotEmpty && imageIndex != null && imageIndex > 0,
      _ => false,
    };
    if (!valid) {
      throw CliUsageException(usage);
    }
    final preview = ctx.options.boolOf('preview');
    if (ctx.options.has('preview') &&
        (sub != 'image' || !preview || !ctx.options.boolOf('json') ||
            ctx.options.has('human') || ctx.options.has('output'))) {
      throw CliUsageException('图片预览须用 wiki image PAGE_ID INDEX --preview --json。');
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
        final path = value.isEmpty ? [catalog.root] : catalog.pathTo(value);
        if (path.isEmpty) throw CliUsageException('没有这个百科页面 ID。');
        final page = path.last;
        return CliCommandResult({
          'source': _source(catalog.source),
          if (value.isEmpty) 'root': _tree(page),
          if (value.isNotEmpty) ...{
            'path': [for (final part in path) _page(part)],
            'children': [
              for (final child in page.children)
                {..._page(child), 'hasChildren': child.hasChildren},
            ],
          },
        }, meta: meta, human: _humanDirectory(path));
      case 'read':
      case 'image':
        final page = catalog.byId(value);
        if (page == null) throw CliUsageException('没有这个百科页面 ID。');
        final ({String? markdown, List<WikiBlock> blocks}) article;
        try {
          article = await library.article(page);
        } catch (_) {
          throw CliException(CliErrorCode.unavailable, '读不到该页的正文资产。');
        }
        final images = article.blocks.where((b) => b.kind == WikiBlockKind.image).toList();
        if (sub == 'image') {
          final index = imageIndex!;
          if (index > images.length) throw CliUsageException('该页没有这个图片序号。');
          final image = images[index - 1];
          final selection = {
            'pageId': page.id, 'imageIndex': index,
            'asset': image.imageAsset, 'caption': image.caption,
          };
          if (preview) {
            final String base64;
            try {
              final bytes = await ctx.kernel.campusWikiImagePreview(
                image.imageAsset,
                assetsDirOverride: ctx.options.opt('assets-dir'),
              );
              base64 = base64Encode(bytes);
            } catch (_) {
              throw CliException(CliErrorCode.unavailable, '该页图片无法预览。');
            }
            return CliCommandResult({
              ...selection, 'mimeType': 'image/webp', 'base64': base64,
            }, meta: meta);
          }
          final String path;
          try {
            path = await ctx.kernel.campusWikiImagePath(
              image.imageAsset,
              assetsDirOverride: ctx.options.opt('assets-dir'),
            );
          } catch (_) {
            throw CliException(CliErrorCode.unavailable, '找不到随包收录的图片。');
          }
          return CliCommandResult({
            ...selection, 'path': path,
          }, meta: meta, human: path);
        }
        final emptyState = page.articleEmptyState(hasBlocks: article.blocks.isNotEmpty);
        var nextImageIndex = 0;
        return CliCommandResult({
          ..._tree(page),
          'markdown': article.markdown,
          'emptyState': emptyState == null
              ? null
              : {'reason': emptyState.reason, 'message': emptyState.message},
          'blocks': [
            for (final block in article.blocks)
              _block(block, block.kind == WikiBlockKind.image ? ++nextImageIndex : null),
          ],
          'path': [for (final part in catalog.pathTo(value)) _page(part)],
          'source': _source(catalog.source),
        }, meta: meta, human: emptyState == null ? [
          ?article.markdown,
          for (final (i, image) in images.indexed)
            '图片 ${i + 1}${image.caption.isEmpty ? '' : ' · ${image.caption}'} → '
            'sjxufe wiki image ${page.id} ${i + 1}',
        ].join('\n') : [
          page.title,
          emptyState.message,
          if (page.hasChildren) '查看子页：sjxufe wiki list ${page.id}',
        ].join('\n'));
      default:
        final titles = searchTitles(catalog, value, limit: limit ?? 60);
        final bodies = ctx.options.boolOf('titles-only')
            ? null
            : searchBodyIndex(catalog, value, await library.bodies(catalog), limit: limit ?? 60);
        List<Map<String, Object?>> hits(List<CampusWikiHit> items) => [
          for (final hit in items) {
            ..._page(hit.page), 'snippet': hitSnippet(hit.snippet, value),
            if (!hit.inBody) 'location': wikiTitleHitLocation(catalog, hit.page.id),
          },
        ];
        final bodyHits = bodies?.hits ?? const <CampusWikiHit>[];
        final unavailable = bodies?.unavailablePageIds ?? const <String>[];
        final display = wikiSearchDisplay(value,
          titleHitCount: titles.length,
          bodyHitCount: bodyHits.length,
          unavailablePageCount: unavailable.length,
          bodyStatus: bodies?.status,
        );
        return CliCommandResult({
          'query': value,
          'titleHits': hits(titles),
          'bodyHits': hits(bodyHits),
          'bodySearch': {
            'status': bodies?.status.name ?? 'not_requested',
            'unavailablePageIds': unavailable,
          },
          'display': {
            'emptyMessage': display.emptyMessage,
            'emptySuggestion': display.emptySuggestion,
            'coverageMessage': display.coverageMessage,
            'showBodyHits': display.showBodyHits,
            'bodyEmptyMessage': display.bodyEmptyMessage,
          },
        }, meta: meta, human: _humanSearch(
          catalog, value, titles, bodyHits, display,
        ));
    }
  }

  static String _humanDirectory(List<CampusWikiPage> path) {
    final page = path.last;
    return [
      path.map((part) => part.title).join(' › '),
      if (page.children.isEmpty) '没有子页。',
      for (final child in page.children)
        '${child.title} [${child.id}]'
        '${child.hasChildren ? ' · 可展开' : ''}'
        '${child.hasContent ? ' · 有正文' : ''}',
    ].join('\n');
  }

  static String _humanSearch(
    CampusWikiCatalog catalog,
    String query,
    List<CampusWikiHit> titleHits,
    List<CampusWikiHit> bodyHits,
    WikiSearchDisplay display,
  ) {
    if (display.emptyMessage case final message?) {
      return '$message\n${display.emptySuggestion}';
    }
    final lines = <String>[?display.coverageMessage];
    if (titleHits.isNotEmpty) {
      lines.add('$wikiTitleHitHeading（${titleHits.length}）');
      for (final hit in titleHits) {
        lines.add('${hit.page.title} [${hit.page.id}]');
        final location = wikiTitleHitLocation(catalog, hit.page.id);
        if (location.isNotEmpty) lines.add('  $location');
      }
    }
    if (display.showBodyHits) {
      lines.add('$wikiBodyHitHeading（${bodyHits.length}）');
      if (display.bodyEmptyMessage case final message?) lines.add(message);
      for (final hit in bodyHits) {
        lines.add('${hit.page.title} [${hit.page.id}]');
        lines.add('  ${hitSnippet(hit.snippet, query)}');
      }
    }
    return lines.join('\n');
  }

  static Map<String, Object?> _source(CampusWikiSource source) => {
    'title': source.title, 'platform': source.platform,
    'capturedAt': source.capturedAt, 'note': source.note,
  };

  static Map<String, Object?> _block(WikiBlock block, int? imageIndex) => {
    'kind': block.kind.name,
    ...switch (block.kind) {
      WikiBlockKind.heading => {'text': block.text, 'level': block.level},
      WikiBlockKind.para || WikiBlockKind.bullet => {'text': block.text},
      WikiBlockKind.table => {
        'headers': block.table!.headers, 'rows': block.table!.rows,
      },
      WikiBlockKind.image => {
        'asset': block.imageAsset, 'caption': block.caption, 'imageIndex': imageIndex,
      },
    },
  };

  static Map<String, Object?> _page(CampusWikiPage page) => {
    'id': page.id, 'title': page.title, 'hasContent': page.hasContent,
    if (page.icon.isNotEmpty) 'icon': page.icon,
  };

  static Map<String, Object?> _tree(CampusWikiPage page) => {
    ..._page(page), 'children': [for (final child in page.children) _tree(child)],
  };
}
