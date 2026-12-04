import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

/// 内置离线学期快照（同步可得，无需 GUID）。
///
/// 「当下学期」判定（[currentSchoolTerm]）与教学周推算（[resolveTeachingWeek]）
/// 都要按**日期区间**定位学期，故需要一个同步数据源 —— 实时校历是异步的，
/// 首帧拿不到。快照覆盖 2017 秋 ~ 2026 秋，见 wxcal_offline_data.dart。
final offlineSemesterTermsProvider = Provider<List<WxSemesterArrangement>>(
  (ref) => AppKernel.offlineSemesterTerms(),
);

/// 全部学期官方安排（实时优先，离线兜底）。
///
/// 实时源需要用户在设置里填写平台 GUID（[platformGuidProvider]），且构建时注入
/// appSecret。任一缺失或实时请求失败时回退内置快照
/// （离线快照覆盖 2017 秋 ~ 2026 秋）。
final wxArrangementsProvider = FutureProvider<WxArrangementSnapshot>(
  (ref) async {
    // Preserve Riverpod invalidation when the shared GUID changes; actual storage,
    // Dio and repository assembly remain owned by AppKernel.
    await ref.watch(platformGuidProvider.future);
    return AppKernel.instance.wxcalArrangements();
  },
);
