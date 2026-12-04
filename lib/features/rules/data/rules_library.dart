import 'dart:convert';

import '../domain/doc_blocks.dart';
import '../domain/rule_doc.dart';
import 'md_parser.dart';

const kRulesMetaAsset = 'assets/rules/meta/rules_catalog.json';

/// Both frontends supply an asset reader and consume the same rules library.
class RulesLibrary {
  const RulesLibrary(this._readText);

  final Future<String> Function(String asset) _readText;

  Future<RulesCatalog> catalog() async => RulesCatalog.fromJson(
    jsonDecode(await _readText(kRulesMetaAsset)) as Map<String, dynamic>,
  );

  Future<String> markdown(RuleDoc doc) => _readText(doc.mdAsset);

  Future<({String markdown, DocArticle article})> article(RuleDoc doc) async {
    final raw = await markdown(doc);
    return (markdown: raw, article: MdParser().parse(raw));
  }
}
