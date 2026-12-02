import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';

import '../domain/bonus_catalog.dart';
import 'bonus_catalog_parser.dart';

class RecommendationLibrary {
  const RecommendationLibrary(this._readMarkdown);

  final Future<String> Function(RuleDoc) _readMarkdown;

  RuleDoc? ruleDoc(RulesCatalog catalog) {
    for (final family in catalog.families) {
      if (family.members.isNotEmpty &&
          (family.group == '升学推免' || family.name.contains('推免'))) {
        return family.defaultDoc;
      }
    }
    for (final doc in catalog.docs) {
      if (doc.title.contains('免试攻读') || doc.title.contains('推免')) return doc;
    }
    return null;
  }

  Future<BonusCatalog> loadCatalog(RuleDoc? doc) async {
    if (doc == null) return BonusCatalog.empty;
    try {
      return parseBonusCatalog(await _readMarkdown(doc));
    } catch (e) {
      appLog('[recommendation] 推免规则正文不可用：$e');
      return BonusCatalog.empty;
    }
  }
}
