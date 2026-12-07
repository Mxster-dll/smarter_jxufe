import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_probe.dart';

const _defaultMaxItems = 200;
const _maxItems = 500;
const _maxTextLength = 20000;
const _maxChildFrames = 10;
const _maxChildFrameItems = 50;
const _maxChildFrameTextLength = 5000;

/// Reads bounded, visible semantic content in an isolated world tied to the
/// verified main document. Form values are opt-in and type-filtered.
Future<Map<String, Object?>> readCdpPageSnapshot({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(
    String,
    Map<String, Object?>,
  )
  send,
  int limit = _defaultMaxItems,
  bool includeValues = false,
}) async {
  if (limit < 1 || limit > _maxItems) {
    throw RangeError.range(limit, 1, _maxItems, 'limit');
  }
  final value = await readCdpPageProbe(
    currentDocument: currentDocument,
    send: send,
    expression: _snapshotProbe
        .replaceAll(r'$ITEM_LIMIT', '$limit')
        .replaceAll(r'$INCLUDE_VALUES', '$includeValues')
        .replaceAll(r'$MAIN_TEXT_LIMIT', '$_maxTextLength')
        .replaceAll(r'$FRAME_LIMIT', '$_maxChildFrames')
        .replaceAll(r'$FRAME_ITEM_LIMIT', '$_maxChildFrameItems')
        .replaceAll(r'$FRAME_TEXT_LIMIT', '$_maxChildFrameTextLength'),
  );
  return projectCdpPageSnapshot(value, maxItems: limit, includeValues: includeValues);
}

