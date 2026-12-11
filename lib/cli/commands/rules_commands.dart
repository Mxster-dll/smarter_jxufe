/// 校规库命令：`rules`（**完全离线**：随包资产 + 与 GUI 同一份解析器）。
///
/// 两件事：
/// - `sjxufe rules search <关键词> [--group 分类] [--limit N]`：在**标题/文号/分类**
///   与**正文全文**里找，返回命中片段；
/// - `sjxufe rules read <文档 id>`：返回 Markdown、结构化正文和相关文档。
///
/// 与 GUI 的唯一差别是「字节怎么读」：GUI 走 `rootBundle`，CLI 读 `assets/` 里的文件
/// （`AppKernel.rulesCatalog()` / `ruleMarkdown()` / `ruleArticle()`）。
/// 解析器 / 模型 / 目录格式完全共用，
/// 不存在第二套校规实现。
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/features/rules/domain/doc_blocks.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_reader_outline.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

/// `sjxufe rules` —— 校规检索 / 读原文。
class RulesCommand extends CliCommand {
  RulesCommand({Future<void> Function(String)? openPdf})
    : _openPdf = openPdf ?? openLocalPdf;

  final Future<void> Function(String) _openPdf;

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
      'sjxufe rules original <文档 id> [--open | --preview --json]\n'
      'sjxufe rules list [--group 分类] [--query 目录关键词]\n'
      '  --assets-dir <路径>   assets/ 的位置（默认从当前目录/可执行文件处向上找）';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final sub = ctx.options.rest.isEmpty ? 'list' : ctx.options.rest.first;
    final preview = ctx.options.boolOf('preview');
    if (ctx.options.has('preview')) {
      const allowed = {'preview', 'assets-dir', 'data-dir', 'timeout', 'json',
        'verbose', 'cached', 'no-refresh'};
      if (sub != 'original' || !preview || !ctx.options.boolOf('json') ||
          ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
        throw CliUsageException('校规原件预览须用 rules original DOC_ID --preview --json。', hint: usage);
      }
    }
    if (ctx.options.has('open')) {
      const allowed = {'open', 'assets-dir', 'data-dir', 'timeout', 'json', 'human',
        'verbose', 'cached', 'no-refresh'};
      if (sub != 'original' || !ctx.options.boolOf('open') ||
          ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
        throw CliUsageException('--open 仅用于按文档 ID 打开校规原件。', hint: usage);
      }
    }
    final assetsDir = ctx.options.opt('assets-dir');

    RulesCatalog catalog;
    try {
      catalog = await ctx.kernel.rulesCatalog(assetsDirOverride: assetsDir);
    } catch (e) {
      throw CliException(
        CliErrorCode.unavailable,
        preview ? '读不到校规目录。' : '读不到校规目录：$e',
        hint: '校规库是随包资产（assets/rules/…）。从仓库里跑，或编译 exe 时把 assets/ 一起放过去、'
            '并用 `--assets-dir <路径>` 指定。',
      );
    }

