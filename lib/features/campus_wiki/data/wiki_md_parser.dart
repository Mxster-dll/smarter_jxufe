import '../domain/wiki_block.dart';

/// 百科正文 md → [WikiBlock] 列表。
///
/// 本仓有「唯一实现」纪律，所以这里刻意**不复用** `rules/data/md_parser.dart`：
/// 那边解析的是 pdf2md v4 版式（`<table>` HTML、红头 / 文号 / 条号），而百科的 md 是
/// 从智能文档转写出来的**纯 GFM 子集** —— 标题 / 段落 / 短横线列表 / 管道表格 /
/// 图片。硬塞进老解析器只会让两边都被对方的口径绑住。
///
/// 版式约定（生成器 `tool/campus_wiki_build` 的输出）：
/// - `#` … `######` 标题；
/// - `- ` / `* ` / `1. ` 列表项；
/// - `|…|` 连续行 = 管道表格（第二行 `|---|---|` 分隔行会被吃掉）；
/// - `![alt](img/xxx.webp)` 独占一行 = 图片；
/// - `> ` 引用行按普通段落渲染（百科里的引用基本都是外链那一条）。
class WikiMdParser {
  static final _imgLine = RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)$');
  static final _imgInline = RegExp(r'!\[([^\]]*)\]\(([^)]+)\)');
  static final _sepRow = RegExp(r'^\|?[\s:|-]+\|?$');
  static final _bullet = RegExp(r'^\s*(?:[-*+]|\d+[.)])\s+(.*)$');

  const WikiMdParser();

  List<WikiBlock> parse(String md) {
    final lines = md.split('\n');
    final out = <WikiBlock>[];
    var i = 0;
    while (i < lines.length) {
      final raw = lines[i];
      final t = raw.trim();
      if (t.isEmpty) {
        i++;
        continue;
      }

      // 标题
      if (t.startsWith('#')) {
        final m = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
        if (m != null) {
          final text = _cleanInline(m.group(2)!);
          if (text.isNotEmpty) out.add(WikiBlock.heading(text, m.group(1)!.length));
          i++;
          continue;
        }
      }

      // 图片（独占一行）
      final img = _imgLine.firstMatch(t);
      if (img != null) {
        out.add(WikiBlock.image(_toAsset(img.group(2)!), img.group(1)!.trim()));
        i++;
        continue;
      }

      // 管道表格
      if (t.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length) {
          final r = lines[i].trim();
          if (!r.startsWith('|')) break;
          if (!_sepRow.hasMatch(r)) rows.add(_splitRow(r));
          i++;
        }
        if (rows.isNotEmpty) out.add(WikiBlock.tableBlock(WikiTable.fromRows(rows)));
        continue;
      }

      // 列表
      final b = _bullet.firstMatch(t);
      if (b != null) {
        final text = _cleanInline(b.group(1)!);
        if (text.isNotEmpty) out.add(WikiBlock.bullet(text));
        i++;
        continue;
      }

      // 普通段落（引用记号去掉；行内出现过的图片会被抽成独立块，按原顺序跟在段后）
      final inlineImages = <WikiBlock>[];
      for (final m in _imgInline.allMatches(t)) {
        inlineImages.add(
          WikiBlock.image(_toAsset(m.group(2)!), m.group(1)!.trim()),
        );
      }
      final text = _cleanInline(
        t.replaceFirst(RegExp(r'^>\s?'), '').replaceAll(_imgInline, ''),
      );
      if (text.isNotEmpty) out.add(WikiBlock.para(text));
      out.addAll(inlineImages);
      i++;
    }
    return out;
  }

  /// `img/xxx.webp` → `assets/campus_wiki/img/xxx.webp`。
  static String _toAsset(String path) {
    final p = path.trim();
    if (p.startsWith('assets/')) return p;
    if (p.startsWith('http')) return p;
    return 'assets/campus_wiki/$p';
  }

  static List<String> _splitRow(String row) {
    var s = row.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|')) s = s.substring(0, s.length - 1);
    return s.split('|').map((c) => _cleanInline(c)).toList();
  }

  /// 行内清洗：去掉强调记号、把 md 链接压成「文字（链接）」这种可读形式。
  static String _cleanInline(String s) {
    var out = s.trim();
    out = out.replaceAllMapped(
      RegExp(r'\[([^\]]*)\]\(([^)]*)\)'),
      (m) {
        final label = m.group(1)!.trim();
        final url = m.group(2)!.trim();
        return label.isEmpty ? url : label;
      },
    );
    out = out.replaceAll('**', '').replaceAll('`', '');
    return out.trim();
  }
}