const _snapshotProbe = r'''
(() => {
  const maxItems = $ITEM_LIMIT;
  const includeValues = $INCLUDE_VALUES;
  const concealed = '[hidden],[inert],[aria-hidden="true"]';
  const visible = e => {
    if (!e.getClientRects().length || e.closest(concealed)) return false;
    for (let n = e; n; n = n.parentElement) {
      const s = n.ownerDocument.defaultView.getComputedStyle(n);
      if (s.display === 'none' || s.visibility !== 'visible' || s.opacity === '0') return false;
    }
    return true;
  };
  // An editor may be nested inside a heading or a button. Keep its contents
  // out of all generic text channels, even when values were requested.
  const protectedText = concealed + ',[contenteditable],textarea,select,script,style,noscript';
  const renderedText = (root, limit) => {
    if (!root || root.isContentEditable || root.closest(protectedText) || !visible(root)) return '';
    if (!root.querySelector(protectedText)) return (root.innerText || '').trim();
    const walker = root.ownerDocument.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
      acceptNode: n => {
        if (n.nodeType === Node.TEXT_NODE) return visible(n.parentElement) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP;
        return n.matches(protectedText) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP;
      }
    });
    let text = '';
    for (let n; text.length <= limit && (n = walker.nextNode());) {
      const part = n.data.trim();
      if (part) text += (text ? '\n' : '') + part.slice(0, limit + 1 - text.length);
    }
    return text;
  };
  const label = e => (renderedText(e, 500) || e.getAttribute('aria-label') || e.getAttribute('title') || '')
    .trim().replace(/\s+/g, ' ').slice(0, 500);
  const summarize = (doc, maxItems, maxText) => {
  const collect = (selector, map) => {
    const all = doc.querySelectorAll(selector);
    const items = [];
    for (const element of all) {
      if (items.length === maxItems) break;
      if (visible(element)) items.push(map(element));
    }
    return {items, truncated: all.length > maxItems};
  };
  const rawText = renderedText(doc.body, maxText);
  const links = collect('a[href]', e => ({label: label(e), sameOrigin: (() => {
    try { return new URL(e.href).origin === location.origin; } catch (_) { return false; }
  })()}));
  const controls = collect('button,input,select,textarea,[role="button"],[role="link"],[role="menuitem"],[role="checkbox"],[role="radio"],[role="switch"],[contenteditable=""],[contenteditable="true" i],[contenteditable="plaintext-only" i]', e => ({
    role: (e.getAttribute('role') || e.tagName.toLowerCase()).slice(0, 500),
    label: label(e) || (e.getAttribute('placeholder') || '').slice(0, 500),
    disabled: Boolean(e.disabled || e.getAttribute('aria-disabled') === 'true'),
    checked: (() => {
      const ariaChecked = e.getAttribute('aria-checked');
      if (ariaChecked === 'true' || ariaChecked === 'false') return ariaChecked === 'true';
      if (e.matches('input[type="checkbox"],input[type="radio"]')) return Boolean(e.checked);
      return null;
    })(),
    selectedOptions: e.localName === 'select'
      ? [...e.selectedOptions].map(option => (option.label || option.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 500)).filter(Boolean).slice(0, 20)
      : [],
    valueKind: (() => {
      if (e.localName === 'textarea') return 'textarea';
      if (e.localName === 'input' && ['text','search','email','url','tel','number','date','datetime-local','month','week','time'].includes(e.type.toLowerCase())) return 'text';
      if (e.isContentEditable) return 'contenteditable';
      return null;
    })(),
    value: includeValues ? (() => {
      if (e.localName === 'textarea') return e.value.slice(0, 500);
      if (e.localName === 'input' && ['text','search','email','url','tel','number','date','datetime-local','month','week','time'].includes(e.type.toLowerCase())) return e.value.slice(0, 500);
      if (e.isContentEditable) return (e.innerText || '').trim().slice(0, 500);
      return null;
    })() : null
  }));
  const headings = collect('h1,h2,h3,[role="heading"]', e => label(e));
  return {title: doc.title.slice(0, 500), text: rawText.slice(0, maxText),
    headings: headings.items, links: links.items, controls: controls.items,
    valuesIncluded: includeValues,
    truncated: {text: rawText.length > maxText, headings: headings.truncated,
      links: links.truncated, controls: controls.truncated}};
  };
  const frames = [];
  let framesTruncated = false;
  let scanned = 0;
  const documents = [document];
  const childDocument = frame => {
    if (!visible(frame)) return null;
    const rect = frame.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return null;
    // A cross-origin or sandboxed opaque frame has no accessible document.
    const doc = frame.contentDocument;
    if (!doc?.body || !doc.defaultView) return null;
    const url = new URL(doc.URL);
    if (!['http:', 'https:'].includes(url.protocol) || url.origin !== location.origin ||
        doc.defaultView.origin !== location.origin) return null;
    const authPath = /(?:^|\/)(?:amp-auth-adapter|auth|cas|oauth2?|sso|login|signin|passport)(?:\/|\.|$)/i;
    if (authPath.test(decodeURIComponent(url.pathname)) || doc.querySelector('input[type="password" i]')) return null;
    return doc;
  };
  scan: for (const doc of documents) {
    for (const frame of doc.querySelectorAll('iframe,frame')) {
      if (++scanned > 100) { framesTruncated = true; break scan; }
      let child;
      try { child = childDocument(frame); } catch (_) { continue; }
      if (!child) continue;
      if (frames.length === $FRAME_LIMIT) { framesTruncated = true; break scan; }
      documents.push(child);
      frames.push(summarize(child, Math.min(maxItems, $FRAME_ITEM_LIMIT), $FRAME_TEXT_LIMIT));
    }
  }
  return {...summarize(document, maxItems, $MAIN_TEXT_LIMIT), frames, framesTruncated};
})()
''';