    switch (sub) {
      case 'read':
        return _read(ctx, catalog, assetsDir);
      case 'original':
        return _original(ctx, catalog);
      case 'search':
        return _search(ctx, catalog, assetsDir);
      case 'list':
        return _list(ctx, catalog);
      default:
        throw CliUsageException(
          'rules 只认 list / search / read / original（收到 "$sub"）',
          hint: '例子：`sjxufe rules search 竞赛 --limit 5`、`sjxufe rules read r01`',
        );
    }
  }

  /// `rules list` —— 目录（按分类分组，只给元信息）。
  Future<CliCommandResult> _list(CliRunContext ctx, RulesCatalog catalog) async {
    final group = ctx.options.opt('group');
    final query = ctx.options.opt('query')?.trim() ?? '';
    final families = [
      for (final entry in catalog.groupFamilies(query: query).entries)
        if (_matchesGroup(entry.key, group)) ...entry.value,
    ];
    final matchedIds = {
      for (final family in families)
        for (final member in family.members) member.doc.id,
    };
    final docs = [
      for (final doc in catalog.docs)
        if (query.isEmpty ? _matchesGroup(doc.group, group) : matchedIds.contains(doc.id)) doc,
    ];
    return CliCommandResult(
      {
        'count': docs.length,
        'groups': catalog.groups,
        'docs': [for (final d in docs) _docJson(d)],
        'families': [for (final family in families) _familyJson(family)],
      },
      meta: {'source': 'assets'},
      human: () {
        final lines = <String>['校规库：${docs.length} 篇'];
        if (families.isEmpty) {
          lines.add('未找到匹配的规则文件');
          return lines.join('\n');
        }
        final groupedFamilies = <String, List<RuleFamily>>{};
        for (final family in families) {
          groupedFamilies.putIfAbsent(family.group, () => []).add(family);
        }
        for (final entry in groupedFamilies.entries) {
          lines.add('');
          lines.add('【${entry.key}】');
          for (final family in entry.value) {
            final defaultDoc = family.defaultDoc;
            final yearLabel = defaultDoc.year.isEmpty
                ? '未标年份'
                : '${defaultDoc.year}年';
            lines.add(
              '  ${family.name}（默认：${defaultDoc.id} · '
              '${defaultDoc.title} · $yearLabel）',
            );
            for (final member in family.members) {
              lines.add('    ${member.doc.id} · ${member.label} · ${member.doc.title}');
            }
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
    String? assetsDir,
  ) async {
    final query = (ctx.options.rest.length > 1 ? ctx.options.rest[1] : '')
        .trim();
    if (query.isEmpty) {
      throw CliUsageException('缺关键词：`sjxufe rules search <关键词>`');
    }
    final parsedLimit = ctx.options.intOpt('limit');
    if (ctx.options.has('limit') && (parsedLimit == null || parsedLimit < 1)) {
      throw CliUsageException('--limit 必须是正整数。');
    }
    final limit = parsedLimit ?? 10;
    final group = ctx.options.opt('group');
    final docs = catalog.docs.where((d) => _matchesGroup(d.group, group)).toList();

    final hits = <Map<String, Object?>>[];
    final unavailableDocIds = <String>[];
    var scanned = 0;
    for (final doc in docs) {
      scanned++;
      final meta = '${doc.title} ${doc.wenhao ?? ''} ${doc.group} ${doc.year}';
      String? snippet;
      var inBody = false;
      if (meta.contains(query)) {
        snippet = doc.title;
      } else {
        // 正文全文找：命中位置前后各截一段（agent 读这一句就知道要不要 read 全文）。
        try {
          final md = await ctx.kernel.ruleMarkdown(
            doc,
            assetsDirOverride: assetsDir,
          );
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
          unavailableDocIds.add(doc.id);
          ctx.log('读 ${doc.id} 正文失败：$e');
        }
      }
      if (snippet == null) continue;
      hits.add({..._docJson(doc), 'inBody': inBody, 'snippet': snippet});
      if (hits.length >= limit) break;
    }

    if (scanned > 0 && unavailableDocIds.length == scanned) {
      throw CliException(CliErrorCode.unavailable, '没有读到任何候选校规的正文。');
    }
    final unscanned = docs.length - scanned;
    final complete = unavailableDocIds.isEmpty && unscanned == 0;
    final lines = [
      if (hits.isEmpty)
        complete ? '没有命中「$query」的校规' : '已读到的校规中没有命中「$query」',
      for (final h in hits)
        '[${h['id']}] ${h['title']}\n'
        '    ${h['group']}${h['wenhao'] == null ? '' : ' · ${h['wenhao']}'}'
        '${h['inBody'] == true ? '｜正文命中' : ''}\n'
        '    …${h['snippet']}…',
      if (!complete) '搜索未覆盖全部候选：${unavailableDocIds.length} 篇未能读取，$unscanned 篇未扫描。',
    ];
    return CliCommandResult(
      {
        'query': query, 'count': hits.length, 'hits': hits,
        'coverage': {
          'status': complete ? 'complete' : 'partial',
          'unavailableDocIds': unavailableDocIds,
          'unscannedCount': unscanned,
        },
      },
      meta: {'source': 'assets', 'scanned': scanned},
      human: lines.join('\n'),
    );
  }

  /// `rules read <id>` —— 返回 Markdown 原文及阅读器数据。
  Future<CliCommandResult> _read(
    CliRunContext ctx,
    RulesCatalog catalog,
    String? assetsDir,
  ) async {
    final doc = _document(ctx, catalog);
    final id = doc.id;
    final ({String markdown, DocArticle article}) result;
    try {
      result = await ctx.kernel.ruleArticle(
        doc,
        assetsDirOverride: assetsDir,
      );
    } catch (e) {
      throw CliException(CliErrorCode.unavailable, '读正文失败：$e');
    }
    final family = catalog.familyOf(id);
    final parentId = doc.parentId;
    final parent = parentId == null ? null : catalog.byId(parentId);
    return CliCommandResult({
      ..._docJson(doc),
      'markdown': result.markdown,
      'originalAsset': doc.pdfAsset,
      'blocks': [for (final block in result.article.blocks) _blockJson(block)],
      'chapters': [
        for (final chapter in result.article.chapters)
          {'label': chapter.label, 'blockIndex': chapter.blockIndex},
      ],
      'outline': [
        for (final entry in ruleReaderOutline(result.article, doc.template))
          {'kind': entry.kind.name, 'label': entry.label, 'blockIndex': entry.blockIndex},
      ],
      if (parent != null) 'parentNotice': _docJson(parent),
      'attachments': [for (final child in catalog.childrenOf(id)) _docJson(child)],
      if (family != null) 'family': _familyJson(family),
    }, meta: {'source': 'assets', 'chars': result.markdown.length}, human: result.markdown);
  }

  Future<CliCommandResult> _original(CliRunContext ctx, RulesCatalog catalog) async {
    final doc = _document(ctx, catalog);
    final open = ctx.options.boolOf('open');
    final assets = ctx.options.opt('assets-dir');
    final String path;
    try {
      if (ctx.options.boolOf('preview')) {
        final bytes = await ctx.kernel.ruleOriginalBytes(doc, assetsDirOverride: assets);
        return CliCommandResult({
          ..._docJson(doc), 'originalAsset': doc.pdfAsset,
          'mimeType': 'application/pdf', 'base64': base64Encode(bytes),
        }, meta: {'source': 'assets'});
      }
      path = open
          ? await ctx.kernel.ruleOriginalViewerPath(doc, assetsDirOverride: assets)
          : await ctx.kernel.ruleOriginalPath(doc, assetsDirOverride: assets);
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '找不到可用的随包校规 PDF 原件。');
    }
    if (open) {
      ctx.ensureActive();
      await _openPdf(path);
    }
    return CliCommandResult({
      ..._docJson(doc), 'originalAsset': doc.pdfAsset, 'path': path,
      if (open) 'launchRequested': true,
    }, meta: {'source': 'assets'}, human: open ? '已交给系统查看器：$path' : path);
  }

  RuleDoc _document(CliRunContext ctx, RulesCatalog catalog) {
    final args = ctx.options.rest;
    if (args.length != 2 || args[1].trim().isEmpty) {
      throw CliUsageException('用法：sjxufe rules ${args.first} <文档 id>');
    }
    final id = args[1].trim();
    final doc = catalog.byId(id);
    if (doc == null) {
      throw CliUsageException('没有 id = $id 的文档', hint: '可以用 rules list 或 rules search 找 id。');
    }
    return doc;
  }

  static Map<String, Object?> _familyJson(RuleFamily family) => {
    'name': family.name,
    'group': family.group,
    'defaultId': family.defaultDoc.id,
    'members': [
      for (final member in family.members) {..._docJson(member.doc), 'label': member.label},
    ],
  };

  static Map<String, Object?> _blockJson(DocBlock block) => {
    'kind': block.kind.name,
    if (block.kind == BlockKind.heading) 'level': block.level,
    if (block.table case final table?) ...{
      'headers': table.headers,
      'rows': table.rows,
      'spans': [
        for (final entry in table.spans.entries)
          {
            'row': entry.key ~/ table.columnCount,
            'column': entry.key % table.columnCount,
            'rowSpan': entry.value.rowSpan,
            'colSpan': entry.value.colSpan,
          },
      ],
    } else 'text': block.text,
  };

  static bool _matchesGroup(String name, String? group) =>
      name.contains(group?.trim() ?? '');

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
