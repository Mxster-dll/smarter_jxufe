import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/core/network/device_profile_repository_provider.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_recharge_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

const String netFeeSummaryCacheBoxName = 'netFeeSummaryCache';

String _snapshotKey(String account, String? guid) {
  final identity = guid == null
      ? 'portal'
      : 'live:${sha256.convert(utf8.encode(guid))}';
  return sha256.convert(utf8.encode('${account.trim()}|$identity')).toString();
}

/// Cache snapshots are separated by account and source identity. The GUID is
/// hashed so the local box key does not retain the platform credential.
class NetFeeSummaryCache {
  const NetFeeSummaryCache();

  static final _store = CardSnapshotStore<NetFeeSummary>(
    boxName: netFeeSummaryCacheBoxName,
    version: 1,
    maxAge: const Duration(hours: 24),
    encode: (summary) => summary.toJson(),
    decode: (json) {
      final summary = NetFeeSummary.fromJson(json);
      return _isUsable(summary) ? summary : null;
    },
  );

  static bool _isUsable(NetFeeSummary summary) =>
      summary.balance?.isFinite == true && summary.source != NetFeeSource.none;

  Future<NetFeeSummary?> read(String account, String? guid) async {
    if (account.trim().isEmpty) return null;
    final key = _snapshotKey(account, guid);
    final snapshot = await _store.read(key);
    return snapshot?.value.copyWith(fetchedAt: snapshot.savedAt, snapshotKey: key);
  }

  Future<void> write(String account, String? guid, NetFeeSummary summary) async {
    if (account.trim().isEmpty || !_isUsable(summary)) return;
    await _store.write(
      _snapshotKey(account, guid),
      summary,
      summary.fetchedAt ?? DateTime.now(),
    );
  }
}

final netFeeSummaryCacheProvider = Provider<NetFeeSummaryCache>(
  (ref) => const NetFeeSummaryCache(),
);

/// During GUID reload the identity is intentionally unknown, not the old GUID.
final netFeeSnapshotKeyProvider = Provider<String?>((ref) {
  final account = ref.watch(currentAccountProvider);
  final guid = ref.watch(platformGuidProvider);
  if (account.trim().isEmpty || guid.isLoading || !guid.hasValue) return null;
  return _snapshotKey(account, guid.requireValue);
});

/// Local snapshot for the current account and source configuration.
final netFeeCachedSummaryProvider = FutureProvider.autoDispose<NetFeeSummary?>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.trim().isEmpty) return null;
  final cache = ref.watch(netFeeSummaryCacheProvider);
  final guid = await ref.watch(platformGuidProvider.future);
  return cache.read(account, guid);
});

/// 网费计费域专用 Dio（智慧江财平台，与电费/校历同源反代）。
///
/// 服务器按来源放行：必须携带 servicewechat 页面 Referer 与浏览器 UA；
/// checkAppAuth 走管理域绝对 URL（https://wxcourse.jxufe.edu.cn），
/// 业务接口走本 base（https://wxcourse.jxufe.cn）。
final netFeeDioProvider = Provider<Dio>((ref) {
  final deviceProfileRepo = ref.watch(deviceProfileRepositoryProvider);
  return createAppDio(
    baseUrl: 'https://wxcourse.jxufe.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfileRepo.userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
    },
  );
});

/// 网费远程数据源。
final netFeeRemoteDataSourceProvider = Provider<NetFeeRemoteDataSource>(
  (ref) => NetFeeRemoteDataSource(ref.watch(netFeeDioProvider)),
);

