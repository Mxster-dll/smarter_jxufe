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
import 'package:smarter_jxufe/features/ai/domain/ai_rule_read.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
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
        description: '按 doc_id 或标题关键词读校规。指定 section 只读匹配小节，省略则返回章节目录和开头。',
        parameters: {
          'type': 'object',
          'properties': {
            'doc_id': {'type': 'string', 'description': '优先使用 search_rules 给出的文档 ID'},
            'title': {'type': 'string', 'description': '文档标题关键词'},
            'section': {'type': 'string', 'description': '小节标题路径关键词'},
          },
        },
      ),
      requiresAccount: false,
      cachedByDefault: true,
      invocation: _readAi,
      projectResult: _projectReadAi,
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
    String? text(String key) {
      final value = args[key];
      if (value == null) return null;
      if (value is! String) throw CliUsageException('$key 必须为字符串。');
      return value.trim().isEmpty ? null : value.trim();
    }
    final id = text('doc_id') ?? text('docId');
    final title = text('title');
    text('section');
    if (id == null && title == null) throw CliUsageException('需要 doc_id 或 title。');
    return (positionals: ['read', ?id], flags: {
      'cached': 'true', 'ai-rule-read': 'true', 'ai-title': ?title,
    });
  }

  static AiToolResult _projectReadAi(CliCommandResult result, Map<String, dynamic> args, DateTime _) {
    final sections = (result as _AiRuleDocument).sections;
    if (sections.isEmpty) return const AiToolResult.fail('没有匹配的可读校规，请先用 search_rules 检索。');
    final meta = cliAiScalarFields(result.data, [
      'id', 'title', 'group', 'year', 'wenhao', 'date', 'template', 'kind', 'parentId',
    ]);
    List<String> toc(int limit) => [
      for (final s in sections.take(limit)) s.path,
      if (sections.length > limit) '…（其余省略）',
    ];
    final section = (args['section'] as String?)?.trim();
    if (section == null || section.isEmpty) {
      return cliAiJsonResult({
        ...meta, 'sectionCount': sections.length, 'sections': toc(40),
        'openingSection': sections.first.path, 'markdown': sections.first.clip(2000),
      });
    }
    final matches = sections.where((s) => s.path.contains(section)).take(3).toList();
    if (matches.isEmpty) {
      return AiToolResult.fail('《${meta['title']}》里没有标题含「$section」的小节。\n'
          '章节目录：\n${toc(60).join('\n')}');
    }
    return cliAiJsonResult({
      ...meta, 'sections': [for (final s in matches) s.path],
      'markdown': matches.map((s) => s.clip(4000)).join('\n'),
    });
  }

  @override
  String get name => 'rules';

  @override
  String get summary => '校规库检索、目录跳转与全文阅读（完全离线）';

  @override
  String get usage =>
      'sjxufe rules search <关键词> [--group 分类] [--limit 10]\n'
      'sjxufe rules outline <文档 id> [--human]\n'
      'sjxufe rules read <文档 id> [--block-index N] [--human]\n'
      '  --block-index N   只读目录中 blockIndex 为 N 的章节或分类表（从 0 开始）\n'
      'sjxufe rules original <文档 id> [--open | --preview --json]\n'
      'sjxufe rules list [--group 分类] [--query 目录关键词]\n'
      '  --assets-dir <路径>   assets/ 的位置（默认从当前目录/可执行文件处向上找）';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final sub = ctx.options.rest.isEmpty ? 'list' : ctx.options.rest.first;
    if (sub == 'outline' || ctx.options.has('block-index')) {
      final allowed = {'assets-dir', 'data-dir', 'timeout', 'json', 'human',
        'verbose', 'cached', 'no-refresh', if (sub == 'read') 'block-index'};
      if (ctx.options.rest.length != 2 || ctx.options.rest.last.trim().isEmpty ||
          ctx.options.flags.keys.any((key) => !allowed.contains(key)) ||
          (sub == 'read' && (ctx.options.intOpt('block-index') ?? -1) < 0)) {
        throw CliUsageException(usage);
      }
    }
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
      case 'outline':
        return _read(ctx, catalog, assetsDir);
      case 'read':
        if (ctx.options.boolOf('ai-rule-read')) return _readForAi(ctx, catalog, assetsDir);
        return _read(ctx, catalog, assetsDir);
      case 'original':
        return _original(ctx, catalog);
      case 'search':
        return _search(ctx, catalog, assetsDir);
      case 'list':
        return _list(ctx, catalog);
      default:
        throw CliUsageException(
          'rules 只认 list / search / outline / read / original（收到 "$sub"）',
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

  Future<CliCommandResult> _readForAi(CliRunContext ctx, RulesCatalog catalog, String? assetsDir) async {
    final id = ctx.options.rest.skip(1).firstOrNull;
    final title = ctx.options.flags['ai-title'];
    final candidates = {
      if (id != null) ?catalog.byId(id),
      if (title != null) ...[
        ...catalog.docs.where((d) => d.title == title),
        ...catalog.docs.where((d) => d.title.contains(title)),
        ?catalog.byId(title),
      ],
    };
    for (final doc in candidates) {
      final String markdown;
      try {
        markdown = await ctx.kernel.ruleMarkdown(doc, assetsDirOverride: assetsDir);
      } catch (_) {
        continue; // GUI 的 AI 索引同样跳过读不到的文档。
      }
      final sections = splitRuleSections(markdown, tableHeavy: doc.template == RuleTemplate.catalog);
      if (sections.isNotEmpty) return _AiRuleDocument(_docJson(doc), sections);
    }
    return _AiRuleDocument(const {}, const []);
  }

  /// 目录、局部阅读与原文共用一次解析及 GUI 的跳转目标。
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
    final outline = ruleReaderOutline(result.article, doc.template);
    final index = ctx.options.intOpt('block-index');
    if (index != null) {
      final position = outline.indexWhere((entry) => entry.blockIndex == index);
      if (position < 0) {
        throw CliUsageException('该位置不是阅读器的目录项。', hint: '用 rules outline $id 查看可选的 blockIndex。');
      }
      final entry = outline[position];
      final end = entry.kind == RuleOutlineKind.section ? index + 1
          : outline.elementAtOrNull(position + 1)?.blockIndex ?? result.article.blocks.length;
      final blocks = result.article.blocks.sublist(index, end);
      return CliCommandResult({
        ..._docJson(doc),
        'selection': _outlineJson(entry),
        'blocks': [for (final block in blocks) _blockJson(block)],
      }, meta: const {'source': 'assets'}, human: [
        doc.title,
        entry.label,
        for (final block in blocks.skip(entry.kind == RuleOutlineKind.chapter ? 1 : 0))
          if (block.table case final table?) ...[
            table.headers.join(' | '),
            for (final row in table.rows) row.join(' | '),
          ] else block.text,
      ].join('\n'));
    }
    final family = catalog.familyOf(id);
    final parentId = doc.parentId;
    final parent = parentId == null ? null : catalog.byId(parentId);
    final children = catalog.childrenOf(id);
    final original = [
      'rules', 'original', id,
      if (assetsDir != null) ...['--assets-dir', assetsDir],
    ];
    final navigation = {
      'outline': [for (final entry in outline) _outlineJson(entry)],
      'originalActions': {
        'openArgv': [...original, '--open'],
        'previewArgv': [...original, '--preview', '--json'],
      },
      if (parent != null) 'parentNotice': _docJson(parent),
      'attachments': [for (final child in children) _docJson(child)],
      if (family != null) 'family': _familyJson(family),
    };
    if (ctx.options.rest.first == 'outline') {
      return CliCommandResult({
        ..._docJson(doc), ...navigation,
      }, meta: const {'source': 'assets'}, human: [
        '${doc.title} [$id]',
        '打开原件：rules original $id --open'
            '${assetsDir == null ? '' : '（沿用同一 --assets-dir）'}',
        if (outline.isEmpty) '没有可跳转的目录项，查看全文：rules read $id',
        for (final entry in outline) '${entry.label} → rules read $id --block-index ${entry.blockIndex}',
        if (parent != null) '所属通知：${parent.title} → rules read ${parent.id}',
        for (final child in children) '附件：${child.title} → rules read ${child.id}',
        if (family != null)
          for (final member in family.members)
            if (member.doc.id != id) '其他版本：${member.label} → rules read ${member.doc.id}',
      ].join('\n'));
    }
    return CliCommandResult({
      ..._docJson(doc),
      'markdown': result.markdown,
      'originalAsset': doc.pdfAsset,
      'blocks': [for (final block in result.article.blocks) _blockJson(block)],
      'chapters': [
        for (final chapter in result.article.chapters)
          {'label': chapter.label, 'blockIndex': chapter.blockIndex},
      ],
      ...navigation,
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

  static Map<String, Object?> _outlineJson(RuleOutlineEntry entry) => {
    'kind': entry.kind.name, 'label': entry.label, 'blockIndex': entry.blockIndex,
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

class _AiRuleDocument extends CliCommandResult {
  _AiRuleDocument(super.data, this.sections);
  final List<RuleSection> sections;
}
