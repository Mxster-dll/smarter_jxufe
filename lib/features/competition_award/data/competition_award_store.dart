/// 竞赛奖励模块 —— 获奖记录的账号级持久化 + providers（资料库取数）。
///
/// 存储照 `lib/features/recommendation/data/recommendation_store.dart` 的先例：
/// 账号级 box（基底 `competitionAwardData`）+ 单 key JSON 整表 + 容错解析。
///
/// 资料库取数（用户口径「自动资料库里获取竞赛信息」）：
/// - 目录：`rulesCatalogProvider` 里**标题含「竞赛目录」**的全部文档（2024-2025 / 2025-2026…），
///   逐个解析成版本，按年份降序 → [CompetitionCatalog]；
/// - 奖励标准：标题含「学科竞赛管理办法」的文档 → [AwardStandard]。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/rules/data/rules_repository.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import '../domain/award_coefficient.dart';
import '../domain/award_record.dart';
import '../domain/award_standard.dart';
import '../domain/competition_catalog.dart';
import 'competition_award_data.dart';

export 'competition_award_data.dart' show
    competitionAwardBoxBase,
    competitionAwardRecordsKey,
    competitionAwardExcludedKey,
    competitionAwardCoefficientsKey;

CompetitionAwardData _data(String? account) =>
    AppKernel.instance.competitionAwardData(account ?? '');

Future<List<CompetitionAwardRecord>> loadCompetitionAwardRecords({
  String? account,
}) => _data(account).loadRecords();

Future<void> saveCompetitionAwardRecords({
  String? account,
  required List<CompetitionAwardRecord> records,
}) => _data(account).saveRecords(records);

/// 读取本账号的赛事经验系数表。
Future<List<AwardCoefficient>> loadCompetitionAwardCoefficients({
  String? account,
}) => _data(account).loadCoefficients();

/// 写回本账号的赛事经验系数表（尽力而为，不抛）。
Future<void> saveCompetitionAwardCoefficients({
  String? account,
  required List<AwardCoefficient> coefficients,
}) => _data(account).saveCoefficients(coefficients);

/// 获奖记录 store（增删改即时反映到界面）。
class CompetitionAwardStore extends ChangeNotifier {
  CompetitionAwardStore({this.account = ''});

  final String account;

  List<CompetitionAwardRecord> _records = const [];
  Set<String> _excludedMaterials = const {};
  List<AwardCoefficient> _coefficients = const [];
  bool _loaded = false;
  Future<void>? _loading;

  List<CompetitionAwardRecord> get records => _records;

  /// 被忽略的材料 id（自动带入时跳过，见 [competitionAwardExcludedKey]）。
  Set<String> get excludedMaterialIds => _excludedMaterials;

  /// 赛事经验系数（手动设置，见 [competitionAwardCoefficientsKey]）。
  List<AwardCoefficient> get coefficients => _coefficients;

  /// 计算层直接吃的表（查询唯一入口）。
  AwardCoefficientTable get coefficientTable =>
      AwardCoefficientTable(_coefficients);

  bool get loaded => _loaded;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    _records = await loadCompetitionAwardRecords(account: account);
    _excludedMaterials = await loadCompetitionAwardExcluded(account: account);
    _coefficients = await loadCompetitionAwardCoefficients(account: account);
    _loaded = true;
    notifyListeners();
  }

  Future<void> add(CompetitionAwardRecord record) async {
    await _saveRecord(record, replace: false);
  }

  Future<void> update(CompetitionAwardRecord record) async {
    await _saveRecord(record, replace: true);
  }

  Future<void> _saveRecord(CompetitionAwardRecord record, {required bool replace}) async {
    await ensureLoaded();
    _records = await _data(account).manualRecords.save(record, replace: replace);
    if (hasListeners) notifyListeners();
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    _records = (await _data(account).manualRecords.remove(id)).values;
    if (hasListeners) notifyListeners();
  }

  /// 「忽略」一条材料自动带入的记录（不改材料库本身，只在本页不再自动计入）。
  Future<void> excludeMaterial(String materialId) =>
      _setMaterialExcluded(materialId, excluded: true);

  /// 取消忽略（自动记录会重新出现）。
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

  /// 设置 / 覆盖某赛事的经验系数（同名按归一后的名字覆盖）。
  Future<void> setCoefficient(String competitionName, double factor) async {
    await ensureLoaded();
    final result = await _data(account).setCoefficient(competitionName, factor);
    _coefficients = result.values;
    if (hasListeners) notifyListeners();
  }

  /// 删除某赛事的系数（该赛事恢复按办法标准全额计算）。
  Future<void> removeCoefficient(String competitionName) async {
    await ensureLoaded();
    final result = await _data(account).removeCoefficient(competitionName);
    _coefficients = result.values;
    if (hasListeners) notifyListeners();
  }
}

/// 读取本账号被忽略的材料 id。
Future<Set<String>> loadCompetitionAwardExcluded({String? account}) =>
    _data(account).loadExcluded();

/// 写回本账号被忽略的材料 id（尽力而为，不抛）。
Future<void> saveCompetitionAwardExcluded({
  String? account,
  required Set<String> materialIds,
}) => _data(account).saveExcluded(materialIds);

final competitionAwardStoreProvider =
    ChangeNotifierProvider<CompetitionAwardStore>((ref) {
      final account = ref.watch(currentAccountProvider);
      final store = CompetitionAwardStore(account: account);
      unawaited(store.ensureLoaded());
      return store;
    });

final _competitionAwardLibraryProvider = Provider((ref) {
  return AppKernel.instance.competitionAwardLibrary(
    readMarkdown: (doc) => rootBundle.loadString(doc.mdAsset),
  );
});

/// 资料库里的竞赛目录文档（标题含「竞赛目录」），按标题年份降序。
final competitionCatalogDocsProvider = FutureProvider<List<RuleDoc>>((ref) async {
  final library = ref.watch(_competitionAwardLibraryProvider);
  final catalog = await ref.watch(rulesCatalogProvider.future);
  return library.catalogDocs(catalog);
});

/// 竞赛目录（全部版本，新 → 旧）。
final competitionCatalogProvider = FutureProvider<CompetitionCatalog>((ref) async {
  final library = ref.watch(_competitionAwardLibraryProvider);
  final docs = await ref.watch(competitionCatalogDocsProvider.future);
  return library.loadCatalog(docs);
});

/// 学科竞赛管理办法的文档（奖励标准出处）。
final awardStandardDocProvider = FutureProvider<RuleDoc?>((ref) async {
  final library = ref.watch(_competitionAwardLibraryProvider);
  final catalog = await ref.watch(rulesCatalogProvider.future);
  return library.standardDoc(catalog);
});

/// 奖励标准（解析自资料库文档）。
final awardStandardProvider = FutureProvider<AwardStandard>((ref) async {
  final library = ref.watch(_competitionAwardLibraryProvider);
  final doc = await ref.watch(awardStandardDocProvider.future);
  return library.loadStandard(doc);
});