/// 网费双源汇总（用户拍板：双源兜底）。
///
/// - 已配置 GUID → 小程序实时计费源（余额 + 近一年充值记录）；
///   实时源拉取失败自动回退门户概览，并携带 [NetFeeSummary.liveError]。
/// - 未配置 GUID → 门户个人数据中心概览源（仅余额，人事表口径非实时）。
final netFeeSummaryProvider = FutureProvider<NetFeeSummary>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const NetFeeApiException('请先登录后再查看校园网');
  }
  var active = true;
  ref.onDispose(() => active = false);
  ref.watch(platformGuidProvider);
  final cache = ref.watch(netFeeSummaryCacheProvider);
  final guid = await ref.watch(platformGuidProvider.future);
  final key = _snapshotKey(account, guid);
  // Read the diff baseline in parallel with the remote request.
  final cachedFuture = cache.read(account, guid);
  Future<NetFeeSummary> finish(NetFeeSummary result) async {
    final cached = await cachedFuture;
    final tagged = result.copyWith(snapshotKey: key);
    if (!active) return tagged;
    return _finishNetFeeRefresh(cache, account, guid, cached, tagged);
  }
  if (guid == null) {
    if (!active) throw const NetFeeApiException('网费查询已切换');
    final result = await _fetchPortal(ref, account, hasGuid: false);
    return finish(result);
  }
  if (!active) throw const NetFeeApiException('网费查询已切换');
  final dataSource = ref.read(netFeeRemoteDataSourceProvider);
  try {
    final enc = await dataSource.fetchEncUserId(guid);
    final accountInfo = await dataSource.fetchBalance(enc);
    final records = await dataSource.fetchRecords(enc);
    if (!active) throw const NetFeeApiException('网费查询已切换');
    final result = NetFeeSummary(
      source: NetFeeSource.wxLive,
      hasGuid: true,
      balance: accountInfo.balance,
      username: accountInfo.username.isEmpty ? account : accountInfo.username,
      records: records,
    );
    return finish(result);
  } catch (e) {
    if (!active) rethrow;
    // 如果已经展示实时口径，失败时保留它和充值记录，不把门户口径冒充成更新。
    final cached = await cachedFuture;
    if (cached?.source == NetFeeSource.wxLive && cached != null) {
      return cached.copyWith(
        refreshError: '实时计费源暂时无法获取',
        isCached: true,
      );
    }
    if (!active) rethrow;
    final portal = await _fetchPortal(ref, account, hasGuid: true, liveError: '$e');
    if (!active) rethrow;
    return finish(portal);
  }
});

Future<NetFeeSummary> _finishNetFeeRefresh(
  NetFeeSummaryCache cache,
  String account,
  String? guid,
  NetFeeSummary? cached,
  NetFeeSummary result,
) async {
  final balance = result.balance;
  if (balance == null || !balance.isFinite || result.source == NetFeeSource.none) {
    if (cached != null) {
      return cached.copyWith(
        refreshError: '暂时无法获取最新余额',
        clearBalanceChange: true,
        isCached: true,
      );
    }
    return result;
  }
  final baseline = cached?.source == result.source ? cached : null;
  final oldBalance = baseline?.balance;
  // 比较分而不是 double 差，避免显示浮点误差或无可见变化的 ±0 元。
  final change = oldBalance == null
      ? 0
      : (balance * 100).round() - (oldBalance * 100).round();
  final fresh = result.copyWith(
    fetchedAt: DateTime.now(),
    balanceChange: change == 0 ? null : change / 100,
    recordsChanged: baseline != null && !_sameRecords(baseline.records, result.records),
  );
  await cache.write(account, guid, fresh);
  return fresh;
}

bool _sameRecords(List<NetFeeRecord> before, List<NetFeeRecord> after) {
  if (before.length != after.length) return false;
  for (var index = 0; index < before.length; index++) {
    final a = before[index];
    final b = after[index];
    if (a.payId != b.payId || a.payMoney != b.payMoney || a.paidAt != b.paidAt ||
        a.feeType != b.feeType || a.businessType != b.businessType) {
      return false;
    }
  }
  return true;
}

/// 校方收银台专用 Dio（`self.jxufe.cn`）。
///
/// ⚠ **不能复用 [netFeeDioProvider]**：那是 wxcourse 小程序平台（baseUrl 与
/// servicewechat Referer），而收银台的 Referer 必须是它**自己页面**的地址 ——
/// 缺了直接 `403 Illegal Referer`（真机踩过）。UA 仍取同一份设备档案。
final netFeeWebPayDioProvider = Provider<Dio>((ref) {
  final deviceProfileRepo = ref.watch(deviceProfileRepositoryProvider);
  return createAppDio(
    baseUrl: kNetFeeWebPayOrigin,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfileRepo.userAgent,
    headers: {'Accept': 'text/html,application/json,*/*'},
  );
});

/// 校方收银台数据源（下单 / 二维码 / 轮询）。
///
/// **非 autoDispose**：一次充值里「下单 → 取二维码 → 轮询订单」要共用同一份会话
/// （`JSESSIONID` 绑着订单），中途重建就查不到自己那笔单了。
final netFeeRechargeRemoteDataSourceProvider =
    Provider<NetFeeRechargeRemoteDataSource>(
      (ref) =>
          NetFeeRechargeRemoteDataSource(ref.watch(netFeeWebPayDioProvider)),
    );

/// 门户个人数据中心源兜底拉取。
Future<NetFeeSummary> _fetchPortal(
  Ref ref,
  String account, {
  required bool hasGuid,
  String? liveError,
}) async {
  double? balance;
  try {
    final repository = await ref.read(dataCenterRepositoryProvider.future);
    balance = await repository.fetchNetworkBalanceOnly(account);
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
