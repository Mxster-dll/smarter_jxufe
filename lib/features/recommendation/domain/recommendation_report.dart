import 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart';
import 'package:smarter_jxufe/features/materials/domain/material_award_bridge.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';

import 'bonus_catalog.dart';
import 'recommendation_calc.dart';
import 'recommendation_item.dart';

class RecommendationReport {
  RecommendationReport({
    required this.catalog,
    required this.weightedResult,
    required List<RecommendationBonusItem> manualItems,
    required List<ZcMaterial> materials,
    required Set<String> excludedMaterialIds,
  }) : excludedMaterialIds = Set.unmodifiable(excludedMaterialIds) {
    final links = materialBonusItemLinks(
      materials, catalog,
      excludedMaterialIds: excludedMaterialIds,
      existing: manualItems,
    );
    unlinkedMaterials = List.unmodifiable(unlinkedOf(links));
    linkedMaterials = Map.unmodifiable({
      for (final link in links)
        if (link.value case final item?) item.id: link.material,
    });
    outcome = recommendationOutcomeOf(
      weightedAverage: weightedAvailable ? weightedResult!.weighted.score : 0,
      items: [...manualItems, ...linkedValuesOf(links)],
      catalog: catalog,
    );
  }

  final BonusCatalog catalog;
  final RecommendationWeightedResult? weightedResult;
  final Set<String> excludedMaterialIds;
  late final List<MaterialAwardLink<RecommendationBonusItem>> unlinkedMaterials;
  late final Map<String, ZcMaterial> linkedMaterials;
  late final RecommendationOutcome outcome;

  bool get catalogAvailable => catalog.hasData;
  bool get importanceAvailable => weightedResult?.importanceAvailable == true;
  bool get gradesAvailable => weightedResult?.weighted.hasData == true;
  bool get weightedAvailable => importanceAvailable && gradesAvailable;
  bool get ready => weightedAvailable && catalogAvailable;
  double? get total => ready ? outcome.total : null;
  double? get bonusTotal => catalogAvailable ? outcome.bonusTotal : null;
}
