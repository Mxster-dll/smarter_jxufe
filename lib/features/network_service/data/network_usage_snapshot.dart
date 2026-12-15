import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_usage_snapshot.dart';

export 'package:smarter_jxufe/features/network_service/domain/network_usage_snapshot.dart';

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
