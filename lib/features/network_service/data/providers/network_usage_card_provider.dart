import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/cached_remote_card.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/network_service/data/network_usage_snapshot.dart'
    show networkUsageSnapshotKey, networkUsageSnapshotStore;
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_usage_snapshot.dart';

export 'package:smarter_jxufe/features/network_service/domain/network_usage_snapshot.dart'
    show NetworkUsageChange, NetworkUsageChangeKind;

typedef _Identity = ({String account, String key});

final _identityProvider = Provider<_Identity?>((ref) {
  final account = ref.watch(currentAccountProvider).trim();
  if (account.isEmpty) return null;
  final guid = ref.watch(networkServiceGuidProvider);
  final value = guid.isLoading || guid.hasError ? null : guid.valueOrNull;
  if (value == null) return null;
  return (account: account, key: networkUsageSnapshotKey(account, value));
});

final _usageCard = CachedRemoteCard<_Identity, NetworkAccount, NetworkUsageSnapshot>(
  identity: _identityProvider,
  keyOf: (identity) => identity.key,
  source: networkAccountProvider,
  store: networkUsageSnapshotStore,
  project: (identity, account) => projectNetworkUsage(identity.account, account) ??
      (throw StateError('网络服务概览与当前查询不匹配')),
  canDisplayCached: canDisplayNetworkUsageSnapshot,
);

final networkUsageCardStateProvider =
    Provider.autoDispose<NetworkUsageCardState>((ref) {
      final state = ref.watch(_usageCard.provider);
      if (state == null) return const NetworkUsageCardState.fixture();
      final usage = state.value;
      return NetworkUsageCardState._(
        useFlow: usage?.mb,
        fetchedAt: state.savedAt,
        loading: state.loading,
        failed: state.failed,
        change: usage == null
            ? null
            : networkUsageChange(state.previous, usage),
        planName: state.fresh?.planName ?? '',
        useTime: state.fresh?.useTime ?? 0,
      );
    });

class NetworkUsageCardState {
  /// Useful for isolated presentation fixtures; production uses [_].
  const NetworkUsageCardState.fixture({
    double? useFlow,
    DateTime? fetchedAt,
    bool loading = false,
    bool failed = false,
    NetworkUsageChange? change,
    String planName = '',
    int useTime = 0,
  }) : this._(
    useFlow: useFlow,
    fetchedAt: fetchedAt,
    loading: loading,
    failed: failed,
    change: change,
    planName: planName,
    useTime: useTime,
  );

  const NetworkUsageCardState._({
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
Future<void> refreshNetworkUsageCard(WidgetRef ref) => _usageCard.refresh(ref);
