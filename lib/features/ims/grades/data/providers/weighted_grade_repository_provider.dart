import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/weighted_grade_repository.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 加权/排名仓库 —— **装配已上收到内核**（2026-11-04 · 与 CLI 共用一份装配）。
final weightedGradeRepositoryProvider = FutureProvider<WeightedGradeRepository>(
  (ref) {
    final account = ref.watch(currentAccountProvider);
    return AppKernel.instance.weightedGradeRepository(account: account);
  },
);

/// 按类型 ID 获取加权排名。typeId: 1=课程加权所有学年。
final weightedGradeRankingProvider = FutureProvider.family<WeightedGrade?, int>(
  (ref, typeId) async {
    final repo = await ref.watch(weightedGradeRepositoryProvider.future);
    final result = await repo.getWeightedGrade(typeId: typeId);
    return result.fold((_) => null, (wg) => wg);
  },
);
