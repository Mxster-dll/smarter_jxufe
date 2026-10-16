/// 网费那两页**公开静态 HTML** 的领域模型与解析器。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑦ 的 7.5）：
/// **不内嵌 WebView、不做内置副本** —— `GET` 那两页 → 剥标签取文字 →
/// **用自己的 UI 渲染**。好处：学校改版自动跟上，又不用会话来开 WebView。
///
/// | 页 | 出处 | 内容 |
/// |---|---|---|
/// | 充值问题答疑 | `…/imageFile/charge02.html`（4155 B） | 4 问 4 答 + 两个报修电话 |
/// | 网费充值须知 | `…/imageFile/charge01.html`（1991 B） | 6 条（含「所有套餐计费周期都为 30 个日历日」） |
///
/// ⚠ **不引 HTML 解析库**（⑦ 验收 5）：那两页是纯静态 HTML，结构只有
/// `<p>` / `<h1>` / `<span>` / `<strong>` / `<br>`，**没有表格 / 图片 / 脚本 / 样式表** ——
/// 按块级闭合标签切块 + 剥标签 + 压空白就够了。
///
/// ⚠ **只取语义（问 / 答 / 条 / 电话），不取视觉**：学校那套是宋体 + 蓝色标题，
/// 本仓有自己的设计语言 —— 「问题N」这种加粗标题用我们自己的样式表达。
library;

/// 那两页的标识（key 落缓存、title 兜底标题、url 是**必须显示**的出处）。
enum ChargeDocKind {
  faq(
    'charge02',
    '充值问题答疑',
    'https://wxcourse.jxufe.cn/course_consumer/imageFile/charge02.html',
  ),
  notice(
    'charge01',
    '网费充值须知',
    'https://wxcourse.jxufe.cn/course_consumer/imageFile/charge01.html',
  );

  const ChargeDocKind(this.key, this.title, this.url);

  /// 缓存键与文件名。
  final String key;

  /// 页面标题（页面自己给了 `<h1>` 就用页面的）。
  final String title;

  /// 出处 URL（页脚必须原样显示）。
  final String url;
}

/// 一问一答。
class ChargeFaqItem {
  const ChargeFaqItem({
    required this.index,
    required this.question,
    required this.answer,
  });

  /// 「问题N」里的 N（认不出给空串）。
  final String index;

  /// 问题正文（**不含**「问题N：」前缀）。
  final String question;

  /// 答复正文（**不含**「答复：」前缀；没答出来给空串）。
  final String answer;

  ChargeFaqItem copyWith({String? answer}) => ChargeFaqItem(
    index: index,
    question: question,
    answer: answer ?? this.answer,
  );

  Map<String, dynamic> toJson() => {
    'index': index,
    'question': question,
    'answer': answer,
  };

  static ChargeFaqItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return ChargeFaqItem(
      index: raw['index']?.toString() ?? '',
      question: raw['question']?.toString() ?? '',
      answer: raw['answer']?.toString() ?? '',
    );
  }

  @override
  String toString() => 'ChargeFaqItem($index, $question)';
}

/// 解析 + 缓存元信息。
class ChargeDoc {
  const ChargeDoc({
    required this.kind,
    required this.title,
    this.items = const [],
    this.lines = const [],
    this.phones = '',
    required this.fetchedAt,
    this.fromCache = false,
    this.error,
  });

  /// 「取不到且没有缓存」时的形态：**什么都不编**，只带出处 URL 与原因，
  /// 由页面给出来源地址（⑦ 要求「不许空白页」）。
  factory ChargeDoc.unavailable({
    required ChargeDocKind kind,
    required String error,
  }) => ChargeDoc(
    kind: kind,
    title: kind.title,
    fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
    error: error,
  );

  final ChargeDocKind kind;

  /// 页面标题（`<h1>` 优先，取不到回落 [ChargeDocKind.title]）。
  final String title;

  /// 一问一答（答疑页有；须知页为空）。
  final List<ChargeFaqItem> items;

  /// 各类条目行（须知页的 6 条在这里；答疑页为空）。
  final List<String> lines;

  /// 报修电话（**学校公开电话，照原样展示**）。
  final String phones;

  /// 抓取时刻 —— 页脚「更新于 HH:mm:ss」用的就是它。
  final DateTime fetchedAt;

  /// 本次是不是**回退到上次缓存**（断网时为真）。
  final bool fromCache;

  /// 取不到时的原因（有缓存时也填：页面要如实说「这次没取到，下面是上次的」）。
  final String? error;

  /// 出处 URL（页脚必须显示）。
  String get sourceUrl => kind.url;

  /// 有没有真内容（没有就该走「取不到」那套文案，不是空白）。
  bool get hasContent =>
      items.isNotEmpty || lines.isNotEmpty || phones.isNotEmpty;

