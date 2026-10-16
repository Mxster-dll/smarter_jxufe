/// 网费预警的**纯领域口径**（计费周期截止 → 还剩几天 → 文案）。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑦ 的 7.2）：
/// - **一级取数 = `account.expireAt`**（网络服务 `/dashboard` 的 `stopDate`，
///   App 已解析成 `NetworkAccount.expireAt`）—— 学校把「计费周期截止」算好了放在
///   同一个响应里，**不必自己「充值日 + 30 天」**；
/// - **二级兜底 = 手动设置的到期日**（设置页里填，界面必须标明是手动值）；
/// - 两层都取不到 → **如实说「取不到到期日」，不许猜**；
/// - ⚠ **所有套餐都是 30 个日历日**（《网费充值须知》第 5 条）→ 30 天 ≠ 一个自然月，
///   到期日**逐月漂移**，所以任何「每月 X 号」的文案都是错的；
/// - `stopDate` 是**零点** → 判「还剩几天」按**日**比较，`expireAt` 当天算最后一天。
///
/// 术语唯一出处：[kNetFeeCycleLabel]（学校 `/dashboard` 页面口径，与小程序一致）——
/// 它**住在网络服务模块**（`network_service_format.dart`）：预警要显示它，但网络服务
/// 不许反过来 import 预警（那会造出一条 feature 双向依赖环，棘轮钉着）。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';

/// 计费周期这个字段的**唯一叫法** / 计费周期文案（起 ~ 止）。
///
/// 转发别名：真身在 `features/network_service/domain/network_service_format.dart`
/// （依赖方向的原因见那里的注释）。预警侧的代码只 import 本文件即可。
export 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart'
    show kNetFeeCycleLabel, netFeeCycleText;

/// 网费账号读数（网络服务 `/dashboard` 的 `window.user` 子集）。
class NetFeeReading {
  const NetFeeReading({
    this.startAt,
    this.expireAt,
    this.active = true,
    this.balance,
    this.planName = '',
  });

  /// 计费周期起（`startDate`）。
  final DateTime? startAt;

  /// 计费周期止（`stopDate`，零点 = 周期最后一天）。
  final DateTime? expireAt;

  /// 账号是否正常（`useFlag == 1`；false = 停机）。
  final bool active;

  /// 余额（元）—— 顺手给仪表盘那格用，预警本身不依赖它。
  final double? balance;

  final String planName;
}

/// 到期日是从哪一层拿到的。
enum NetFeeExpirySource {
  /// 一级：网络服务的 `account.expireAt`（权威值）。
  account,

  /// 二级：用户手动设置。
  manual,

  /// 两层都没有。
  none;

  /// 界面上的来源标注。
  String get label => switch (this) {
    NetFeeExpirySource.account => '来自网络服务',
    NetFeeExpirySource.manual => '手动设置的值',
    NetFeeExpirySource.none => '取不到到期日',
  };
}

/// 解析出来的到期日（含来源）。
class NetFeeExpiry {
  const NetFeeExpiry({
    required this.source,
    this.startAt,
    this.expireAt,
  });

  final NetFeeExpirySource source;
  final DateTime? startAt;
  final DateTime? expireAt;

  bool get hasExpiry => expireAt != null;

  /// 计费周期文案：`2026-09-13 ~ 2027-02-27`（起 ~ 止）。
  ///
  /// 缺一头就写一头，两头都缺给空串（由调用方写原因，**不许留白也不许猜**）。
  String get cycleText => netFeeCycleText(startAt: startAt, expireAt: expireAt);
}

/// 计费周期文案的唯一实现：`起 ~ 止`（⑦ 要求把小程序的显示方式带过来）。

/// 一级 + 二级兜底：拿到权威值就用它，否则用手动值，都没有就如实说取不到。
NetFeeExpiry resolveNetFeeExpiry(NetFeeReading? reading, AlertPrefs prefs) {
  final fromAccount = alertDateOnly(reading?.expireAt);
  if (fromAccount != null) {
    return NetFeeExpiry(
      source: NetFeeExpirySource.account,
      startAt: alertDateOnly(reading?.startAt),
      expireAt: fromAccount,
    );
  }
  final manual = prefs.safeManualExpireOn;
  if (manual != null) {
    return NetFeeExpiry(source: NetFeeExpirySource.manual, expireAt: manual);
  }
  return const NetFeeExpiry(source: NetFeeExpirySource.none);
}

