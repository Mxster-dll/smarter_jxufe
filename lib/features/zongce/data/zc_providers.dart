/// 综测 providers：存储 + 自动源（课程加权 / 第二课堂志愿时长，**均按测评学年**）。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_providers.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_year_sources.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final zcStoreProvider = FutureProvider<ZcStore>((ref) async {
  final account = ref.watch(currentAccountProvider);
  final dir = await getApplicationSupportDirectory();
  // Preserve the original attachment directory; only the metadata is account-scoped.
  final filesDir = p.join(dir.path, 'zc_files');
  await Directory(filesDir).create(recursive: true);
  return AppKernel.instance.zcStore(account, filesDir: filesDir);
});

/// 证明材料库（数据源层，供测算页与独立材料库页共同 watch）。
/// 任一侧保存/删除材料后 `ref.invalidate(zcMaterialsProvider)` 即全链路刷新。
final zcMaterialsProvider = FutureProvider<List<ZcMaterial>>((ref) async {
  final store = await ref.watch(zcStoreProvider.future);
  return store.loadMaterials();
});

/// 自动源 · 该**测评学年**的课程加权成绩（`yearEnd` = 学年结束年）。
///
/// 口径（用户 2026-09-16 裁定「综测按学年算」）：只统计学期落在该学年的课程
/// —— `yearEnd` 2026 → 2025-2026 学年 → 学期码 `251/252/253`。
/// 数据来自成绩缓存（账号隔离 + 成绩页排除名单 + 同课去重，见
/// `gePriorGradesProvider`），**离线可读**；该学年无成绩 / 未登录 → null
/// （界面回退手动填写）。
final zcAutoWeightProvider = FutureProvider.family<double?, int>((
  ref,
  yearEnd,
) async {
  try {
    final grades = await ref.watch(gePriorGradesProvider.future);
    return zcWeightedForYear(grades, yearEnd: yearEnd);
  } catch (_) {
    return null;
  }
});

/// 自动源 · 该**测评学年**内认定的第二课堂志愿时长（小时）。
///
/// 活动按活动日期归入学年窗口（唯一实现见 `school_calendar/domain/school_time.dart`）：
/// 校历取得到就用真实窗口 `[yearEnd-1] 第一学期第一天 ~ [yearEnd] 学年第一天前一天`，
/// 取不到退回 `[yearEnd-1]-09-01 ~ [yearEnd]-08-31`；一条日期都取不到 → null
/// （回退手动填写，**别显示 0**）。
final zcAutoVolunteerProvider = FutureProvider.family<double?, int>((
  ref,
  yearEnd,
) async {
  try {
    final account = ref.watch(currentAccountProvider);
    return await AppKernel.instance.zcAutoVolunteerHours(account, yearEnd);
  } catch (_) {
    return null;
  }
});
