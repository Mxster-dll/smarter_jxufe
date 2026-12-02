/// 校规库命令：`rules`（**完全离线**：随包资产 + 与 GUI 同一份解析器）。
///
/// 两件事：
/// - `sjxufe rules search <关键词> [--group 分类] [--limit N]`：在**标题/文号/分类**
///   与**正文全文**里找，返回命中片段；
/// - `sjxufe rules read <文档 id>`：直接返回该文档的 Markdown 原文（agent 最省事）。
///
/// 与 GUI 的唯一差别是「字节怎么读」：GUI 走 `rootBundle`，CLI 读 `assets/` 里的文件
/// （`AppKernel.rulesCatalog()` / `ruleMarkdown()`）。解析器 / 模型 / 目录格式完全共用，
/// 不存在第二套校规实现。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

/// `sjxufe rules` —— 校规检索 / 读原文。
class RulesCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  List<CliAiToolDescriptor> get aiToolDescriptors => const [
    CliAiToolDescriptor(
      spec: AiToolSpec(
        name: 'search_rules',
        description: '在学校规章制度全文库检索关键词，返回命中摘要和文档 id。规章问题先查这里。',
        parameters: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string'},
            'group': {'type': 'string'},
            'limit': {'type': 'integer', 'minimum': 1, 'maximum': 10},
          },
          'required': ['query'],
        },
      ),
      requiresAccount: false,
      cachedByDefault: true,
      invocation: _searchAi,
    ),
    CliAiToolDescriptor(
      spec: AiToolSpec(
        name: 'read_rule',
        description: '读取指定规章文档的完整正文。doc_id 应来自 search_rules 的结果。',
        parameters: {
          'type': 'object',
          'properties': {'doc_id': {'type': 'string'}},
          'required': ['doc_id'],
        },
      ),
      requiresAccount: false,
      cachedByDefault: true,
      invocation: _readAi,
    ),
  ];

  static CliAiToolInvocation _searchAi(Map<String, dynamic> args) {
    final query = args['query'];
    final group = args['group'];
    final limit = args['limit'];
    if (query is! String || query.trim().isEmpty) {
      throw CliUsageException('query 必须是非空字符串。');
    }
    if (group != null && group is! String) {
      throw CliUsageException('group 必须是字符串。');
    }
    if (limit != null && limit is! int) {
      throw CliUsageException('limit 必须是整数。');
    }
    return (
      positionals: ['search', query.trim()],
      flags: {
        'cached': 'true',
        if (group is String && group.trim().isNotEmpty) 'group': group.trim(),
        if (limit is int) 'limit': limit.toString(),
      },
    );
  }

  static CliAiToolInvocation _readAi(Map<String, dynamic> args) {
    final id = args['doc_id'];
    if (id is! String || id.trim().isEmpty) {
      throw CliUsageException('doc_id 必须是非空字符串。');
    }
    return (positionals: ['read', id.trim()], flags: const {'cached': 'true'});
  }

  @override
  String get name => 'rules';

  @override
  String get summary => '校规库检索与读全文（完全离线）';

  @override
  String get usage =>
      'sjxufe rules search <关键词> [--group 分类] [--limit 10]\n'
      'sjxufe rules read <文档 id>\n'
      'sjxufe rules list [--group 分类]\n'
      '  --assets-dir <路径>   assets/ 的位置（默认从当前目录/可执行文件处向上找）';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    ctx.kernel.assetsDir = ctx.options.opt('assets-dir') ?? ctx.kernel.assetsDir;
    final sub = ctx.options.rest.isEmpty ? 'list' : ctx.options.rest.first;

    RulesCatalog catalog;
    try {
      catalog = await ctx.kernel.rulesCatalog();
    } catch (e) {
      throw CliException(
        CliErrorCode.unavailable,
        '读不到校规目录：$e',
        hint: '校规库是随包资产（assets/rules/…）。从仓库里跑，或编译 exe 时把 assets/ 一起放过去、'
            '并用 `--assets-dir <路径>` 指定。',
      );
    }

    switch (sub) {
      case 'read':
        return _read(ctx, catalog);
      case 'search':
        return _search(ctx, catalog);
      case 'list':
        return _list(ctx, catalog);
      default:
        throw CliUsageException(
          'rules 只认 list / search / read（收到 "$sub"）',
          hint: '例子：`sjxufe rules search 竞赛 --limit 5`、`sjxufe rules read r01`',
        );
    }
  }

  /// `rules list` —— 目录（按分类分组，只给元信息）。
  Future<CliCommandResult> _list(CliRunContext ctx, RulesCatalog catalog) async {
    final group = ctx.options.opt('group');
    final docs = _filterGroup(catalog, group);
    return CliCommandResult(
      {
        'count': docs.length,
        'groups': catalog.groups,
        'docs': [for (final d in docs) _docJson(d)],
      },
      meta: {'source': 'assets'},
      human: () {
        final lines = <String>['校规库：${docs.length} 篇'];
        for (final g in catalog.groups) {
          final inGroup = docs.where((d) => d.group == g).toList();
          if (inGroup.isEmpty) continue;
          lines.add('');
          lines.add('【$g】');
          for (final d in inGroup) {
            lines.add('  ${d.id}  ${d.title}');
          }
        }
        return lines.join('\n');
      }(),
    );
  }

  /// `rules search <关键词>` —— 标题/文号/正文全文都算命中。
  Future<CliCommandResult> _search(
    CliRunContext ctx,
    RulesCatalog catalog,
  ) async {
    final query = (ctx.options.rest.length > 1 ? ctx.options.rest[1] : '')
        .trim();
    if (query.isEmpty) {
      throw CliUsageException('缺关键词：`sjxufe rules search <关键词>`');
    }
    final limit = ctx.options.intOpt('limit') ?? 10;
    final docs = _filterGroup(catalog, ctx.options.opt('group'));

    final hits = <Map<String, Object?>>[];
    for (final doc in docs) {
      final meta = '${doc.title} ${doc.wenhao ?? ''} ${doc.group} ${doc.year}';
      String? snippet;
      var inBody = false;
      if (meta.contains(query)) {
        snippet = doc.title;
      } else {
        // 正文全文找：命中位置前后各截一段（agent 读这一句就知道要不要 read 全文）。
        try {
          final md = await ctx.kernel.ruleMarkdown(doc);
          final idx = md.indexOf(query);
          if (idx >= 0) {
            inBody = true;
            final start = (idx - 60).clamp(0, md.length);
            final end = (idx + query.length + 60).clamp(0, md.length);
            snippet = md
                .substring(start, end)
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
          }
        } catch (e) {
          ctx.log('读 ${doc.id} 正文失败：$e');
        }
      }
      if (snippet == null) continue;
      hits.add({..._docJson(doc), 'inBody': inBody, 'snippet': snippet});
      if (hits.length >= limit) break;
    }

    return CliCommandResult(
      {'query': query, 'count': hits.length, 'hits': hits},
      meta: {'source': 'assets', 'scanned': docs.length},
      human: hits.isEmpty
          ? '没有命中「$query」的校规（扫了 ${docs.length} 篇）'
          : hits
                .map(
                  (h) =>
                      '[${h['id']}] ${h['title']}\n'
                      '    ${h['group']}${h['wenhao'] == null ? '' : ' · ${h['wenhao']}'}'
                      '${h['inBody'] == true ? '｜正文命中' : ''}\n'
                      '    …${h['snippet']}…',
                )
                .join('\n'),
    );
  }

  /// `rules read <id>` —— 返回 Markdown 原文。
  Future<CliCommandResult> _read(
    CliRunContext ctx,
    RulesCatalog catalog,
  ) async {
    final id = (ctx.options.rest.length > 1 ? ctx.options.rest[1] : '').trim();
    if (id.isEmpty) {
      throw CliUsageException('缺文档 id：`sjxufe rules read <id>`（可用 `rules search` 找 id）');
    }
    RuleDoc? doc;
    for (final d in catalog.docs) {
      if (d.id == id) {
        doc = d;
        break;
      }
    }
    if (doc == null) {
      throw CliUsageException(
        '没有 id = $id 的文档',
        hint: '`sjxufe rules list` 看全部 id，或 `rules search <关键词>` 找。',
      );
    }
    String markdown;
    try {
      markdown = await ctx.kernel.ruleMarkdown(doc);
    } catch (e) {
      throw CliException(CliErrorCode.unavailable, '读正文失败：$e');
    }
    return CliCommandResult(
      {..._docJson(doc), 'markdown': markdown},
      meta: {'source': 'assets', 'chars': markdown.length},
      human: markdown,
    );
  }

  static List<RuleDoc> _filterGroup(RulesCatalog catalog, String? group) {
    if (group == null || group.trim().isEmpty) return catalog.docs;
    final g = group.trim();
    return catalog.docs.where((d) => d.group.contains(g)).toList();
  }

  static Map<String, Object?> _docJson(RuleDoc d) => {
    'id': d.id,
    'title': d.title,
    'group': d.group,
    'year': d.year,
    if (d.wenhao != null) 'wenhao': d.wenhao,
    if (d.date != null) 'date': d.date,
    'template': d.template.name,
    if (d.kind != null) 'kind': d.kind!.name,
    if (d.parentId != null) 'parentId': d.parentId,
  };
}
