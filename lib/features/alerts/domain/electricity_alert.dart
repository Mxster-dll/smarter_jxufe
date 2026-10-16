/// 电费预警的**纯领域口径**（余量 → 日均 → 四种模式 → 文案）。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑦）：
/// - 四种模式：a 阈值 / b 按日均算时间 / c 或 / d 与；默认 a、阈值 20 度、时间阈值 2 天；
/// - 日均口径 = **最近 7 天线性斜率**（不是「最后一次差值」—— 单次差值会被
///   「刚充过钱 / 假期没人住」毁掉）；
/// - **样本不足（样本数 < 3 或跨度 < 1 天）不许硬算**，如实说「数据不足」；
/// - 防打扰：同一档位不重复轰炸，**充值回升后允许再提醒**。
///
/// 本文件不 import Flutter，也不碰网络：取数在调用方（后台那趟 / 桌面定时器）。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';

/// 一次电费读数的领域形态。
class ElectricityReading {
  const ElectricityReading({
    required this.balance,
    this.unit = '度',
    this.roomNo = '',
  });

  /// 余量（度）。解析不出数字时调用方应给 `null`（**不许猜**）。
  final double? balance;

  final String unit;

  /// 房间号（取不到给空串；通知文案不依赖它）。
  final String roomNo;

  /// 未绑定宿舍（`roomId == 0`）—— 现成那趟会直接跳过，预警要**如实说原因**。
  static const ElectricityReading unbound = ElectricityReading(balance: null);
}

/// 最近 7 天的**日均消耗**（度/天）。
///
/// 口径 = 窗口内样本的最小二乘斜率取负（余量在减少 → 斜率是负的 → 取负为正）。
/// 返回 `null` = **数据不足，不许硬算**；返回 `0` = 有数据但最近七天没有净消耗
/// （刚充过值 / 假期没人住）—— 那种情况下「还能用几天」同样算不出来。
double? electricityDailyUsage(
  List<ElectricitySample> samples,
  DateTime now,
) {
  final since = now.subtract(alertElectricityWindow);
  final window =
      [
        for (final s in samples)
          if (!s.at.isBefore(since) && !s.at.isAfter(now)) s,
      ]..sort((a, b) => a.at.compareTo(b.at));
  if (window.length < alertElectricityMinSamples) return null;

  final first = window.first.at;
  final span = window.last.at.difference(first);
  if (span < alertElectricityMinSpan) return null;

  // x 用「天」（相对窗口内最早那个样本），y 用余量。
  final xs = <double>[
    for (final s in window) s.at.difference(first).inMinutes / (60 * 24),
  ];
  final ys = <double>[for (final s in window) s.balance];
  final n = window.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var numerator = 0.0;
  var denominator = 0.0;
  for (var i = 0; i < n; i++) {
    numerator += (xs[i] - mx) * (ys[i] - my);
    denominator += (xs[i] - mx) * (xs[i] - mx);
  }
  if (denominator <= 0) return null;
  final slope = numerator / denominator; // 度/天（负 = 在消耗）
  final used = -slope;
  if (!used.isFinite) return null;
  return used > 0 ? used : 0;
}

/// 电费这一趟的判定结果。
class ElectricityAlertVerdict {
  const ElectricityAlertVerdict({
    required this.balance,
    required this.dailyUsage,
    required this.daysLeft,
    required this.thresholdHit,
    required this.daysHit,
    required this.shouldAlert,
    required this.rearm,
    required this.statusText,
  });

  final double balance;

  /// 最近 7 天日均消耗（度/天）；`null` = 数据不足。
  final double? dailyUsage;

  /// 预测还能用几天；`null` = 算不出来（数据不足 / 最近没有净消耗）。
  final double? daysLeft;

  final bool thresholdHit;
  final bool daysHit;

  /// 本次要不要推通知。
  final bool shouldAlert;

  /// 本次要不要**清掉**「已提醒」标记（余量回升到安全线以上 = 充过值）。
  final bool rearm;

  /// 状态行文案（设置页显示；「数据不足」如实写在这里，不许编数字）。
  final String statusText;

  /// 有数据但算不出天数的原因（给状态行与通知文案用）。
  bool get daysUnknown => daysLeft == null;
}

