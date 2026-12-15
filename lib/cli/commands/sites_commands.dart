import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/features/site_nav/domain/campus_site.dart';

class SitesCommand extends CliCommand {
  SitesCommand({Future<void> Function(Uri)? openExternal})
    : _openExternal = openExternal ?? openExternalUrl;

  final Future<void> Function(Uri) _openExternal;

  @override
  String get name => 'sites';

  @override
  String get summary => '查询校园网站目录与收藏';

  @override
  String get usage =>
      'sjxufe sites [list] [--query TEXT] [--category ID] [--hot] [--favorites] [--human]\n'
      'sjxufe sites favorite|unfavorite URL\n'
      'sjxufe sites open URL';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'open' ? CliCachedMode.unavailable : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final sub = args.isEmpty ? 'list' : args.first;
    if (sub == 'open') {
      if (args.length != 2) throw CliUsageException(usage);
      if (ctx.offline) {
        throw CliException(CliErrorCode.cacheMiss, '离线模式不会打开浏览器。');
      }
      final requestedUrl = args[1];
      final directory = await ctx.kernel.findCampusSites();
      final site = directory.sections
          .expand((section) => section.sites)
          .where((candidate) => candidate.url == requestedUrl)
          .firstOrNull;
      if (site == null) {
        throw CliUsageException('只能打开网站目录中列出的 URL；先运行 sites list。');
      }
      final uri = Uri.tryParse(site.url);
      if (uri == null) throw CliUsageException('网站目录中的地址无效。');
      ctx.ensureActive();
      await _openExternal(uri);
      return CliCommandResult({
        'name': site.name,
        'url': site.url,
        'opened': true,
      }, meta: {'source': 'local'}, human: '已将网站地址交给系统启动器：${site.url}');
    }
    if (sub == 'favorite' || sub == 'unfavorite') {
      if (ctx.offline) {
        throw CliUsageException('修改收藏不能与 --cached 一起使用。');
      }
      if (args.length != 2) throw CliUsageException(usage);
      final url = args[1];
      final favorite = sub == 'favorite';
      if (!await ctx.kernel.setCampusSiteFavorite(url, favorite: favorite)) {
        throw CliUsageException('目录中没有这个 URL；请使用 sites 返回的 url。');
      }
      return CliCommandResult({'url': url, 'favorite': favorite});
    }
    if (sub != 'list' || args.length > 1) throw CliUsageException(usage);

    final categoryId = ctx.options.opt('category');
    final categories = CampusSiteCategory.values;
    final category = categories.where((c) => c.name == categoryId).firstOrNull;
    if (ctx.options.has('category') && category == null) {
      final ids = categories.map((c) => c.name).join(', ');
      throw CliUsageException('分类必须为：$ids。');
    }
    if (ctx.options.has('query') && ctx.options.opt('query') == null) {
      throw CliUsageException('--query 需要提供关键词。');
    }
    final result = await ctx.kernel.findCampusSites(
      query: ctx.options.optOr('query', ''), category: category,
      hotOnly: ctx.options.boolOf('hot'), favoritesOnly: ctx.options.boolOf('favorites'),
    );
    return CliCommandResult({
      'summary': {
        'totalCount': result.totalCount,
        'favoriteCount': result.favoriteCount,
        'hotCount': result.hotCount,
        'matchCount': result.matchCount,
        'filtering': result.filtering,
      },
      'emptyReason': result.emptyReason?.code,
      'emptyMessage': result.emptyReason?.message,
      'categories': [
        for (final c in categories)
          {'id': c.name, 'title': c.title, 'count': result.categoryCounts[c]},
      ],
      'sections': [
        for (final section in result.sections) {
          'id': section.key, 'title': section.title,
          'sites': [
            for (final site in section.sites) {
              'name': site.name, 'url': site.url, 'host': site.host,
              'category': site.category.name, 'hot': site.hot, 'note': site.note,
              'favorite': result.favorites.contains(site.key),
            },
          ],
        },
      ],
    }, meta: {'source': 'local'}, human: _humanList(result));
  }

  String _humanList(CampusSiteBrowse result) {
    final out = StringBuffer()..writeln(result.summaryText);
    if (result.emptyReason case final empty?) {
      out.writeln(empty.title);
      if (empty == CampusSiteEmptyReason.noFavorites) {
        out.writeln('收藏站点：sjxufe sites favorite URL');
      }
    } else {
      for (final section in result.sections) {
        out
          ..writeln()
          ..writeln('${section.title}（${section.sites.length}）');
        for (final site in section.sites) {
          out.writeln([
            site.name,
            if (site.hot) '常用',
            if (result.favorites.contains(site.key)) '已收藏',
          ].join(' · '));
          out.writeln('  ${site.url}');
          if (site.note case final note?) out.writeln('  $note');
        }
      }
    }
    return out.toString().trimRight();
  }
}
