import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';

typedef NetworkUsageSnapshot = ({double mb, int? start, int? end});

enum NetworkUsageChangeKind { increased, decreased, updated }

typedef NetworkUsageChange = ({NetworkUsageChangeKind kind, String text});

/// Shared projection for the dashboard capsule and CLI usage result.
NetworkUsageChange? networkUsageChange(
  NetworkUsageSnapshot? before,
  NetworkUsageSnapshot after,
) {
  if (before == null) return null;
  final changed = networkFormatFlow(before.mb) != networkFormatFlow(after.mb);
  final knownCycle =
      before.start != null &&
      before.end != null &&
      after.start != null &&
      after.end != null;
  final sameCycle = before.start == after.start && before.end == after.end;
  if (!changed && !(knownCycle && !sameCycle)) return null;
  if (!knownCycle || !sameCycle) {
    return (kind: NetworkUsageChangeKind.updated, text: '流量已更新');
  }
  final difference = after.mb - before.mb;
  final amount = networkFormatFlow(difference.abs());
  if (amount == '0 MB') {
    return (kind: NetworkUsageChangeKind.updated, text: '流量已更新');
  }
  return difference > 0
      ? (kind: NetworkUsageChangeKind.increased, text: '本周期流量增加 $amount')
      : (kind: NetworkUsageChangeKind.decreased, text: '本周期流量减少 $amount');
}

String networkUsageSnapshotKey(String account, String guid) =>
    sha256.convert(utf8.encode(jsonEncode([account.trim(), guid]))).toString();

// 不序列化 NetworkAccount：它还包含上网密码、证件号和设备标识。
final networkUsageSnapshotStore = CardSnapshotStore<NetworkUsageSnapshot>(
  boxName: 'networkUsageCardCache',
  version: 1,
  maxAge: const Duration(hours: 24),
  encode: (usage) => {'mb': usage.mb, 'start': usage.start, 'end': usage.end},
  decode: (json) {
    final mb = json['mb'];
    if (mb is! num || !mb.isFinite || mb < 0) return null;
    return (
      mb: mb.toDouble(),
      start: json['start'] as int?,
      end: json['end'] as int?,
    );
  },
);

NetworkUsageSnapshot? projectNetworkUsage(String account, NetworkAccount overview) {
  if (overview.userName.trim() != account.trim() ||
      !overview.useFlow.isFinite || overview.useFlow < 0) {
    return null;
  }
  return (
    mb: overview.useFlow,
    start: overview.startAt?.millisecondsSinceEpoch,
    end: overview.expireAt?.millisecondsSinceEpoch,
  );
}

bool canDisplayNetworkUsageSnapshot(NetworkUsageSnapshot usage, DateTime now) {
  final end = usage.end;
  if (end == null) return true;
  // stopDate 的零点表示账期最后一天，不是该天一开始就截止。
  final lastDay = DateTime.fromMillisecondsSinceEpoch(end);
  return now.isBefore(DateTime(lastDay.year, lastDay.month, lastDay.day + 1));
}
