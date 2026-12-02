/// 学习通 · 通知正文的**块**（把 `rtf_content` 的 HTML 拆成能画的东西）。
///
/// 为什么要有这一层（2026-10-17 抓原页面实测）：
/// 收件箱接口 `getNoticeList` 的每条通知里本来就带 **`rtf_content`（富文本 HTML）**，
/// 实测标签是 `<p>` / `<br>` / `<div>` 那一套（样例：7 个 `<p>`、2 个 `<br>`、1 个 `<div>`、
/// 1 个 `<iframe>`；别的通知里也有 `<img>`）。原页面的详情是 SPA 壳 + XHR 渲染的，
/// 数据就是这份 `rtf_content` —— 所以**不用再请求一次详情页**，把它拆块画出来即可。
///
/// ⚠ 本模块**不引 HTML 渲染库**（依赖纪律）：只认「段落 / 图片 / 内嵌页」三类块，
/// 其余标签一律剥掉、实体解码、空白收拢。够用且可测。
library;

/// 正文里的一块。
sealed class ChaoxingNoticeBlock {
  const ChaoxingNoticeBlock();
}

/// 一段文字。
final class ChaoxingNoticeText extends ChaoxingNoticeBlock {
  const ChaoxingNoticeText(this.text);
  final String text;
}

/// 一张图片（`<img src>`）。
final class ChaoxingNoticeImage extends ChaoxingNoticeBlock {
  const ChaoxingNoticeImage(this.url);
  final String url;
}

/// 一个内嵌页（`<iframe src>`）——App 里打不开（要学习通会话），只做提示。
final class ChaoxingNoticeEmbed extends ChaoxingNoticeBlock {
  const ChaoxingNoticeEmbed(this.url);
  final String url;
}

final RegExp _tag = RegExp(r'<(/?)([a-zA-Z][\w]*)([^>]*)>');

/// 把富文本 HTML 拆成块（顺序即原顺序）。
///
/// 规则：
/// - `p` / `div` / `br` / `li` / `tr` / `h1..h6` 结束当前段（`br` 只断行、不产生空段）；
/// - `img` → [ChaoxingNoticeImage]（`src` 为空则丢）；
/// - `iframe` → [ChaoxingNoticeEmbed]；
/// - 其余标签剥掉，文字按 [ChaoxingNoticeText] 出（实体解码 + 收拢空白 + trim，空段丢弃）。
List<ChaoxingNoticeBlock> chaoxingNoticeBlocks(String? rtfHtml) {
  final raw = (rtfHtml ?? '').trim();
  if (raw.isEmpty) return const [];
  final out = <ChaoxingNoticeBlock>[];
  final buf = StringBuffer();

  void flush() {
    final text = _plain(buf.toString());
    buf.clear();
    if (text.isNotEmpty) out.add(ChaoxingNoticeText(text));
  }

  var last = 0;
  for (final m in _tag.allMatches(raw)) {
    buf.write(raw.substring(last, m.start));
    last = m.end;
    final name = m.group(2)!.toLowerCase();
    final closing = m.group(1) == '/';
    final attrs = m.group(3) ?? '';
    if (!closing && name == 'img') {
      flush();
      final src = _attr(attrs, 'src');
      if (src.isNotEmpty) out.add(ChaoxingNoticeImage(src));
      continue;
    }
    if (!closing && name == 'iframe') {
      flush();
      final src = _attr(attrs, 'src');
      if (src.isNotEmpty) out.add(ChaoxingNoticeEmbed(src));
      continue;
    }
    if (const {
      'p',
      'div',
      'br',
      'li',
      'tr',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'section',
      'blockquote',
    }.contains(name)) {
      flush();
    }
  }
  buf.write(raw.substring(last));
  flush();
  return out;
}

/// 从标签属性串里取一个属性的值（支持单双引号与无引号）。
String _attr(String attrs, String name) {
  final m = RegExp(
    '(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
    caseSensitive: false,
  ).firstMatch(attrs);
  if (m == null) return '';
  return (m.group(1) ?? m.group(2) ?? m.group(3) ?? '')
      .replaceAll(RegExp(r'&(?:amp|#38|#x26);', caseSensitive: false), '&').trim();
}

/// 剥标签 + 解实体 + 收拢空白。
String _plain(String raw) {
  var t = raw.replaceAll(RegExp(r'<[^>]*>'), '');
  t = t
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&mdash;', '—')
      .replaceAll('&hellip;', '…');
  return t.replaceAll(RegExp(r'[ \t\r\n\u00a0]+'), ' ').trim();
}
