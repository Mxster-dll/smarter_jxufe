import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_space.dart';

ChaoxingSpace? parseChaoxingSpace(String html) {
  final document = html_parser.parse(html);
  final title = document.querySelector('title')?.text.trim();
  if (title == null || title.isEmpty) return null;

  final labels = <String, Set<ChaoxingSpaceDestination?>>{};
  final menuAction = RegExp(r'^\s*setUrl\s*\(');
  for (final entry in document.querySelectorAll(
    '.label-item[role="menuitem"], .label-item [role="menuitem"], '
    '.label-item[onclick], .label-item [onclick]',
  )) {
    if (entry.attributes['role'] != 'menuitem' &&
        !menuAction.hasMatch(entry.attributes['onclick'] ?? '')) {
      continue;
    }
    // Do not serialize attributes: dataurl/onclick may contain signatures.
    if (_hasHiddenAncestor(entry)) continue;
    final label = _displayText(entry).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (label.isEmpty) continue;
    labels.putIfAbsent(label, () => {}).add(_destinationOf(entry));
  }
  if (labels.isEmpty) return null;
  return ChaoxingSpace(title: title, entries: [
    for (final entry in labels.entries)
      (label: entry.key, destination: entry.value.length == 1 ? entry.value.single : null),
  ]);
}

// Read literal evidence only; never evaluate a handler or export a target.
final _literalMenuTarget = RegExp(
  r'''^\s*setUrl\s*\(\s*(['"])\d+\1\s*,\s*(['"])([^'"\\]+)\2\s*,''',
);

ChaoxingSpaceDestination? _destinationOf(Element entry) {
  final handler = entry.attributes['onclick'];
  final literalTarget = handler == null ? null : _literalMenuTarget.firstMatch(handler)?.group(3);
  // A nonliteral handler could override dataurl. Do not infer a destination.
  if (handler != null && literalTarget == null) return null;
  final targets = [
    ?entry.attributes['dataurl'],
    ?entry.attributes['href'],
    ?literalTarget,
  ];
  final destinations = {for (final target in targets) _classifyTarget(target)};
  return destinations.length == 1 ? destinations.single : null;
}

ChaoxingSpaceDestination? _classifyTarget(String target) {
  // Match the raw host/path exactly, without accepting normalized lookalikes.
  final route = target.split(RegExp(r'[?#]')).first;
  return switch (route) {
    'https://${ChaoxingEndpoints.noticeHost}${ChaoxingEndpoints.noticeInboxPath}' =>
      ChaoxingSpaceDestination.inbox,
    'https://mooc1-1.chaoxing.com/visit/interaction' ||
    'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCoursesPath}' =>
      ChaoxingSpaceDestination.courses,
    _ => null,
  };
}

bool _isHidden(Element element) =>
    element.attributes.containsKey('hidden') ||
    element.attributes['aria-hidden'] == 'true' ||
    const {'script', 'style', 'template'}.contains(element.localName);

bool _hasHiddenAncestor(Element entry) {
  for (Element? node = entry; node != null; node = node.parent) {
    if (_isHidden(node)) return true;
  }
  return false;
}

String _displayText(Node node) {
  if (node is Text) return node.data;
  if (node is Element && _isHidden(node)) return '';
  return node.nodes.map(_displayText).join();
}
