import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/cached_remote_card.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_balance_application_service.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';

typedef _ElectricityCardIdentity = ({String account, int roomId, String key});
typedef _ElectricitySnapshot = ElectricityBalanceSnapshot;

final _electricityCardIdentityProvider = Provider.autoDispose<
  _ElectricityCardIdentity?
>((ref) {
  final account = ref.watch(currentAccountProvider).trim();
  if (account.isEmpty) return null;
  final binding = ref.watch(dashboardElectricityBindingProvider(account));
  final record = binding.isLoading || binding.hasError ? null : binding.valueOrNull;
  if (record == null || record.roomId <= 0) return null;
  final key = electricityBalanceSnapshotKey(account, record.roomId);
  return (account: account, roomId: record.roomId, key: key);
});

final _electricitySnapshotStore =
    const ElectricityBalanceApplicationService().store;

final _electricityCard = CachedRemoteCard<
  _ElectricityCardIdentity, ElectricityBalance?, _ElectricitySnapshot
>(
  identity: _electricityCardIdentityProvider,
  keyOf: (identity) => identity.key,
  source: dashboardElectricityProvider,
  store: _electricitySnapshotStore,
  project: (_, balance) => balance == null ? null : projectElectricityBalance(balance),
);

final electricityCardStateProvider = Provider.autoDispose<ElectricityCardState>((ref) {
  final state = ref.watch(_electricityCard.provider);
  if (state == null) {
    final account = ref.watch(currentAccountProvider).trim();
    final binding = account.isEmpty
        ? null
        : ref.watch(dashboardElectricityBindingProvider(account));
    return ElectricityCardState(
      loading: account.isNotEmpty && (binding?.isLoading ?? false),
      error: binding?.error,
    );
  }

  final value = state.value;
  return ElectricityCardState(
    balance: value?.balance,
    unit: value?.unit ?? '',
    roomNo: value?.roomNo ?? '',
    fetchedAt: state.savedAt,
    balanceChangeText: value == null ? null : electricityBalanceChangeText(
      electricityBalanceChange(state.previous, value), value.unit,
    ),
    loading: state.loading,
    failed: state.failed && value != null,
    error: state.error,
  );
});

class ElectricityCardState {
  const ElectricityCardState({
    this.balance,
    this.unit = '',
    this.roomNo = '',
    this.fetchedAt,
    this.balanceChangeText,
    this.loading = false,
    this.failed = false,
    this.error,
  });

  final String? balance;
  final String unit;
  final String roomNo;
  final DateTime? fetchedAt;
  final String? balanceChangeText;
  final bool loading;
  final bool failed;
  final Object? error;

  String? get statusText {
    if (loading && balance != null) return '正在更新…';
    if (failed && balance != null) return '更新失败，当前显示缓存电量';
    if (balanceChangeText != null) return balanceChangeText;
    final time = fetchedAt?.toLocal();
    if (time == null) return null;
    final clock = [time.hour, time.minute, time.second]
        .map((part) => part.toString().padLeft(2, '0')).join(':');
    return '更新于 $clock';
  }
}

Future<void> refreshElectricityCard(WidgetRef ref) => _electricityCard.refresh(ref);
