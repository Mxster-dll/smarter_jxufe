import 'dart:convert';

import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_probe.dart';

/// Known portal labels, not a declaration of service routes or permissions.
const _labels = ['网上办事大厅', '个人中心', '网络教学'];
const _kinds = {'portal_link', 'other_link', 'control'};
const _budget = 1000;
const _navigationLimit = 200;
const _labelLimit = 200;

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

/// Fixed, read-only probe of the current top-level document. It returns only
/// visible labels and coarse classifications, never the controls' URLs or DOM.
final ehallPortalEntriesProbe = '''
(() => {
  const labels = ${jsonEncode(_labels)};
  const controls = document.querySelectorAll(
    'a[href],button,[role="link"],[role="button"],[role="menuitem"]');
  const matches = [];
  const navigation = [];
  const budget = $_budget;
  const navigationLimit = $_navigationLimit;
  const labelLimit = $_labelLimit;
  let navigationTruncated = false;
  for (let i = 0; i < Math.min(controls.length, budget); i++) {
    const element = controls[i];
    if (!element.getClientRects().length ||
        element.closest('[hidden],[inert],[aria-hidden="true"]')) continue;
    let hidden = false;
    for (let node = element; node; node = node.parentElement) {
      const style = getComputedStyle(node);
      if (style.display === 'none' || style.visibility !== 'visible' ||
          style.opacity === '0') { hidden = true; break; }
    }
    if (hidden) continue;
    const text = (element.innerText || '').trim();
    const label = (text || element.getAttribute('aria-label') || '')
      .trim().replace(/\\s+/g, ' ');
    if (!label) continue;
    if (label.length > labelLimit) { navigationTruncated = true; continue; }
    const index = labels.indexOf(label);
    let kind = 'control';
    const href = element.matches('a[href]') && element.getAttribute('href');
    if (href && href.trim() && !href.trim().startsWith('#')) {
      try {
        const url = new URL(href, document.baseURI);
        if (url.protocol === 'http:' || url.protocol === 'https:') {
          kind = url.origin === location.origin && !url.username && !url.password
            ? 'portal_link' : 'other_link';
        }
      } catch (_) {}
    }
    if (index !== -1) matches.push([index, kind]);
    if (navigation.length < navigationLimit) {
      navigation.push([label, kind]);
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
})()
''';

/// Fail closed on a malformed browser result and project only fixed fields.
Map<String, Object?> projectEhallPortalEntries(Object? value) {
  if (value is! Map ||
      value['matches'] is! List ||
      value['truncated'] is! bool ||
      value['navigation'] is! List ||
      value['navigationTruncated'] is! bool) {
    throw StateError('浏览器未返回有效的门户入口列表。');
  }
  final matches = value['matches'] as List;
  if (matches.length > _budget) throw StateError('门户入口列表超出读取上限。');
  final navigation = value['navigation'] as List;
  if (navigation.length > _navigationLimit) {
    throw StateError('门户导航列表超出读取上限。');
  }
  final projectedNavigation = <Map<String, String>>[];
  for (final row in navigation) {
    if (row case [final String label, final String kind]
        when label.isNotEmpty &&
            label.length <= _labelLimit &&
            _kinds.contains(kind)) {
      projectedNavigation.add({'label': label, 'kind': kind});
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
