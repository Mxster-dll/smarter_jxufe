import 'dart:convert';

import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_probe.dart';
import 'package:smarter_jxufe/core/web/cdp_visible_documents.dart';
import 'package:smarter_jxufe/core/web/visible_text_click.dart';

/// Known portal labels, not a declaration of service routes or permissions.
const _labels = ['网上办事大厅', '个人中心', '网络教学'];
const _kinds = {'portal_link', 'other_link', 'control'};
const _budget = 1000;
const _navigationLimit = 200;
const _labelLimit = 200;
const _frameBudget = 200;
const _frameNavigationLimit = 50;

// The portal desktop uses divs for its sidebar shortcuts and desktop tabs.
const _portalDesktopControls =
    '.amp-aside-box-mini-cont > .amp-aside-box-mini-item,'
    '.amp-desktop-nav > .amp-tab-item';

String ehallPortalTextClickScript(String label) =>
    visibleTextClickScript(label, additionalSelector: _portalDesktopControls);

/// Read with fresh JavaScript globals in the verified portal's main frame.
/// The caller's document reader rejects non-portal and authentication pages.
Future<Map<String, Object?>> readEhallPortalEntries({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(String, Map<String, Object?>) send,
}) async {
  final value = await readCdpPageProbe(
    currentDocument: currentDocument,
    send: send,
    expression: ehallPortalEntriesProbe,
  );
  return projectEhallPortalEntries(value);
}

/// Fixed, read-only probe of the main document and eligible embedded documents.
/// Returns visible labels, coarse classifications and declared control state,
/// never URLs, disclosure target IDs or DOM.
final ehallPortalEntriesProbe = '''
(() => {
  $cdpVisibleDocumentsJs
  const labels = ${jsonEncode(_labels)};
  const desktopControls = ${jsonEncode(_portalDesktopControls)};
  const summarize = (doc, budget, navigationLimit) => {
    const selectors = ['a[href],button,[role="link"],[role="button"],[role="menuitem"]', detailsSummarySelector, tabSelector];
    if (doc === document) selectors.push(desktopControls);
    const controls = doc.querySelectorAll(selectors.join(','));
    const matches = [];
    const navigation = [];
    const labelLimit = $_labelLimit;
    let navigationTruncated = false;
    for (let i = 0; i < Math.min(controls.length, budget); i++) {
      const element = controls[i];
      if (!visible(element)) continue;
      const label = visibleLabel(element, labelLimit);
      if (!label) continue;
      if (label.length > labelLimit) { navigationTruncated = true; continue; }
      const index = labels.indexOf(label);
      let kind = 'control';
      const href = element.matches('a[href]') && element.getAttribute('href');
      if (href && href.trim() && !href.trim().startsWith('#')) {
        try {
          const url = new URL(href, doc.baseURI);
          if (url.protocol === 'http:' || url.protocol === 'https:') {
            kind = url.origin === location.origin && !url.username && !url.password
              ? 'portal_link' : 'other_link';
          }
        } catch (_) {}
      }
      if (index !== -1) matches.push([index, kind]);
      if (navigation.length < navigationLimit) {
        const entry = [label, kind, declaredDisabled(element), disclosureState(element)];
        if (element.matches(tabSelector)) entry.push('tab', tabSelectionState(element));
        navigation.push(entry);
      } else {
        navigationTruncated = true;
      }
    }
    return {
      matches,
      truncated: controls.length > budget,
      navigation,
      navigationTruncated: navigationTruncated || controls.length > budget
    };
  };
  const frames = [];
  const framesTruncated = inspectChildDocuments(child => {
    frames.push(summarize(child, $_frameBudget, $_frameNavigationLimit));
  }, $cdpVisibleChildDocumentLimit);
  return {...summarize(document, $_budget, $_navigationLimit), frames, framesTruncated};
})()
''';

/// Fail closed on a malformed browser result and project only fixed fields.
Map<String, Object?> projectEhallPortalEntries(Object? value) {
  if (value is! Map ||
      value['frames'] is! List ||
      value['framesTruncated'] is! bool) {
    throw StateError('浏览器未返回有效的门户文档列表。');
  }
  final frames = value['frames'] as List;
  if (frames.length > cdpVisibleChildDocumentLimit) {
    throw StateError('门户文档列表超出读取上限。');
  }
  return {
    ..._projectDocument(value, _budget, _navigationLimit),
    'frames': [
      for (final frame in frames)
        _projectDocument(frame, _frameBudget, _frameNavigationLimit),
    ],
    'framesTruncated': value['framesTruncated'],
  };
}

Map<String, Object?> _projectDocument(
  Object? value,
  int budget,
  int navigationLimit,
) {
  if (value is! Map ||
      value['matches'] is! List ||
      value['truncated'] is! bool ||
      value['navigation'] is! List ||
      value['navigationTruncated'] is! bool) {
    throw StateError('浏览器未返回有效的门户入口列表。');
  }
  final matches = value['matches'] as List;
  if (matches.length > budget) throw StateError('门户入口列表超出读取上限。');
  final navigation = value['navigation'] as List;
  if (navigation.length > navigationLimit) {
    throw StateError('门户导航列表超出读取上限。');
  }
  final projectedNavigation = <Map<String, Object?>>[];
  for (final row in navigation) {
    if (row case [final String label, final String kind, final bool disabled, final expanded, ...final tail]
        when (tail.isEmpty || (tail.length == 2 && tail[0] == 'tab' &&
            (tail[1] == null || tail[1] is bool))) &&
            label.isNotEmpty &&
            label.length <= _labelLimit &&
            _kinds.contains(kind) &&
            (expanded == null || expanded is bool)) {
      projectedNavigation.add({
        'label': label,
        'kind': kind,
        'disabled': disabled,
        'expanded': expanded,
        if (tail.isNotEmpty) 'role': 'tab',
        if (tail.isNotEmpty) 'selected': tail[1],
      });
    } else {
      throw StateError('浏览器返回了无效的门户导航项。');
    }
  }
  final counts = List.generate(_labels.length, (_) => <String, int>{});
  for (final row in matches) {
    if (row case [final int label, final String kind]
        when label >= 0 && label < counts.length && _kinds.contains(kind)) {
      counts[label].update(kind, (count) => count + 1, ifAbsent: () => 1);
    } else {
      throw StateError('浏览器返回了无效的门户入口。');
    }
  }
  return {
    'entries': [
      for (var i = 0; i < _labels.length; i++)
        {
          'label': _labels[i],
          'observed': counts[i].isNotEmpty,
          'matchesByKind': {for (final kind in _kinds) kind: counts[i][kind] ?? 0},
        },
    ],
    'truncated': value['truncated'],
    'navigation': projectedNavigation,
    'navigationTruncated': value['navigationTruncated'],
  };
}
