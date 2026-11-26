import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';

const _electricitySnapshotMaxAge = Duration(hours: 24);
typedef _ElectricityCardIdentity = ({String account, int roomId, String key});
typedef _ElectricitySnapshot = ({String roomNo, String balance, String unit});
typedef _SavedElectricity = ({_ElectricitySnapshot value, DateTime savedAt});

final _electricityCardIdentityProvider = Provider.autoDispose<
  _ElectricityCardIdentity?
>((ref) {
  final account = ref.watch(currentAccountProvider).trim();
  if (account.isEmpty) return null;
  final binding = ref.watch(dashboardElectricityBindingProvider(account));
  final record = binding.valueOrNull;
  if (record == null || record.roomId <= 0) return null;
  final key = sha256.convert(utf8.encode(jsonEncode([account, record.roomId])));
  return (account: account, roomId: record.roomId, key: key.toString());
});

final _electricitySnapshotStore = CardSnapshotStore<_ElectricitySnapshot>(
  boxName: 'electricityBalanceCardCache',
  version: 1,
  maxAge: _electricitySnapshotMaxAge,
  encode: (value) => {
    'roomNo': value.roomNo,
    'balance': value.balance,
    'unit': value.unit,
  },
  decode: (json) {
    final roomNo = json['roomNo'];
    final balance = json['balance'];
    final unit = json['unit'];
    if (roomNo is! String || balance is! String || unit is! String) return null;
    if (double.tryParse(balance) == null) return null;
    return (roomNo: roomNo, balance: balance, unit: unit);
  },
);

class _ElectricitySession {
  _ElectricitySession(String key) : disk = _electricitySnapshotStore.read(key);

  final Future<_SavedElectricity?> disk;
  _SavedElectricity? latest;
}

final _electricitySessionProvider = Provider.autoDispose
    .family<_ElectricitySession, _ElectricityCardIdentity>(
      (ref, identity) => _ElectricitySession(identity.key),
    );

final _cachedElectricityProvider = FutureProvider.autoDispose
    .family<_SavedElectricity?, _ElectricityCardIdentity>(
      (ref, identity) => ref.watch(_electricitySessionProvider(identity)).disk,
    );

final _freshElectricityProvider = FutureProvider.autoDispose
    .family<ElectricityCardState, _ElectricityCardIdentity>((ref, identity) async {
      final session = ref.watch(_electricitySessionProvider(identity));
      final balance = await ref.watch(dashboardElectricityProvider.future);
      if (ref.read(currentAccountProvider).trim() != identity.account) {
        throw StateError('电费查询与当前账号不匹配');
      }
      if (balance == null) return const ElectricityCardState();
      final roomNo = balance.roomNo.trim();
      final value = (roomNo: roomNo, balance: balance.balance.trim(), unit: balance.unit.trim());
      if (double.tryParse(value.balance) == null || value.unit.isEmpty) {
        throw StateError('电费服务返回了无效余额');
      }
      final previous = session.latest ?? await session.disk;
      final now = DateTime.now();
      final saved = (value: value, savedAt: now);
      final matchesCurrentIdentity =
          ref.read(_electricityCardIdentityProvider) == identity;
      if (matchesCurrentIdentity) {
        session.latest = saved;
        unawaited(_electricitySnapshotStore.write(identity.key, value, now));
      }
      return ElectricityCardState(
        balance: value.balance,
        unit: value.unit,
        roomNo: value.roomNo,
        fetchedAt: now,
        balanceChangeText: _electricityChange(previous, value),
      );
    });

String? _electricityChange(_SavedElectricity? previous, _ElectricitySnapshot current) {
  if (previous == null || previous.value.unit != current.unit ||
      previous.value.roomNo != current.roomNo) {
    return null;
  }
  final before = double.tryParse(previous.value.balance);
  final after = double.tryParse(current.balance);
  if (before == null || after == null || before == after) return null;
  final delta = after - before;
  final amount = delta.abs().toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '较上次${delta > 0 ? '增加' : '减少'} $amount ${current.unit}';
}

final electricityCardStateProvider = Provider.autoDispose<ElectricityCardState>((ref) {
  final identity = ref.watch(_electricityCardIdentityProvider);
  if (identity == null) {
    final account = ref.watch(currentAccountProvider).trim();
    final binding = account.isEmpty
        ? null
        : ref.watch(dashboardElectricityBindingProvider(account));
    return ElectricityCardState(
      loading: account.isNotEmpty && (binding?.isLoading ?? false),
      error: binding?.error,
    );
  }

  final fresh = ref.watch(_freshElectricityProvider(identity));
  if (!fresh.isLoading && !fresh.hasError) return fresh.requireValue;
  final previousFresh = fresh.valueOrNull;
  if (previousFresh?.balance != null) {
    return ElectricityCardState(
      balance: previousFresh!.balance,
      unit: previousFresh.unit,
      roomNo: previousFresh.roomNo,
      fetchedAt: previousFresh.fetchedAt,
      balanceChangeText: previousFresh.balanceChangeText,
      loading: fresh.isLoading,
      failed: fresh.hasError && !fresh.isLoading,
      error: fresh.error,
    );
  }
  final previous = ref.watch(_electricitySessionProvider(identity)).latest ??
      ref.watch(_cachedElectricityProvider(identity)).valueOrNull;
  if (previous != null) {
    return ElectricityCardState(
      balance: previous.value.balance,
      unit: previous.value.unit,
      roomNo: previous.value.roomNo,
      fetchedAt: previous.savedAt,
      loading: fresh.isLoading,
      failed: fresh.hasError && !fresh.isLoading,
    );
  }
  return ElectricityCardState(
    loading: fresh.isLoading,
    error: fresh.error,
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

Future<void> refreshElectricityCard(WidgetRef ref) async {
  final identity = ref.read(_electricityCardIdentityProvider);
  if (identity == null) return;
  if (!ref.read(dashboardElectricityProvider).isLoading) {
    invalidateIfLoaded(ref, dashboardElectricityProvider);
  }
  try {
    await ref.read(_freshElectricityProvider(identity).future);
  } catch (_) {
    // The card shows the failure alongside its last valid snapshot.
  }
}
