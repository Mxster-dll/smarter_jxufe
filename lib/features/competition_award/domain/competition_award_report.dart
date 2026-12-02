/// Shared projection of saved records, materials, and the published award rules.
library;

import 'package:smarter_jxufe/features/materials/domain/material_award_bridge.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';

import 'award_calc.dart';
import 'award_coefficient.dart';
import 'award_record.dart';
import 'award_standard.dart';
import 'competition_catalog.dart';

class CompetitionAwardReport {
  const CompetitionAwardReport({
    required this.manualRecords,
    required this.autoRecords,
    required this.unlinkedMaterials,
    required this.excludedMaterialIds,
    required this.coefficients,
    required this.standard,
    required this.catalog,
    required this.outcome,
  });

  final List<CompetitionAwardRecord> manualRecords;
  final List<CompetitionAwardRecord> autoRecords;
  final List<MaterialAwardLink<CompetitionAwardRecord>> unlinkedMaterials;
  final Set<String> excludedMaterialIds;
  final AwardCoefficientTable coefficients;
  final AwardStandard standard;
  final CompetitionCatalog catalog;
  final CompetitionAwardOutcome outcome;

  /// A missing catalog does not prevent calculating awards for existing records.
  bool get calculationReady => standard.entries.any(
    (entry) => entry.audience == AwardAudience.student,
  );
  bool get catalogAvailable => !catalog.isEmpty;
}

CompetitionAwardReport competitionAwardReportOf({
  required List<CompetitionAwardRecord> manualRecords,
  required List<ZcMaterial> materials,
  required AwardStandard standard,
  required CompetitionCatalog catalog,
  Set<String> excludedMaterialIds = const {},
  AwardCoefficientTable coefficients = AwardCoefficientTable.empty,
  AwardDateRange? range,
  bool divideTeamSize = true,
}) {
  final links = materialAwardRecordLinks(
    materials,
    excludedMaterialIds: excludedMaterialIds,
    existing: manualRecords,
  );
  final autoRecords = linkedValuesOf(links);
  final outcome = competitionAwardOutcomeOf(
    records: [...manualRecords, ...autoRecords],
    standard: standard,
    range: range,
    coefficients: coefficients,
    divideTeamSize: divideTeamSize,
  );
  return CompetitionAwardReport(
    manualRecords: List.unmodifiable(manualRecords),
    autoRecords: List.unmodifiable(autoRecords),
    unlinkedMaterials: List.unmodifiable(unlinkedOf(links)),
    excludedMaterialIds: Set.unmodifiable(excludedMaterialIds),
    coefficients: coefficients,
    standard: standard,
    catalog: catalog,
    outcome: outcome,
  );
}
