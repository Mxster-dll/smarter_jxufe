import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/providers/schedule_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// GUI 与 CLI 共用内核中的作息时间表仓库。
final periodTableRepositoryProvider = Provider<PeriodTableRepository>(
  (ref) => AppKernel.instance.periodTableRepository,
);

/// 当前学段的作息时间表。
///
/// 学年学期口径与课表完全一致：校历区间优先，
/// 假期取下一学期，月份经验规则仅作兜底。
final currentPeriodTableProvider = FutureProvider<PeriodTable>((ref) {
  final repo = ref.watch(periodTableRepositoryProvider);
  return repo.getCurrentTable(
    now: DateTime.now(),
    terms: ref.watch(offlineSemesterTermsProvider),
  );
});

/// 缓存中最近一个学期的作息表（不联网）。
///
/// 用于界面首帧先渲染已知内容，避免空白等待。
final cachedPeriodTableProvider = FutureProvider<PeriodTable>(
  (ref) => ref.watch(periodTableRepositoryProvider).cachedOrBuiltin(),
);

/// 当前教学周。
///
/// 口径说明见 `domain/teaching_week.dart`：**第 1 教学周 = 学期 `start` 所在周**
/// （261 → 2026-09-07）。注意「老生开始上课」09-14 属第 2 周，不是第 1 周。
final teachingWeekProvider = FutureProvider<TeachingWeek?>((ref) async {
  return resolveTeachingWeek(
    DateTime.now(),
    terms: ref.watch(offlineSemesterTermsProvider),
  );
});

/// 课表缓存仓库（cache-first，离线可用）。
final scheduleCacheRepositoryProvider = FutureProvider<ScheduleCacheRepository>(
  (ref) async {
    final inner = await ref.watch(scheduleRepositoryProvider.future);
    return ScheduleCacheRepository(inner);
  },
);
