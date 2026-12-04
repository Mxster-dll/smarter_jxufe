import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_page_probe.dart';

const _maxItems = 200;
const _maxTextLength = 20000;

/// Reads visible page content without returning link targets or form values.
Future<Map<String, Object?>> readEhallPageSnapshot({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(
    String,
    Map<String, Object?>,
  )
  send,
}) async {
  final value = await readEhallPageProbe(
    currentDocument: currentDocument,
    send: send,
    expression: ehallPageSnapshotProbe,
  );
  return projectEhallPageSnapshot(value);
}

/// The isolated-world probe deliberately omits URLs, control values and
/// attribute dumps; those can contain session material or private form data.
final ehallPageSnapshotProbe = '''
(() => {
  const maxItems = $_maxItems;
  const maxText = $_maxTextLength;
  const visible = e => {
    if (!e.getClientRects().length || e.closest('[hidden],[inert],[aria-hidden="true"]')) return false;
    for (let n = e; n; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.display === 'none' || s.visibility !== 'visible' || s.opacity === '0') return false;
    }
    return true;
  };
  const label = e => (e.innerText || e.getAttribute('aria-label') || e.getAttribute('title') || '')
    .trim().replace(/\s+/g, ' ').slice(0, 500);
  const collect = (selector, map) => {
    const all = [...document.querySelectorAll(selector)];
    const items = all.filter(visible).slice(0, maxItems).map(map);
    return {items, truncated: all.length > maxItems};
  };
  const text = (document.body?.innerText || '').trim().slice(0, maxText);
  const links = collect('a[href]', e => ({label: label(e), sameOrigin: (() => {
    try { return new URL(e.href).origin === location.origin; } catch (_) { return false; }
  })()}));
  const controls = collect('button,input,select,textarea,[role="button"],[role="link"],[role="menuitem"]', e => ({
    role: e.getAttribute('role') || e.tagName.toLowerCase(),
    label: label(e) || e.getAttribute('placeholder') || '',
    disabled: Boolean(e.disabled || e.getAttribute('aria-disabled') === 'true')
  }));
  const headings = collect('h1,h2,h3,[role="heading"]', e => label(e));
  return {title: document.title.slice(0, 500), text, headings: headings.items,
    links: links.items, controls: controls.items,
    truncated: {text: (document.body?.innerText || '').length > maxText,
      headings: headings.truncated, links: links.truncated, controls: controls.truncated}};
})()
''';

/// Validate the browser result and retain only the documented snapshot fields.
Map<String, Object?> projectEhallPageSnapshot(Object? value) {
  if (value is! Map ||
      value['title'] is! String ||
      value['text'] is! String ||
      value['headings'] is! List ||
      value['links'] is! List ||
      value['controls'] is! List ||
      value['truncated'] is! Map) {
    throw StateError('浏览器未返回有效的门户页面摘要。');
  }
  final headings = _strings(value['headings']);
  final links = _maps(value['links'], (item) {
    if (item['label'] is! String || item['sameOrigin'] is! bool) {
      throw StateError('门户页面链接摘要无效。');
    }
    return {'label': item['label'], 'sameOrigin': item['sameOrigin']};
  });
  final controls = _maps(value['controls'], (item) {
    if (item['role'] is! String ||
        item['label'] is! String ||
        item['disabled'] is! bool) {
      throw StateError('门户页面控件摘要无效。');
    }
    return {
      'role': item['role'],
      'label': item['label'],
      'disabled': item['disabled'],
    };
  });
  final truncated = value['truncated'] as Map;
  if (truncated.values.any((flag) => flag is! bool)) {
    throw StateError('门户页面摘要的截断状态无效。');
  }
  return {
    'title': _clip(value['title'] as String, 500),
    'text': _clip(value['text'] as String, _maxTextLength),
    'headings': headings,
    'links': links,
    'controls': controls,
    'truncated': {
      for (final key in const ['text', 'headings', 'links', 'controls'])
        key: truncated[key] == true,
    },
  };
}

List<String> _strings(Object? value) {
  final list = value as List;
  if (list.length > _maxItems || list.any((item) => item is! String)) {
    throw StateError('门户页面标题摘要无效。');
  }
  return list.cast<String>().map((item) => _clip(item, 500)).toList();
}

List<Map<String, Object?>> _maps(
  Object? value,
  Map<String, Object?> Function(Map item) project,
) {
  final list = value as List;
  if (list.length > _maxItems || list.any((item) => item is! Map)) {
    throw StateError('门户页面摘要条目无效。');
  }
  return list.map((item) => project(item as Map)).toList();
}

String _clip(String value, int length) =>
    value.length <= length ? value : value.substring(0, length);
