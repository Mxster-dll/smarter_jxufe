import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/site_nav/domain/campus_site.dart';

class SitesCommand extends CliCommand {
  @override
  String get name => 'sites';

  @override
  String get summary => '查询校园网站目录与收藏';

  @override
  String get usage =>
      'sjxufe sites [list] [--query TEXT] [--category ID] [--hot] [--favorites]\n'
      'sjxufe sites favorite|unfavorite URL';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final sub = args.isEmpty ? 'list' : args.first;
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
      'categories': [for (final c in categories) {'id': c.name, 'title': c.title}],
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
    }, meta: {'source': 'local'});
  }
}