/// 判定电费（纯函数，时钟与样本都从外面给）。
ElectricityAlertVerdict evaluateElectricityAlert({
  required ElectricityReading reading,
  required AlertPrefs prefs,
  required List<ElectricitySample> samples,
  required DateTime now,
  required bool alerted,
}) {
  final balance = reading.balance;
  final threshold = prefs.safeElectricityThreshold;
  final daysThreshold = prefs.safeElectricityDaysThreshold;

  if (balance == null) {
    return const ElectricityAlertVerdict(
      balance: 0,
      dailyUsage: null,
      daysLeft: null,
      thresholdHit: false,
      daysHit: false,
      shouldAlert: false,
      rearm: false,
      statusText: '未绑定宿舍，无法预警（先在电费页绑定房间）',
    );
  }

  final daily = electricityDailyUsage(samples, now);
  final used = (daily != null && daily > 0) ? daily : null;
  final daysLeft = used == null ? null : balance / used;

  final thresholdHit = balance <= threshold;
  final daysHit = daysLeft != null && daysLeft <= daysThreshold;

  final bool shouldAlert;
  switch (prefs.electricityMode) {
    case ElectricityAlertMode.threshold:
      shouldAlert = thresholdHit;
    case ElectricityAlertMode.daily:
      // 数据不足 → **不硬算、不推**（状态行如实说数据不足）。
      shouldAlert = daysHit;
    case ElectricityAlertMode.thresholdOrDaily:
      shouldAlert = thresholdHit || daysHit;
    case ElectricityAlertMode.thresholdAndDaily:
      shouldAlert = daysHit && thresholdHit;
  }

  final safeByBalance = balance > threshold + alertElectricityRearmMargin;
  final safeByDays =
      daysLeft != null &&
      daysLeft > daysThreshold + alertElectricityDaysRearmMargin;
  final bool rearm;
  switch (prefs.electricityMode) {
    case ElectricityAlertMode.threshold:
      rearm = safeByBalance;
    case ElectricityAlertMode.daily:
      rearm = safeByDays;
    case ElectricityAlertMode.thresholdOrDaily:
      // 「任一命中就提醒」→ 要两侧都脱离触发区才算安全。
      rearm = safeByBalance && safeByDays;
    case ElectricityAlertMode.thresholdAndDaily:
      // 「都命中才提醒」→ 任一侧脱离就够。
      rearm = safeByBalance || safeByDays;
  }

  return ElectricityAlertVerdict(
    balance: balance,
    dailyUsage: daily,
    daysLeft: daysLeft,
    thresholdHit: thresholdHit,
    daysHit: daysHit,
    shouldAlert: shouldAlert,
    rearm: rearm,
    statusText: _statusText(
      balance: balance,
      unit: reading.unit,
      daily: daily,
      daysLeft: daysLeft,
      threshold: threshold,
      daysThreshold: daysThreshold,
      mode: prefs.electricityMode,
      alerted: alerted,
    ),
  );
}

/// 状态行：数值 + 模式 + 「数据不足」如实说。
String _statusText({
  required double balance,
  required String unit,
  required double? daily,
  required double? daysLeft,
  required double threshold,
  required double daysThreshold,
  required ElectricityAlertMode mode,
  required bool alerted,
}) {
  final head = '余量 ${_num(balance)} $unit（阈值 ${_num(threshold)} $unit）';
  final parts = <String>[head];
  if (daily == null) {
    parts.add('日均数据不足');
  } else if (daily <= 0) {
    parts.add('最近 7 天没有净消耗，算不出还能用几天');
  } else {
    parts.add('日均 ${_num(daily, digits: 2)} $unit/天');
  }
  if (daysLeft != null) {
    parts.add('预计还能用 ${_num(daysLeft)} 天（时间阈值 ${_num(daysThreshold)} 天）');
  }
  if (mode == ElectricityAlertMode.daily && daysLeft == null) {
    parts.add('模式「按日均算时间」需要至少 3 个样本、跨度 1 天，样本不足时不硬算');
  }
  if (alerted) parts.add('已提醒过（回升到阈值以上才会再提醒）');
  return parts.join(' · ');
}

/// 电费预警的通知文案。
///
/// ⚠ **不许编数字**：日均数据不足时文案里写「数据不足」，不写一个硬算出来的天数
/// （⑦ 验收 3 明确要求界面与通知文案都如实说）。
({String title, String body}) electricityAlertText({
  required ElectricityAlertVerdict verdict,
  required AlertPrefs prefs,
  required String unit,
}) {
  final threshold = prefs.safeElectricityThreshold;
  final daysThreshold = prefs.safeElectricityDaysThreshold;
  final head = StringBuffer('余量 ${_num(verdict.balance)} $unit');
  if (verdict.thresholdHit) {
    head.write('，已低于阈值 ${_num(threshold)} $unit');
  } else {
    head.write('（阈值 ${_num(threshold)} $unit，尚未跌破）');
  }
  final days = verdict.daysLeft;
  // 提到局部变量才能做 null 提升（公有字段不会被提升，直接写
  // `verdict.dailyUsage` 在 else 分支里仍是 `double?`，编译不过）。
  final dailyUsage = verdict.dailyUsage;
  final String tail;
  if (dailyUsage == null) {
    tail = '日均消耗数据不足，暂按阈值判断（后台多记几天后就能按天预测）。';
  } else if (days == null) {
    tail = '最近 7 天没有净消耗，算不出还能用几天，暂按阈值判断。';
  } else {
    tail =
        '按最近 7 天日均 ${_num(dailyUsage, digits: 2)} $unit/天估算，'
        '还能用 ${_num(days)} 天（时间阈值 ${_num(daysThreshold)} 天）。';
  }
  return (title: '宿舍电费预警', body: '$head。$tail');
}

/// 数字显示：整数不带小数点（20 而不是 20.0），其余保留一位 / 两位。
String _num(double value, {int digits = 1}) {
  if (!value.isFinite) return '—';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(digits);
}
