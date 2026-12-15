import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_exception.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

export 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart'
    show NetFeeSummaryCache, netFeeSummaryCacheBoxName;

final netFeeSummaryCacheProvider = Provider<NetFeeSummaryCache>(
  (ref) => const NetFeeSummaryCache(),
);

/// During GUID reload the identity is intentionally unknown, not the old GUID.
final netFeeSnapshotKeyProvider = Provider<String?>((ref) {
  final account = ref.watch(currentAccountProvider);
  final guid = ref.watch(platformGuidProvider);
  if (account.trim().isEmpty || guid.isLoading || !guid.hasValue) return null;
  return netFeeSummarySnapshotKey(account, guid.requireValue);
});

/// Local snapshot for the current account and source configuration.
final netFeeCachedSummaryProvider = FutureProvider.autoDispose<NetFeeSummary?>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.trim().isEmpty) return null;
  final guid = await ref.watch(platformGuidProvider.future);
  final service = AppKernel.instance.netFeeApplicationService(
    remote: ref.watch(netFeeRemoteDataSourceProvider),
    cache: ref.watch(netFeeSummaryCacheProvider),
  );
  return AppKernel.instance.cachedNetFeeSummary(account, guid, service: service);
});

/// 网费调用方兼容出口；平台级 HTTP 配置由 core/network 统一提供。
final netFeeDioProvider = Provider<Dio>(
  (ref) => ref.watch(wxcourseDioProvider),
);

/// 网费远程数据源。
final netFeeRemoteDataSourceProvider = Provider<NetFeeRemoteDataSource>(
  (ref) => AppKernel.instance.netFeeRemoteDataSource,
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
  ref.watch(platformGuidProvider);
  final guid = await ref.watch(platformGuidProvider.future);
  final service = AppKernel.instance.netFeeApplicationService(
    remote: ref.watch(netFeeRemoteDataSourceProvider),
    cache: ref.watch(netFeeSummaryCacheProvider),
  );
  return AppKernel.instance.refreshNetFeeSummary(account, guid, service: service);
});

/// 校方收银台专用 Dio（`self.jxufe.cn`）。
///
/// ⚠ **不能复用 [netFeeDioProvider]**：那是 wxcourse 小程序平台（baseUrl 与
/// servicewechat Referer），而收银台的 Referer 必须是它**自己页面**的地址 ——
/// 缺了直接 `403 Illegal Referer`（真机踩过）。UA 仍取同一份设备档案。
final netFeeWebPayDioProvider = Provider<Dio>(
  (ref) => AppKernel.instance.netFeeWebPayDio,
);

/// 每个收银台页面留住自己的一份下单会话，不和其他页面共享订单状态。
final netFeeCheckoutFactoryProvider = Provider<NetFeeCheckout Function()>((ref) {
  final dio = ref.watch(netFeeWebPayDioProvider);
  return () => AppKernel.instance.netFeeCheckout(dio: dio);
});
