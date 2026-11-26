import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';

const _maxAge = Duration(hours: 24);
typedef _Identity = ({String account, String key});

final _identityProvider = Provider<_Identity?>((ref) {
  final account = ref.watch(currentAccountProvider).trim();
  if (account.isEmpty) return null;
  final guid = ref.watch(networkServiceGuidProvider);
  final value = guid.isLoading || guid.hasError ? null : guid.valueOrNull;
  if (value == null) return null;
  final key = sha256.convert(utf8.encode(jsonEncode([account, value])));
  return (account: account, key: key.toString());
});

// 不序列化 NetworkAccount：它还包含上网密码、证件号和设备标识。
typedef _Usage = ({double mb, int? start, int? end});
typedef _SavedUsage = ({_Usage value, DateTime savedAt});

final _store = CardSnapshotStore<_Usage>(
  boxName: 'networkUsageCardCache',
  version: 1,
  maxAge: _maxAge,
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

class _UsageSession {
  _UsageSession(String key) : disk = _store.read(key);

  final Future<_SavedUsage?> disk;
  _SavedUsage? latest;
}

final _usageSessionProvider = Provider.autoDispose
    .family<_UsageSession, _Identity>(
      (ref, identity) => _UsageSession(identity.key),
    );

final _cachedUsageProvider = FutureProvider.autoDispose
    .family<_SavedUsage?, _Identity>(
      (ref, identity) => ref.watch(_usageSessionProvider(identity)).disk,
    );

final _refreshProvider = FutureProvider.autoDispose
    .family<NetworkUsageCardState, _Identity>((ref, identity) async {
      final session = ref.watch(_usageSessionProvider(identity));
      final remote = ref.watch(networkAccountProvider.future);
      var active = true;
      ref.onDispose(() => active = false);

      final account = await remote;
      if (account.userName.trim() != identity.account ||
          !account.useFlow.isFinite ||
          account.useFlow < 0) {
        throw StateError('网络服务概览与当前查询不匹配');
      }
      final usage = (
        mb: account.useFlow,
        start: account.startAt?.millisecondsSinceEpoch,
        end: account.expireAt?.millisecondsSinceEpoch,
      );
      final previous = session.latest ?? await session.disk;
      final now = DateTime.now();
      final snapshot = (value: usage, savedAt: now);
      if (active && ref.read(_identityProvider) == identity) {
        session.latest = snapshot;
        await _store.write(identity.key, usage, now);
      }
      return NetworkUsageCardState._(
        snapshot: snapshot,
        change: _change(
          previous != null && _isRecent(previous.savedAt, now)
              ? previous.value
              : null,
          usage,
        ),
        planName: account.planName,
        useTime: account.useTime,
      );
    });

enum NetworkUsageChangeKind { increased, decreased, updated }

typedef NetworkUsageChange = ({NetworkUsageChangeKind kind, String text});

NetworkUsageChange? _change(_Usage? before, _Usage after) {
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

bool _isRecent(DateTime savedAt, DateTime now) {
  final age = now.difference(savedAt);
  return !age.isNegative && age <= _maxAge;
}

bool _canDisplayCached(_SavedUsage saved) {
  final now = DateTime.now();
  if (!_isRecent(saved.savedAt, now)) return false;
  final end = saved.value.end;
  if (end == null) return true;
  // stopDate 的零点表示账期最后一天，不是该天一开始就截止。
  final lastDay = DateTime.fromMillisecondsSinceEpoch(end);
  return now.isBefore(DateTime(lastDay.year, lastDay.month, lastDay.day + 1));
}

final networkUsageCardStateProvider =
    Provider.autoDispose<NetworkUsageCardState>((ref) {
      final identity = ref.watch(_identityProvider);
      if (identity == null) return const NetworkUsageCardState.fixture();

      final fresh = ref.watch(_refreshProvider(identity));
      if (!fresh.isLoading && !fresh.hasError) return fresh.requireValue;

      final previous =
          ref.watch(_usageSessionProvider(identity)).latest ??
          ref.watch(_cachedUsageProvider(identity)).valueOrNull;
      return NetworkUsageCardState._(
        snapshot: previous != null && _canDisplayCached(previous)
            ? previous
            : null,
        loading: fresh.isLoading,
        failed: fresh.hasError && !fresh.isLoading,
      );
    });

class NetworkUsageCardState {
  NetworkUsageCardState._({
    _SavedUsage? snapshot,
    this.loading = false,
    this.failed = false,
    this.change,
    this.planName = '',
    this.useTime = 0,
  }) : useFlow = snapshot?.value.mb,
       fetchedAt = snapshot?.savedAt;

  /// Useful for isolated presentation fixtures; production uses [_].
  const NetworkUsageCardState.fixture({
    this.useFlow,
    this.fetchedAt,
    this.loading = false,
    this.failed = false,
    this.change,
    this.planName = '',
    this.useTime = 0,
  });

  final double? useFlow;
  final DateTime? fetchedAt;
  final bool loading;
  final bool failed;
  final NetworkUsageChange? change;
  final String planName;
  final int useTime;
}

/// 复用卡片或详情页已经启动的概览请求。
Future<void> refreshNetworkUsageCard(WidgetRef ref) async {
  final identity = ref.read(_identityProvider);
  if (identity == null) return;
  final overview = ref.read(networkAccountProvider);
  if (!overview.isLoading) invalidateIfLoaded(ref, networkAccountProvider);
  try {
    await ref.read(_refreshProvider(identity).future);
  } catch (_) {
    // 卡片负责展示更新失败，以及仍有效的缓存数据。
  }
}