/// Reject malformed browser values and retain only the documented fields.
Map<String, Object?> projectCdpPageSnapshot(
  Object? value, {
  int maxItems = _defaultMaxItems,
  bool includeValues = false,
}) {
  if (maxItems < 1 || maxItems > _maxItems) {
    throw RangeError.range(maxItems, 1, _maxItems, 'maxItems');
  }
  final main = _projectDocument(value, maxItems, _maxTextLength, includeValues);
  final payload = value as Map;
  final childLimit = maxItems < _maxChildFrameItems ? maxItems : _maxChildFrameItems;
  final truncated = payload['framesTruncated'];
  if (truncated != null && truncated is! bool) {
    throw StateError('页面框架摘要的截断状态无效。');
  }
  return {
    ...main,
    'frames': _maps(payload['frames'] ?? const [], (frame) =>
      _projectDocument(frame, childLimit, _maxChildFrameTextLength, includeValues),
      maxItems: _maxChildFrames),
    'framesTruncated': truncated == true,
  };
}

Map<String, Object?> _projectDocument(
  Object? value,
  int maxItems,
  int maxText,
  bool includeValues,
) {
  if (value is! Map ||
      value['title'] is! String ||
      value['text'] is! String ||
      value['headings'] is! List ||
      value['links'] is! List ||
      value['controls'] is! List ||
      value['truncated'] is! Map) {
    throw StateError('浏览器未返回有效的页面摘要。');
  }
  final headings = _strings(value['headings'], maxItems: maxItems);
  final links = _maps(value['links'], (item) {
    if (item['label'] is! String || item['sameOrigin'] is! bool) {
      throw StateError('页面链接摘要无效。');
    }
    return {
      'label': _clip(item['label'] as String, 500),
      'sameOrigin': item['sameOrigin'],
    };
  }, maxItems: maxItems);
  final controls = _maps(value['controls'], (item) {
    if (item['role'] is! String ||
        item['label'] is! String ||
        item['disabled'] is! bool ||
        (item['checked'] != null && item['checked'] is! bool) ||
        item['selectedOptions'] is! List ||
        (item['selectedOptions'] as List).any((option) => option is! String) ||
        (item['valueKind'] != null &&
            !const {'text', 'textarea', 'contenteditable'}
                .contains(item['valueKind'])) ||
        (item['value'] != null && item['value'] is! String)) {
      throw StateError('页面控件摘要无效。');
    }
    return {
      'role': _clip(item['role'] as String, 500),
      'label': _clip(item['label'] as String, 500),
      'disabled': item['disabled'],
      'checked': item['checked'],
      'selectedOptions': _strings(item['selectedOptions'], maxItems: 20),
      'valueKind': item['valueKind'],
      'value': includeValues && item['valueKind'] != null && item['value'] is String
          ? _clip(item['value'] as String, 500)
          : null,
    };
  }, maxItems: maxItems);
  final truncated = value['truncated'] as Map;
  if (truncated.values.any((flag) => flag is! bool)) {
    throw StateError('页面摘要的截断状态无效。');
  }
  return {
    'title': _clip(value['title'] as String, 500),
    'text': _clip(value['text'] as String, maxText),
    'headings': headings,
    'links': links,
    'controls': controls,
    'valuesIncluded': includeValues,
    'truncated': {
      for (final key in const ['text', 'headings', 'links', 'controls'])
        key: truncated[key] == true ||
            (key == 'text' && (value['text'] as String).length > maxText),
    },
  };
}

List<String> _strings(Object? value, {required int maxItems}) {
  final list = value as List;
  if (list.length > maxItems || list.any((item) => item is! String)) {
    throw StateError('页面标题摘要无效。');
  }
  return list.cast<String>().map((item) => _clip(item, 500)).toList();
}

List<Map<String, Object?>> _maps(
  Object? value,
  Map<String, Object?> Function(Map item) project,
  {required int maxItems}
) {
  if (value is! List || value.length > maxItems || value.any((item) => item is! Map)) {
    throw StateError('页面摘要条目无效。');
  }
  return value.map((item) => project(item as Map)).toList();
}

String _clip(String value, int length) =>
    value.length <= length ? value : value.substring(0, length);
