import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';

/// 首页和详情共用同一份快照身份校验、显示状态和更新反馈。
final netFeeCardStateProvider = Provider.autoDispose<NetFeeCardState>((ref) {
  final remote = ref.watch(netFeeSummaryProvider);
  final key = ref.watch(netFeeSnapshotKeyProvider);
  final current = remote.valueOrNull;

  if (!remote.isLoading) {
    if (remote.hasError) return NetFeeCardState(error: remote.error);
    if (current?.snapshotKey == null || current?.snapshotKey == key) {
      return NetFeeCardState(summary: current);
    }
    // GUID 正在切换，但依赖它的远端请求还没有重建。
    return const NetFeeCardState(loading: true);
  }

  if (current?.balance != null &&
      (current!.snapshotKey == null
          ? remote.isRefreshing
          : current.snapshotKey == key)) {
    return NetFeeCardState(summary: current, loading: true);
  }

  final cached = key == null
      ? null
      : ref.watch(netFeeCachedSummaryProvider).valueOrNull;
  return NetFeeCardState(
    summary: cached?.snapshotKey == key ? cached : null,
    loading: true,
  );
});

class NetFeeCardState {
  const NetFeeCardState({this.summary, this.loading = false, this.error});

  final NetFeeSummary? summary;
  final bool loading;
  final Object? error;

  double? get balanceChange => loading ? null : summary?.balanceChange;

  String? get balanceChangeText {
    final change = balanceChange;
    if (change == null) return null;
    final direction = change > 0 ? '增加' : '减少';
    return '较上次$direction ${fmtYuan(change.abs())} 元';
  }

  String? get failureText => !loading && summary?.isCached == true
      ? '更新失败，当前显示缓存余额'
      : null;

  String? get updatedAtText {
    final time = summary?.fetchedAt?.toLocal();
    if (time == null) return null;
    final clock = [time.hour, time.minute, time.second]
        .map((part) => part.toString().padLeft(2, '0'))
        .join(':');
    return '更新于 $clock';
  }
}

/// 两个入口同时请求更新时复用正在进行的请求。
Future<void> refreshNetFeeCard(WidgetRef ref) async {
  if (!ref.read(netFeeSummaryProvider).isLoading) {
    invalidateIfLoaded(ref, netFeeSummaryProvider);
  }
  try {
    await ref.read(netFeeSummaryProvider.future);
  } catch (_) {
    // 卡片已有错误区，手势与生命周期回调无需再报告一次。
  }
}
