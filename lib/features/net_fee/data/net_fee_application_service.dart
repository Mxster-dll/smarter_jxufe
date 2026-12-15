/// Shared application-level net-fee use cases used by both GUI and CLI.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_exception.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';

/// Submit exactly once, after checking the beneficiary against the same credential
/// the charge uses. A portal fallback or a cached balance cannot prove ownership.
Future<String?> submitNetFeeCampusCardRecharge({
  required NetFeeRemoteDataSource remote,
  required NetFeeRechargeRequest request,
  required String selectedAccount,
  required String? guid,
  void Function()? beforeSubmit,
  void Function(WfczIdentity)? onVerifiedIdentity,
}) async {
  final account = selectedAccount.trim();
  if (account.isEmpty || request.account != account) {
    throw const NetFeeCampusCardAccountException();
  }
  final amountError = netFeeRechargeAmountError(request.amount.toString());
  if (request.kind != NetFeeChargeKind.campusCard || amountError != null) {
    throw NetFeeRechargeInputException(amountError ?? '请选择校园卡支付。');
  }
  if (guid == null || guid.trim().isEmpty) {
    throw const NetFeeCampusCardUnavailableException('未配置平台标识（GUID），无法使用校园卡支付。');
  }
  final identity = await remote.fetchWfczIdentity(guid);
  if (identity.openId.trim().isEmpty) {
    throw const NetFeeCampusCardUnavailableException('校方未返回可用的校园卡支付凭据。');
  }
  final beneficiary = await remote.fetchBalance(identity.enc);
  if (beneficiary.username.trim() != account) {
    throw const NetFeeCampusCardAccountException();
  }
  final channel = (await remote.fetchChargeTypes())
      .where((type) => type.kind == NetFeeChargeKind.campusCard)
      .toList();
  if (channel.length != 1) {
    throw const NetFeeCampusCardUnavailableException('校方未提供唯一可用的校园卡支付渠道。');
  }
  onVerifiedIdentity?.call(identity);
  return remote.payByCampusCard(
    identity: identity,
    amount: request.amount,
    payUrl: channel.single.url,
    beforeSubmit: beforeSubmit,
  );
}

const String netFeeSummaryCacheBoxName = 'netFeeSummaryCache';

String netFeeSummarySnapshotKey(String account, String? guid) {
  final identity = guid == null
      ? 'portal'
      : 'live:${sha256.convert(utf8.encode(guid))}';
  return sha256.convert(utf8.encode('${account.trim()}|$identity')).toString();
}

/// Cache snapshots are separated by account and source identity. GUIDs are
/// hashed so local box keys do not retain platform credentials.
class NetFeeSummaryCache {
  const NetFeeSummaryCache();

  static final _store = CardSnapshotStore<NetFeeSummary>(
    boxName: netFeeSummaryCacheBoxName,
    version: 1,
    maxAge: const Duration(hours: 24),
    encode: (summary) => summary.toJson(),
    decode: (json) {
      final summary = NetFeeSummary.fromJson(json);
      return summary.balance?.isFinite == true && summary.source != NetFeeSource.none
          ? summary
          : null;
    },
  );

  Future<NetFeeSummary?> read(String account, String? guid) async {
    if (account.trim().isEmpty) return null;
    final key = netFeeSummarySnapshotKey(account, guid);
    final snapshot = await _store.read(key);
    return snapshot?.value.copyWith(fetchedAt: snapshot.savedAt, snapshotKey: key);
  }

  Future<void> write(String account, String? guid, NetFeeSummary summary) async {
    if (account.trim().isEmpty ||
        summary.balance?.isFinite != true ||
        summary.source == NetFeeSource.none) {
      return;
    }
    await _store.write(
      netFeeSummarySnapshotKey(account, guid),
      summary,
      summary.fetchedAt ?? DateTime.now(),
    );
  }
}

/// Network-independent callbacks make the cache-only use case structurally
/// unable to trigger HTTP requests.
class NetFeeApplicationService {
  NetFeeApplicationService({
    required NetFeeRemoteDataSource remote,
    required Future<double?> Function(String account) fetchPortalBalance,
    this.cache = const NetFeeSummaryCache(),
  }) : _remote = remote,
       _fetchPortalBalance = fetchPortalBalance;

  final NetFeeRemoteDataSource _remote;
  final Future<double?> Function(String account) _fetchPortalBalance;
  final NetFeeSummaryCache cache;

