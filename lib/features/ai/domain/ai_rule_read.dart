/// CLI 规章摘录与 GUI AI 索引采用相同的 Markdown 分节口径。
library;

/// 一篇文档切出的一节。
class RuleSection {
  /// 标题路径（如 `第三章 学籍异动 › 第二节 转专业`；文档开头的散段用文档名）。
  final String path;

  /// 该节正文（已去掉 markdown 装饰）。
  final String body;

  /// 标题在文档里的顺序（0 = 文档开头到第一个标题之间的前言）。
  final int index;

  const RuleSection({
    required this.path,
    required this.body,
    required this.index,
  });

  /// 给模型看的片段（超长截断 —— 单节动辄上万字时不能整段回传）。
  String clip([int max = 1800]) =>
      body.length <= max ? body : '${body.substring(0, max)}…（本节较长，已被截断）';
}

/// 把 markdown 正文切成小节。
///
/// 切分口径：**每个标题（`#`~`###`）开一节**，标题之前的正文归到第 0 节。
/// 目录类文档（`template == catalog`，正文是大表格）没有标题层级 —— 按
/// 5000 字硬切，保证单节不会超长。
List<RuleSection> splitRuleSections(String markdown, {bool tableHeavy = false}) {
  final lines = markdown.split('\n');
  final sections = <RuleSection>[];
  final headingStack = <int, String>{};
  final buffer = StringBuffer();
  var index = 0;
  var currentPath = '';

  void flush() {
    final body = _cleanMarkdown(buffer.toString());
    buffer.clear();
    if (body.trim().isEmpty) return;
    sections.add(RuleSection(path: currentPath, body: body, index: index++));
  }

  for (final line in lines) {
    final match = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(line.trimRight());
    if (match != null && !tableHeavy) {
      flush();
      final level = match.group(1)!.length;
      final text = _stripInline(match.group(2)!.trim());
      // 同级或更深的旧标题作废，浅的保留 —— 于是 path 天然是「章 › 节」
      headingStack.removeWhere((k, _) => k >= level);
      headingStack[level] = text;
      final keys = headingStack.keys.toList()..sort();
      currentPath = [for (final k in keys) headingStack[k]!].join(' › ');
      continue;
    }
    buffer.writeln(line);
  }
  flush();

  // 无标题的目录类文档 + 标题下超长的条文，统一再按长度硬切
  return _splitLong(sections);
}

/// 把超长小节再按段落硬切（避免一节 80KB 直接撑爆上下文）。
List<RuleSection> _splitLong(List<RuleSection> sections, {int maxChars = 5000}) {
  final out = <RuleSection>[];
  var index = 0;
  for (final s in sections) {
    if (s.body.length <= maxChars) {
      out.add(RuleSection(path: s.path, body: s.body, index: index++));
      continue;
    }
    var offset = 0;
    var part = 1;
    while (offset < s.body.length) {
      var end = offset + maxChars;
      if (end >= s.body.length) {
        end = s.body.length;
      } else {
        final nl = s.body.lastIndexOf('\n', end);
        if (nl > offset + maxChars ~/ 2) end = nl;
      }
      out.add(
        RuleSection(
          path: '${s.path}（第 $part 段）',
          body: s.body.substring(offset, end),
          index: index++,
        ),
      );
      offset = end;
      part++;
    }
  }
  return out;
}

/// 去掉 markdown 装饰，留下给模型读的纯文本。
String _cleanMarkdown(String raw) {
  final lines = raw.split('\n');
  final out = <String>[];
  for (var line in lines) {
    final t = line.trimRight();
    if (t.trim().isEmpty) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      continue;
    }
    // 表格分隔行（|---|---|）没有信息量
    if (RegExp(r'^\s*\|?[\s:|-]+\|[\s:|-]*$').hasMatch(t) &&
        !RegExp(r'[A-Za-z0-9\u4e00-\u9fa5]').hasMatch(t)) {
      continue;
    }
    out.add(_stripInline(t));
  }
  // 折叠连续空行
  final text = out.join('\n');
  return text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// 行内装饰（`**粗**`、`*斜*`、`` `码` ``、`[文](链接)`、`![图](链接)`、HTML 标签）。
///
/// ⚠ 必须用 `replaceAllMapped` 而不是 `replaceAll` —— **Dart 的 `replaceAll`
/// 不解释 `$1`**，直接写 `replaceAll(re, r'$1')` 会把整行替换成字面量 `$1`
/// （实测把「**粗体**」变成了「$1」）。
String _stripInline(String line) {
  var t = line;
  t = t.replaceAllMapped(RegExp(r'!\[[^\]]*\]\([^)]*\)'), (_) => '');
  t = t.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1) ?? '');
  t = t.replaceAllMapped(RegExp(r'\*\*([^*]*)\*\*'), (m) => m.group(1) ?? '');
  t = t.replaceAllMapped(
    RegExp(r'(?<!\*)\*([^*]+)\*(?!\*)'),
    (m) => m.group(1) ?? '',
  );
  t = t.replaceAllMapped(RegExp(r'`([^`]*)`'), (m) => m.group(1) ?? '');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  return t.trim();
}
