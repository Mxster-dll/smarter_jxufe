import 'dart:convert';

import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_page_probe.dart';

/// Known portal labels, not a declaration of service routes or permissions.
const _labels = ['网上办事大厅', '个人中心', '网络教学'];
const _kinds = {'portal_link', 'other_link', 'control'};
const _budget = 1000;

/// Read with fresh JavaScript globals in the verified portal's main frame.
/// The caller's document reader rejects non-portal and authentication pages.
Future<Map<String, Object?>> readEhallPortalEntries({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(String, Map<String, Object?>) send,
}) async {
  final value = await readEhallPageProbe(
    currentDocument: currentDocument,
    send: send,
    expression: ehallPortalEntriesProbe,
  );
  return projectEhallPortalEntries(value);
}

/// Fixed, read-only probe of the current top-level document. It returns only
/// label indexes and coarse classifications, never the controls' URLs or DOM.
final ehallPortalEntriesProbe = '''
(() => {
  const labels = ${jsonEncode(_labels)};
  const controls = document.querySelectorAll(
    'a[href],button,[role="link"],[role="button"],[role="menuitem"]');
  const matches = [];
  const budget = $_budget;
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
    const index = labels.indexOf(label);
    if (index === -1) continue;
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
    matches.push([index, kind]);
  }
  return {matches, truncated: controls.length > budget};
})()
''';

/// Fail closed on a malformed browser result and project only fixed fields.
Map<String, Object?> projectEhallPortalEntries(Object? value) {
  if (value is! Map || value['matches'] is! List || value['truncated'] is! bool) {
    throw StateError('浏览器未返回有效的门户入口列表。');
  }
  final matches = value['matches'] as List;
  if (matches.length > _budget) throw StateError('门户入口列表超出读取上限。');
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
  };
}