  Future<NetFeeSummary?> readCached(String account, String? guid) =>
      cache.read(account, guid);

  /// Refreshes live balance/history, falling back to the portal on failure.
  Future<NetFeeSummary> refresh(
    String account,
    String? guid, {
    String? verifiedEnc,
    void Function()? ensureActive,
  }) async {
    if (account.trim().isEmpty) {
      throw const NetFeeApiException('请先登录后再查看校园网');
    }
    final key = netFeeSummarySnapshotKey(account, guid);
    final cachedFuture = cache.read(account, guid);
    bool belongsToOwner(NetFeeRecord record) {
      final owner = record.account.trim();
      return owner.isEmpty || owner == account || owner == verifiedEnc;
    }
    NetFeeSummary result;
    if (guid == null || guid.trim().isEmpty) {
      result = await _fetchPortal(account, hasGuid: false);
    } else {
      try {
        final enc = verifiedEnc ?? await _remote.fetchEncUserId(guid);
        ensureActive?.call();
        final balance = await _remote.fetchBalance(enc);
        final billingUsername = balance.username.trim();
        if (verifiedEnc != null && billingUsername != account) {
          throw const NetFeeCampusCardAccountException();
        }
        ensureActive?.call();
        final records = await _remote.fetchRecords(enc);
        if (verifiedEnc != null && !records.every(belongsToOwner)) {
          throw const NetFeeCampusCardAccountException();
        }
        result = NetFeeSummary(
          source: NetFeeSource.wxLive,
          hasGuid: true,
          balance: balance.balance,
          username: balance.username.isEmpty ? account : balance.username,
          billingUsername: billingUsername.isEmpty ? null : billingUsername,
          records: records,
        );
      } catch (error) {
        if (verifiedEnc != null && error is NetFeeCampusCardAccountException) {
          rethrow;
        }
        final cached = await cachedFuture;
        if (verifiedEnc != null) {
          if (cached != null &&
              cached.source == NetFeeSource.wxLive &&
              cached.billingUsername == account &&
              cached.records.every(belongsToOwner)) {
            return cached.copyWith(refreshError: '实时计费源暂时无法获取', isCached: true);
          }
          rethrow;
        }
        if (cached?.source == NetFeeSource.wxLive) {
          return cached!.copyWith(refreshError: '实时计费源暂时无法获取', isCached: true);
        }
        result = await _fetchPortal(account, hasGuid: true, liveError: '$error');
      }
    }
    final cached = await cachedFuture;
    final tagged = result.copyWith(snapshotKey: key);
    final balance = tagged.balance;
    if (balance == null || !balance.isFinite || tagged.source == NetFeeSource.none) {
      if (cached != null) {
        return cached.copyWith(
          refreshError: '暂时无法获取最新余额',
          clearBalanceChange: true,
          isCached: true,
        );
      }
      return tagged;
    }
    final baseline = cached?.source == tagged.source ? cached : null;
    final oldBalance = baseline?.balance;
    final change = oldBalance == null
        ? 0
        : (balance * 100).round() - (oldBalance * 100).round();
    final fresh = tagged.copyWith(
      fetchedAt: DateTime.now(),
      balanceChange: change == 0 ? null : change / 100,
      recordsChanged: baseline != null && !_sameRecords(baseline.records, tagged.records),
    );
    await cache.write(account, guid, fresh);
    return fresh;
  }

  Future<NetFeeSummary> _fetchPortal(
    String account, {
    required bool hasGuid,
    String? liveError,
  }) async {
    double? balance;
    try {
      balance = await _fetchPortalBalance(account);
    } catch (_) {
      balance = null;
    }
    return NetFeeSummary(
      source: balance != null ? NetFeeSource.portal : NetFeeSource.none,
      hasGuid: hasGuid,
      balance: balance,
      username: account,
      liveError: liveError,
    );
  }
}

bool _sameRecords(List<NetFeeRecord> before, List<NetFeeRecord> after) {
  if (before.length != after.length) return false;
  for (var i = 0; i < before.length; i++) {
    final a = before[i];
    final b = after[i];
    if (a.payId != b.payId ||
        a.payMoney != b.payMoney ||
        a.paidAt != b.paidAt ||
        a.feeType != b.feeType ||
        a.businessType != b.businessType) {
      return false;
    }
  }
  return true;
}