  ChargeDoc copyWith({
    String? title,
    List<ChargeFaqItem>? items,
    List<String>? lines,
    String? phones,
    DateTime? fetchedAt,
    bool? fromCache,
    String? error,
  }) => ChargeDoc(
    kind: kind,
    title: title ?? this.title,
    items: items ?? this.items,
    lines: lines ?? this.lines,
    phones: phones ?? this.phones,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    fromCache: fromCache ?? this.fromCache,
    error: error ?? this.error,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.key,
    'title': title,
    'items': [for (final i in items) i.toJson()],
    'lines': lines,
    'phones': phones,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  static ChargeDoc? fromJson(Object? raw, ChargeDocKind kind) {
    if (raw is! Map) return null;
    final items = <ChargeFaqItem>[];
    final rawItems = raw['items'];
    if (rawItems is List) {
      for (final item in rawItems) {
        final parsed = ChargeFaqItem.fromJson(item);
        if (parsed != null) items.add(parsed);
      }
    }
    final lines = <String>[];
    final rawLines = raw['lines'];
    if (rawLines is List) {
      for (final line in rawLines) {
        final text = line?.toString().trim() ?? '';
        if (text.isNotEmpty) lines.add(text);
      }
    }
    final fetchedAt = DateTime.tryParse(raw['fetchedAt']?.toString() ?? '');
    return ChargeDoc(
      kind: kind,
      title: raw['title']?.toString() ?? kind.title,
      items: items,
      lines: lines,
      phones: raw['phones']?.toString() ?? '',
      fetchedAt: fetchedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  String toString() =>
      'ChargeDoc(${kind.key}, ${items.length} 问, ${lines.length} 条, '
      '电话=${phones.isEmpty ? '—' : '有'}, 缓存=$fromCache)';
}

/// 「联系电话」这个小标题（解析器与页面共用一份，别各写一套）。
const String kChargePhoneLabel = '联系电话';

/// 解析一页（纯函数，时钟与 HTML 都从外面给）。
ChargeDoc parseChargeDoc(
  String html, {
  required ChargeDocKind kind,
  required DateTime fetchedAt,
  bool fromCache = false,
  String? error,
}) {
  final content = parseChargeHtml(html, kind: kind);
  return ChargeDoc(
    kind: kind,
    title: content.title,
    items: content.items,
    lines: content.lines,
    phones: content.phones,
    fetchedAt: fetchedAt,
    fromCache: fromCache,
    error: error,
  );
}

/// 解析结果（只有语义，没有缓存元信息）。
class ChargeDocContent {
  const ChargeDocContent({
    required this.title,
    required this.items,
    required this.lines,
    required this.phones,
  });

  final String title;
  final List<ChargeFaqItem> items;
  final List<String> lines;
  final String phones;
}

/// 把一页 HTML 解析成「问 / 答 / 条 / 电话」。
///
/// 口径（实测那两页的原文结构，2026-10-11）：
/// 1. 取 `<body>`；没有就整份当 body；
/// 2. `<h1>` 当标题（charge01 有「江西财经大学网费充值须知」，charge02 没有）；
/// 3. 按 `</p>` / `</h1>` **切块**，每块剥标签 + 压空白；
/// 4. 块以「问题N：」开头 → 新的一问；以「答复：」开头 → 填到上一问；
///    含「联系电话」→ 之后的行都算电话；其余进 [ChargeDocContent.lines]。
ChargeDocContent parseChargeHtml(String html, {required ChargeDocKind kind}) {
  final body = _bodyOf(html);
  final h1 = RegExp(
    r'<h1[^>]*>(.*?)</h1>',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(body);
  final title = h1 == null ? '' : _clean(h1.group(1)!);
  final rest = h1 == null
      ? body
      : body.replaceFirst(
          RegExp(r'<h1[^>]*>.*?</h1>', caseSensitive: false, dotAll: true),
          ' ',
        );

  final items = <ChargeFaqItem>[];
  final lines = <String>[];
  final phones = <String>[];
  var inPhones = false;

  for (final chunk in rest.split(
    RegExp(r'</p\s*>|</h1\s*>', caseSensitive: false),
  )) {
    final block = _clean(chunk);
    if (block.isEmpty) continue;
    for (final part in _splitByLabels(block)) {
      if (inPhones) {
        phones.add(part);
        continue;
      }
      final phoneAt = part.indexOf(kChargePhoneLabel);
      if (phoneAt >= 0) {
        inPhones = true;
        final tail = part
            .substring(phoneAt + kChargePhoneLabel.length)
            .replaceFirst(RegExp(r'^\s*[：:]\s*'), '')
            .trim();
        if (tail.isNotEmpty) phones.add(tail);
        continue;
      }
      final question = _questionOf(part);
      if (question != null) {
        items.add(question);
        continue;
      }
      final answer = _answerOf(part);
      if (answer != null && items.isNotEmpty) {
        final last = items.removeLast();
        // 答复可能分几块（学校换行折行）→ 拼起来，别丢后半段。
        items.add(
          last.copyWith(
            answer: last.answer.isEmpty ? answer : '${last.answer} $answer',
          ),
        );
        continue;
      }
      // 问题/答复之外的块：挂在上一问的答复后面（当续行），否则算一般条目。
      if (items.isNotEmpty && items.last.answer.isNotEmpty) {
        final last = items.removeLast();
        items.add(last.copyWith(answer: '${last.answer} $part'));
        continue;
      }
      lines.add(part);
    }
  }

  return ChargeDocContent(
    title: title.isEmpty ? kind.title : title,
    items: items,
    lines: lines,
    phones: phones.join(' ').trim(),
  );
}

// ---------- 内部工具 ----------

String _bodyOf(String html) {
  final match = RegExp(
    r'<body[^>]*>(.*?)</body>',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(html);
  return match?.group(1) ?? html;
}

/// 剥标签 + 解实体 + 压空白（**丢掉全部内联样式**：那些只是宋体与蓝色标题）。
String _clean(String raw) {
  var text = raw
      // 脚本 / 样式整段丢掉（那两页本来就没有，防御性）。
      .replaceAll(
        RegExp(r'<script[^>]*>.*?</script>', caseSensitive: false, dotAll: true),
        ' ',
      )
      .replaceAll(
        RegExp(r'<style[^>]*>.*?</style>', caseSensitive: false, dotAll: true),
        ' ',
      )
      // `<br>` = 换行 → 先变成空格，后面统一压空白。
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      // 剥标签（`<span style=…>` / `<strong>` / `<div>` … 一律只留下文字）。
      .replaceAll(RegExp(r'<[^>]*>'), '');
  text = _decodeEntities(text);
  // 压空白：换行 / 制表 / 连续空格 / `&nbsp;` 一律一个空格。
  text = text.replaceAll(RegExp(r'[\s\u00a0]+'), ' ').trim();
  // 学校是按版面**硬折行**的（`IPV4地址和DNS服务器地\n址都为自动获取`、
  // `麦庐园静庐A\n栋`）→ 中文与中文、中文与西文字母之间的换行空格要去掉，
  // 否则会把断词原样露给用户。
  //
  // ⚠ **数字两侧的空格留着**：那两处（`学生宿舍 7栋`、`（蛟桥园） 0791-…`）
  // 是学校自己的排版 —— 压掉会把两个报修电话粘成一串。
  text = _joinHardWrap(text);
  return text;
}

/// 去掉「硬折行」留下的空格（中文↔中文 / 中文↔西文字母）。
String _joinHardWrap(String text) {
  const cjk = r'[\u4e00-\u9fa5\u3000-\u303f\uff00-\uffef]';
  const latin = r'[A-Za-z]';
  return text
      .replaceAllMapped(RegExp('($cjk)\\s+($cjk)'), (m) => '${m[1]}${m[2]}')
      .replaceAllMapped(RegExp('($cjk)\\s+($latin)'), (m) => '${m[1]}${m[2]}')
      .replaceAllMapped(RegExp('($latin)\\s+($cjk)'), (m) => '${m[1]}${m[2]}');
}

/// 解最常见的 HTML 实体（`&amp;` 放最后，免得把 `&amp;lt;` 解成 `<`）。
String _decodeEntities(String text) {
  if (!text.contains('&')) return text;
  var out = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  out = out.replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
    final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
    return code == null ? m[0]! : String.fromCharCode(code);
  });
  return out.replaceAll('&amp;', '&');
}

/// 把一个块按「问题 / 答复」标签切段（学校哪天把两段并进一个 `<p>` 也不会错位）。
List<String> _splitByLabels(String text) {
  final rx = RegExp(r'问题\s*\d*\s*[：:]|答复\s*[：:]');
  final starts = [for (final m in rx.allMatches(text)) m.start];
  if (starts.isEmpty) return [text];
  final out = <String>[];
  if (starts.first > 0) out.add(text.substring(0, starts.first).trim());
  for (var i = 0; i < starts.length; i++) {
    final end = i + 1 < starts.length ? starts[i + 1] : text.length;
    final part = text.substring(starts[i], end).trim();
    if (part.isNotEmpty) out.add(part);
  }
  return out;
}

final RegExp _questionRx = RegExp(r'^问题\s*(\d*)\s*[：:]\s*(.*)$');
final RegExp _answerRx = RegExp(r'^答\s*复?\s*[：:]\s*(.*)$');

ChargeFaqItem? _questionOf(String part) {
  final match = _questionRx.firstMatch(part);
  if (match == null) return null;
  return ChargeFaqItem(
    index: match.group(1) ?? '',
    question: match.group(2)?.trim() ?? '',
    answer: '',
  );
}

String? _answerOf(String part) {
  if (part.startsWith('问题')) return null;
  final match = _answerRx.firstMatch(part);
  if (match == null) return null;
  return match.group(1)?.trim() ?? '';
}
