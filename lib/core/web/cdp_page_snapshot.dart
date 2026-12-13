import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_probe.dart';
import 'package:smarter_jxufe/core/web/cdp_visible_documents.dart';

const _defaultMaxItems = 200;
const _maxItems = 500;
const _maxTextLength = 20000;
const _maxChildFrames = cdpVisibleChildDocumentLimit;
const _maxChildFrameItems = 50;
const _maxChildFrameTextLength = 5000;
const _optionsPerSelect = 50;
const _optionsPerDocument = 200;

/// Reads bounded, visible semantic content in an isolated world tied to the
/// verified main document. Form values are opt-in and type-filtered.
/// Expanded and tab selection states are null when not declared.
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
        .replaceFirst(r'$VISIBLE_DOCUMENTS', cdpVisibleDocumentsJs)
        .replaceFirst(r'$SELECT_HELPERS', cdpSelectJs)
        .replaceFirst(r'$SELECT_LIMIT', '$_optionsPerSelect')
        .replaceFirst(r'$DOCUMENT_OPTIONS', '$_optionsPerDocument')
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
  $VISIBLE_DOCUMENTS
  $SELECT_HELPERS
  const label = e => visibleLabel(e, 500).slice(0, 500);
  const summarize = (doc, maxItems, maxText) => {
  let remainingOptions = $DOCUMENT_OPTIONS;
  const dropdown = e => {
    const options = [];
    let optionsTruncated = false;
    for (let i = 0; i < e.options.length; i++) {
      if (i >= 2000 || options.length >= $SELECT_LIMIT || !remainingOptions) {
        optionsTruncated = true;
        break;
      }
      const option = e.options[i];
      if (!listedOption(option)) continue;
      const text = optionLabel(option);
      if (text.length > 500) { optionsTruncated = true; continue; }
      if (!text) continue;
      options.push({label: text, selected: option.selected,
        disabled: declaredDisabled(e) || declaredDisabled(option)});
      remainingOptions--;
    }
    return {multiple: e.multiple, required: e.required, options, optionsTruncated};
  };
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
  const controls = collect('button,input,select,textarea,' + detailsSummarySelector + ',' + tabSelector + ',[role="button"],[role="link"],[role="menuitem"],[role="checkbox"],[role="radio"],[role="switch"],[contenteditable=""],[contenteditable="true" i],[contenteditable="plaintext-only" i]', e => ({
    role: (e.getAttribute('role') || e.tagName.toLowerCase()).slice(0, 500),
    label: label(e) || (fieldLabels(e, 500)[0] || e.getAttribute('placeholder') || '').slice(0, 500),
    disabled: declaredDisabled(e),
    expanded: disclosureState(e),
    ...(e.matches(tabSelector) ? {selected: tabSelectionState(e)} : {}),
    checked: (() => {
      const ariaChecked = e.getAttribute('aria-checked');
      if (ariaChecked === 'true' || ariaChecked === 'false') return ariaChecked === 'true';
      if (e.matches('input[type="checkbox"],input[type="radio"]')) return Boolean(e.checked);
      return null;
    })(),
    ...(e.localName === 'select' ? dropdown(e) : {}),
    selectedOptions: e.localName === 'select'
      ? [...e.selectedOptions].filter(listedOption).map(option => optionLabel(option).slice(0, 500)).filter(Boolean).slice(0, 20)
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
  const framesTruncated = inspectChildDocuments(child => {
    frames.push(summarize(child, Math.min(maxItems, $FRAME_ITEM_LIMIT), $FRAME_TEXT_LIMIT));
  }, $FRAME_LIMIT);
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
  var remainingOptions = _optionsPerDocument;
  final controls = _maps(value['controls'], (item) {
    if (item['role'] is! String ||
        item['label'] is! String ||
        item['disabled'] is! bool ||
        (item['expanded'] != null && item['expanded'] is! bool) ||
        (item['role'] == 'tab' && item['selected'] != null && item['selected'] is! bool) ||
        (item['checked'] != null && item['checked'] is! bool) ||
        item['selectedOptions'] is! List ||
        (item['selectedOptions'] as List).any((option) => option is! String) ||
        (item['valueKind'] != null &&
            !const {'text', 'textarea', 'contenteditable'}
                .contains(item['valueKind'])) ||
        (item['value'] != null && item['value'] is! String)) {
      throw StateError('页面控件摘要无效。');
    }
    final hasOptions = item.containsKey('options');
    if (hasOptions && (item['multiple'] is! bool || item['required'] is! bool ||
        item['optionsTruncated'] is! bool)) {
      throw StateError('页面下拉框状态无效。');
    }
    final options = hasOptions ? _maps(item['options'], (option) {
      final label = option['label'];
      if (label is! String || label.trim().isEmpty || label.length > 500 ||
          option['disabled'] is! bool || option['selected'] is! bool) {
        throw StateError('页面下拉框选项无效。');
      }
      return {'label': label, 'disabled': option['disabled'], 'selected': option['selected']};
    }, maxItems: _optionsPerSelect) : null;
    remainingOptions -= options?.length ?? 0;
    if (remainingOptions < 0) throw StateError('页面下拉框选项超出读取上限。');
    return {
      'role': _clip(item['role'] as String, 500),
      'label': _clip(item['label'] as String, 500),
      'disabled': item['disabled'],
      'expanded': item['expanded'],
      if (item['role'] == 'tab') 'selected': item['selected'],
      'checked': item['checked'],
      'selectedOptions': _strings(item['selectedOptions'], maxItems: 20),
      if (options != null) ...{
        'multiple': item['multiple'],
        'required': item['required'],
        'options': options,
        'optionsTruncated': item['optionsTruncated'],
      },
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