/// 距到期还剩几天（**按日比较**；`expireAt` 当天 = 0 = 最后一天）。
///
/// 已过期返回负数（文案里如实写「已过期 N 天」，不写「还剩 -N 天」）。
int? netFeeDaysLeft(DateTime? expireAt, DateTime now) {
  final end = alertDateOnly(expireAt);
  if (end == null) return null;
  return end.difference(alertDateOnly(now)!).inDays;
}

/// 网费这一趟的判定结果。
class NetFeeAlertVerdict {
  const NetFeeAlertVerdict({
    required this.expiry,
    required this.daysLeft,
    required this.stopped,
    required this.shouldAlert,
    required this.statusText,
  });

  final NetFeeExpiry expiry;

  /// 还剩几天（null = 取不到到期日）。
  final int? daysLeft;

  /// 账号停机（`useFlag == 0`）：谈「到期」没有意义，要如实区分。
  final bool stopped;

  final bool shouldAlert;

  /// 状态行文案。
  final String statusText;

  /// 有没有拿到到期日（两级兜底都没拿到 = false → 页面如实说「取不到」）。
  bool get hasExpiry => expiry.hasExpiry;
}

/// 判定网费（纯函数）。
NetFeeAlertVerdict evaluateNetFeeAlert({
  required NetFeeReading? reading,
  required AlertPrefs prefs,
  required DateTime now,
  required String alertedFor,
}) {
  final expiry = resolveNetFeeExpiry(reading, prefs);
  final stopped = reading != null && !reading.active;
  final days = netFeeDaysLeft(expiry.expireAt, now);
  final limit = prefs.safeNetFeeDays;

  if (!expiry.hasExpiry) {
    return NetFeeAlertVerdict(
      expiry: expiry,
      daysLeft: null,
      stopped: stopped,
      shouldAlert: false,
      statusText: stopped
          ? '账号已停机，$kNetFeeCycleLabel截止日无从谈起（先复通）'
          : '取不到$kNetFeeCycleLabel截止日（网络服务没给 stopDate），'
                '请在上面的「手动设置到期日」里填一个',
    );
  }

  final cycle = expiry.cycleText;
  final remain = _remainText(days);
  final key = alertDateKey(expiry.expireAt);
  final already = alertedFor.trim() == key && key.isNotEmpty;
  // 来源标注**每一档都带上**（⑦ 要求手动值必须标明 —— 只在某一档标会漏）。
  final source = expiry.source.label;

  final String statusText;
  if (stopped) {
    statusText =
        '账号已停机，谈「到期」没有意义（$kNetFeeCycleLabel $cycle）· $source';
  } else if (days == null) {
    statusText = '$kNetFeeCycleLabel $cycle · $source';
  } else if (days > limit) {
    statusText =
        '$kNetFeeCycleLabel $cycle · $remain（距提醒线 $limit 天还早）· $source';
  } else if (already) {
    statusText =
        '$kNetFeeCycleLabel $cycle · $remain · 已提醒过（同一天不重复推）· $source';
  } else {
    statusText = '$kNetFeeCycleLabel $cycle · $remain · 该提醒了 · $source';
  }

  // 停机时不谈到期；只剩提醒线以内、且这个到期日还没提醒过 → 推一条。
  final shouldAlert =
      !stopped && days != null && days <= limit && !already;

  return NetFeeAlertVerdict(
    expiry: expiry,
    daysLeft: days,
    stopped: stopped,
    shouldAlert: shouldAlert,
    statusText: statusText,
  );
}

/// 网费预警的通知文案：**必须含具体日期与剩余天数**（⑦ 验收 1）。
({String title, String body}) netFeeAlertText({
  required NetFeeAlertVerdict verdict,
  required AlertPrefs prefs,
}) {
  final cycle = verdict.expiry.cycleText;
  final remain = _remainText(verdict.daysLeft);
  final source = verdict.expiry.source == NetFeeExpirySource.manual
      ? '（${verdict.expiry.source.label}）'
      : '';
  return (
    title: '校园网计费周期快到了',
    body:
        '$kNetFeeCycleLabel $cycle$source · $remain。\n'
        '所有套餐都是 30 个日历日，所以到期日会逐月漂移；'
        '建议提前充值，别等断网。',
  );
}

/// 剩余天数文案（**不许出现「每月 X 号」那种心智模型**）。
String _remainText(int? days) {
  if (days == null) return '取不到到期日';
  if (days > 0) return '还剩 $days 天';
  if (days == 0) return '今天是最后一天';
  return '已过期 ${-days} 天';
}
