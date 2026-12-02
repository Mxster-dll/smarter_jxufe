import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';

import '../domain/award_standard.dart';
import '../domain/competition_catalog.dart';
import 'award_standard_parser.dart';
import 'competition_catalog_parser.dart';

/// Shared discovery and parsing; only the Markdown reader differs by frontend.
class CompetitionAwardLibrary {
  const CompetitionAwardLibrary(this._readMarkdown);

  final Future<String> Function(RuleDoc) _readMarkdown;

  List<RuleDoc> catalogDocs(RulesCatalog rules) => [
    for (final doc in rules.docs) if (doc.title.contains('竞赛目录')) doc,
  ]..sort((a, b) => b.year.compareTo(a.year));

  RuleDoc? standardDoc(RulesCatalog rules) {
    for (final family in rules.families) {
      if (family.group == '学科竞赛' && family.name.contains('学科竞赛管理办法')) return family.defaultDoc;
    }
    for (final doc in rules.docs) {
      if (doc.title.contains('学科竞赛管理办法')) return doc;
    }
    return null;
  }

  Future<CompetitionCatalog> loadCatalog(List<RuleDoc> docs) async {
    final editions = <CompetitionCatalogEdition>[];
    for (final doc in docs) {
      try {
        final edition = parseCompetitionCatalogEdition(await _readMarkdown(doc), sourceDocId: doc.id);
        if (edition != null) editions.add(edition);
      } catch (e) {
        appLog('[competition_award] 解析 ${doc.title} 失败：$e');
      }
    }
    return competitionCatalogOf(editions);
  }

  Future<AwardStandard> loadStandard(RuleDoc? doc) async {
    if (doc == null) return AwardStandard.empty;
    try {
      return parseAwardStandard(await _readMarkdown(doc));
    } catch (e) {
      appLog('[competition_award] 解析奖励标准失败：$e');
      return AwardStandard.empty;
    }
  }
}
