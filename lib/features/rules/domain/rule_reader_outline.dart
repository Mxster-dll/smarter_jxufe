import 'doc_blocks.dart';
import 'rule_doc.dart';

enum RuleOutlineKind { chapter, section }

/// 指向 [DocArticle.blocks] 中的章标题或分类表格，下标从 0 开始。
typedef RuleOutlineEntry = ({RuleOutlineKind kind, String label, int blockIndex});

final _sectionPrefix = RegExp(r'^[一二三四五六七八九十]+、');
final _chapterTitle = RegExp(r'^(第[一二三四五六七八九十百零]+章)(.*)$');

bool isRuleCatalogSection(DocBlock block) =>
    block.kind == BlockKind.heading &&
    block.level >= 2 &&
    _sectionPrefix.hasMatch(block.text);

/// GUI 阅读器的跳转目录。分类表标题可能在提取时被集中到所有表格之前。
List<RuleOutlineEntry> ruleReaderOutline(DocArticle article, RuleTemplate template) {
  if (template != RuleTemplate.catalog) {
    return [
      for (final chapter in article.chapters)
        (kind: RuleOutlineKind.chapter, label: _prettyChapter(chapter.label),
          blockIndex: chapter.blockIndex),
    ];
  }

  final headings = <String>[];
  final tables = <({int blockIndex, String heading})>[];
  var current = '';
  for (var i = 0; i < article.blocks.length; i++) {
    final block = article.blocks[i];
    if (isRuleCatalogSection(block)) {
      current = block.text;
      headings.add(current);
    } else if (block.kind == BlockKind.table) {
      tables.add((blockIndex: i, heading: current));
    }
  }

  final seen = <String, int>{};
  String nearbyLabel(String heading) {
    if (heading.isEmpty) return '竞赛目录';
    final copies = seen.update(heading, (n) => n + 1, ifAbsent: () => 0);
    return copies == 0 ? heading : '$heading（续$copies）';
  }

  return [
    for (var i = 0; i < tables.length; i++)
      (kind: RuleOutlineKind.section,
        label: headings.length == tables.length ? headings[i] : nearbyLabel(tables[i].heading),
        blockIndex: tables[i].blockIndex),
  ];
}

String _prettyChapter(String text) {
  final match = _chapterTitle.firstMatch(text);
  if (match == null) return text;
  final rest = match.group(2)!.trim();
  return rest.isEmpty ? match.group(1)! : '${match.group(1)} $rest';
}
