/// 推免成绩模块 —— 加分项的账号级持久化。
///
/// 存储口径（照 `lib/features/score_estimate/data/ge_prior_grades.dart` 的先例）：
/// - box 名 = `recommendationData`，用 `core/storage/account_scoped_box.dart` 的
///   [openAccountScopedBox] 加账号后缀（`recommendationData_2022xxxx`），
///   **账号未确定时落 `__none`**，绝不回落到别的账号；
/// - 单 key JSON 整表读写（[recommendationItemsKey]），条目本身容错解析；
/// - 任何异常都吞掉（打日志），读取失败按「空列表」处理，落盘失败不影响界面。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import '../domain/recommendation_item.dart';
import 'recommendation_data.dart';

export 'recommendation_data.dart' show
    recommendationBoxBase, recommendationItemsKey, recommendationExcludedKey;

RecommendationData _data(String? account) =>
    AppKernel.instance.recommendationData(account ?? '');

/// 读取本账号已登记的加分项。
Future<List<RecommendationBonusItem>> loadRecommendationItems({
  String? account,
}) => _data(account).loadItems();

/// 写回本账号的加分项（尽力而为，不抛）。
Future<void> saveRecommendationItems({
  String? account,
  required List<RecommendationBonusItem> items,
}) => _data(account).saveItems(items);

/// 推免成绩页的加分项存储（ChangeNotifier：增删改即时反映到界面）。
class RecommendationStore extends ChangeNotifier {
  RecommendationStore({this.account = ''});

  /// 当前账号（学号）；空 = 账号未确定。
  final String account;

  List<RecommendationBonusItem> _items = const [];
  Set<String> _excludedMaterials = const {};
  bool _loaded = false;
  Future<void>? _loading;

  List<RecommendationBonusItem> get items => _items;

  /// 被忽略的材料 id（自动带入时跳过，见 [recommendationExcludedKey]）。
  Set<String> get excludedMaterialIds => _excludedMaterials;

  /// 是否已从磁盘读过一次（未读完时不要写盘，否则会覆盖掉旧数据）。
  bool get loaded => _loaded;

  /// 幂等加载（多次调用只读一次盘）。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    _items = await loadRecommendationItems(account: account);
    _excludedMaterials = await loadRecommendationExcluded(account: account);
    _loaded = true;
    notifyListeners();
  }

  Future<void> add(RecommendationBonusItem item) async {
    await _saveItem(item, replace: false);
  }

  Future<void> update(RecommendationBonusItem item) async {
    await _saveItem(item, replace: true);
  }

  Future<void> _saveItem(RecommendationBonusItem item, {required bool replace}) async {
    await ensureLoaded();
    _items = await _data(account).manualItems.save(item, replace: replace);
    if (hasListeners) notifyListeners();
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    _items = (await _data(account).manualItems.remove(id)).values;
    if (hasListeners) notifyListeners();
  }

  /// 「忽略」一条材料自动带入的条目（不改材料库本身，只在本页不再自动计入）。
  Future<void> excludeMaterial(String materialId) =>
      _setMaterialExcluded(materialId, excluded: true);

  /// 取消忽略（自动条目会重新出现）。
  Future<void> includeMaterial(String materialId) =>
      _setMaterialExcluded(materialId, excluded: false);

  Future<void> _setMaterialExcluded(String materialId, {required bool excluded}) async {
    await ensureLoaded();
    final result = await _data(account).setMaterialExcluded(
      materialId, excluded: excluded,
    );
    _excludedMaterials = result.ids;
    if (hasListeners) notifyListeners();
  }
}

/// 读取本账号被忽略的材料 id。
Future<Set<String>> loadRecommendationExcluded({String? account}) =>
    _data(account).loadExcluded();

/// 写回本账号被忽略的材料 id（尽力而为，不抛）。
Future<void> saveRecommendationExcluded({
  String? account,
  required Set<String> materialIds,
}) => _data(account).saveExcluded(materialIds);

/// 加分项 store（切账号自动换实例）。
final recommendationStoreProvider = ChangeNotifierProvider<RecommendationStore>(
  (ref) {
    final account = ref.watch(currentAccountProvider);
    final store = RecommendationStore(account: account);
    // 立即预载：页面首帧就能显示已登记的条目，不会先闪一次空列表。
    unawaited(store.ensureLoaded());
    return store;
  },
);
