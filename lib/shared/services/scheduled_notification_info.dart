import 'package:meta/meta.dart';

/// 已排定的定时通知（供业务规则与系统排期对账）。
@immutable
class ScheduledNotificationInfo {
  const ScheduledNotificationInfo({required this.id, this.payload});

  final int id;

  /// 排期时写入的负载（截止提醒写的是触发时刻的 epoch 毫秒）。
  final String? payload;
}
