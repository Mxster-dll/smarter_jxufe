/// 课表显示偏好与「按学期读缓存课表」的 provider。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 课表显示偏好（Hive `schedulePrefs` / key `display`）。
///
/// ⚠ 只读不写：**唯一写入点 = 设置页「课表」节**（用户 2026-09-17 裁定，
/// 与 §3「新增用户偏好一律收拢到设置页」一致）。
final scheduleDisplayPrefsStoreProvider =
    ChangeNotifierProvider<ScheduleDisplayPrefsStore>((ref) {
      final store = ScheduleDisplayPrefsStore();
      unawaited(store.ensureLoaded());
      return store;
    });

/// 设置页和 CLI 使用同一份本学期周末统计，只查所选账号的本机课表。
final scheduleWeekendCountsProvider = FutureProvider.autoDispose
    .family<({int saturday, int sunday})?, String>((ref, account) async {
      if (account.trim().isEmpty) return null;
      final summary = await AppKernel.instance.scheduleWeekendSummary(
        account: account,
        now: DateTime.now(),
      );
      return summary.counts;
    });

/// AI 使用的某学期课表（只读调用时选定的账号；没有缓存就是空列表）。
final scheduleCachedEntriesProvider = FutureProvider.autoDispose
    .family<List<ScheduleEntry>, ({String account, ({int xn, int xq}) term})>((
      ref,
      query,
    ) async {
      final cached = await AppKernel.instance.readAccountScheduleCache(
        account: query.account,
        term: query.term,
      );
      return cached?.entries ?? const <ScheduleEntry>[];
    });
