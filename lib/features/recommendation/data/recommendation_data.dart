import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';
import 'package:smarter_jxufe/features/materials/data/manual_award_ledger.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';

import '../domain/recommendation_item.dart';

const String recommendationBoxBase = 'recommendationData';
const String recommendationItemsKey = 'items';
const String recommendationExcludedKey = 'excludedMaterials';

/// The persisted inputs; auto-linked items are derived, not saved.
class RecommendationData {
  const RecommendationData(this.account);

  final String account;

  static final _items = AccountScopedJsonList<RecommendationBonusItem>(
    recommendationBoxBase, recommendationItemsKey,
    decode: RecommendationBonusItem.fromJson,
    encode: (item) => item.toJson(),
  );
  static final _excluded = AccountScopedJsonList.strings(
    recommendationBoxBase, recommendationExcludedKey,
  );

  Future<List<RecommendationBonusItem>> loadItems() => _items.read(account);

  ManualAwardLedger<RecommendationBonusItem> get manualItems =>
      ManualAwardLedger(_items, account, (item) => item.id, (item) {
        if (item.optionId.trim().isEmpty || item.optionLabel.trim().isEmpty) {
          return '请选择有效的推免加分项目。';
        }
        if (item.teamSize < kMinTeamSize || item.teamSize > kMaxTeamSize) {
          return '团队人数必须在 $kMinTeamSize 到 $kMaxTeamSize 之间。';
        }
        return null;
      });

  Future<void> saveItems(List<RecommendationBonusItem> items) =>
      _items.write(account, items);

  Future<Set<String>> loadExcluded() async =>
      (await _excluded.read(account)).toSet();

  Future<void> saveExcluded(Set<String> ids) => _excluded.write(account, ids);

  Future<({Set<String> ids, bool changed})> setMaterialExcluded(
    String materialId, {required bool excluded}
  ) => _excluded.setMembership(account, materialId, present: excluded);
}
