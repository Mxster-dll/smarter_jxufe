/// 推免成绩模块 —— providers（资料库定位 → 解析 → 推免加权取数）。
///
/// 「自动从资料库获取」的落点就在本文件：**文档不是写死的资产路径**，而是先读
/// `rulesCatalogProvider`（`assets/rules/meta/rules_catalog.json` 的运行时形态），
/// 按分类/家族名找到那份办法，再用它的 `mdAsset` 读正文（见用户 2026-09-17 口径：
/// 「自动从资料库里获取加分项 / 具体加分项参考 app 目前『规章制度』部分」）。
/// 学校把新版办法放回资料库后，这里无需改代码即可跟着更新。
library;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/grades/data/providers/curriculum_importance_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart';
import 'package:smarter_jxufe/features/rules/data/rules_repository.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import '../../domain/bonus_catalog.dart';

export 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart'
    show RecommendationWeightedResult;

/// 资料库中承载「推免附加分标准」的那份文档。
///
/// 定位顺序：① 分类「升学推免」下的家族 → ② 家族名含「推免」→ ③ 标题含「免试攻读」。
/// 取家族的 `defaultDoc`（catalog 里标注的最新修订版正文，不是印发通知）。
final recommendationRuleDocProvider = FutureProvider<RuleDoc?>((ref) async {
  final catalog = await ref.watch(rulesCatalogProvider.future);
  return AppKernel.instance.recommendationLibrary().ruleDoc(catalog);
});

/// 推免附加分目录（解析自资料库文档；解析失败 = [BonusCatalog.empty]）。
final bonusCatalogProvider = FutureProvider<BonusCatalog>((ref) async {
  final doc = await ref.watch(recommendationRuleDocProvider.future);
  return AppKernel.instance.recommendationLibrary(
    readMarkdown: (doc) => rootBundle.loadString(doc.mdAsset),
  ).loadCatalog(doc);
});

/// 推免加权平均成绩（主干×0.7 + 非主干×0.3）——**离线**取数：
/// 成绩来自成绩缓存（`gePriorGradesProvider`，账号隔离、已排除名单），
/// 课程地位来自本专业培养方案缓存（`curriculumImportanceMapProvider`）。
final recommendationWeightedResultProvider =
    FutureProvider<RecommendationWeightedResult>((ref) async {
      final grades = await ref.watch(gePriorGradesProvider.future);
      final importance = await ref.watch(curriculumImportanceMapProvider.future);
      return AppKernel.instance.recommendationWeighted(grades, importance);
    });
