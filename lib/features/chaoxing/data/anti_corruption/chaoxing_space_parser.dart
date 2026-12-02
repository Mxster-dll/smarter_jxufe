import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_space.dart';

ChaoxingSpace? parseChaoxingSpace(String html) {
  final document = html_parser.parse(html);
  final title = document.querySelector('title')?.text.trim();
  if (title == null || title.isEmpty) return null;

  final labels = <String>{};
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
    if (label.isNotEmpty) labels.add(label);
  }
  if (labels.isEmpty) return null;
  return ChaoxingSpace(title: title, menu: labels);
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
