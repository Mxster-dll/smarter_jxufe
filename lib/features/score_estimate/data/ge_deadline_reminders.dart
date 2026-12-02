/// 分数估计 · 截止日期提醒（系统本地通知排期）。
///
/// 口径（2026-09-15 立，改动前先读）：
/// - 每条截止日期按 [geDeadlineDefaultLeads] 排 **提前 1 天 + 提前 1 小时** 两条；
/// - 重复条目（每周 / 每两周）**预排未来 [geDeadlineScheduleHorizon] 次**（每次 2 条，
///   约覆盖一个月）；之后每次 App 回前台 / 数据变动都会**整段重排**；
/// - 重排 = 先撤掉本模块 id 区间里的全部排期，再按需重排（**不需要额外记账**）；
///   已排内容与期望完全一致时直接跳过（避免每次回前台都扰动系统闹钟）；
/// - 已经过去的提醒时刻**不排**：Windows 插件对过去时刻直接抛
///   `ArgumentError: cannot schedule notifications in the past`，Android 会立刻弹出；
/// - 通知 id = [geDeadlineNotifyIdBase] + 序号（按 触发时刻 / deadlineId / 提前量 稳定排序），
///   上限 [geDeadlineMaxScheduled] 条。
library;

import 'package:flutter/foundation.dart';

import 'package:smarter_jxufe/shared/services/notification_service.dart';

import '../domain/ge_deadline.dart';
import '../domain/ge_deadline_reminder_plan.dart';
import '../domain/ge_models.dart';

/// 期望排期与系统现有排期是否一致（用 payload 里的 epoch 毫秒对账）。
bool geDeadlineScheduleMatches({
  required List<GeDeadlineReminder> desired,
  required List<ScheduledNotificationInfo> pending,
}) {
  final current = <int, String>{};
  for (final p in pending) {
    if (!geDeadlineIdInRange(p.id)) continue;
    current[p.id] = p.payload ?? '';
  }
  if (current.length != desired.length) return false;
  for (final r in desired) {
    if (current[r.id] != '${r.when.millisecondsSinceEpoch}') return false;
  }
  return true;
}

/// 把系统排期对齐到 [courses]（幂等）。
///
/// 返回真正排上的条数；任何异常都吞掉并返回 0（提醒失败不能影响页面）。
Future<int> syncGeDeadlineReminders({
  required Iterable<GeCourse> courses,
  NotificationService? service,
  DateTime? now,
  List<Duration> leads = geDeadlineDefaultLeads,
  int horizon = geDeadlineScheduleHorizon,
}) async {
  final at = now ?? DateTime.now();
  final svc = service ?? NotificationService.instance;
  try {
    final desired = geDeadlineRemindersFor(
      courses: courses,
      now: at,
      leads: leads,
      horizon: horizon,
    );
    final pending = await svc.pendingScheduled();
    if (geDeadlineScheduleMatches(desired: desired, pending: pending)) {
      return desired.length;
    }
    final stale = [
      for (final p in pending)
        if (geDeadlineIdInRange(p.id)) p.id,
    ];
    if (stale.isNotEmpty) await svc.cancelScheduled(stale);
    var ok = 0;
    for (final r in desired) {
      final done = await svc.scheduleAt(
        id: r.id,
        title: r.title,
        body: r.body,
        when: r.when,
        payload: '${r.when.millisecondsSinceEpoch}',
      );
      if (done) ok++;
    }
    if (desired.isNotEmpty) {
      debugPrint('🔔 截止提醒已排期 $ok/${desired.length} 条');
    }
    return ok;
  } catch (e) {
    debugPrint('⚠ 截止提醒排期失败: $e');
    return 0;
  }
}
