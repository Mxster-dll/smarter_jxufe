/// AA 算账 providers：账号隔离的本地存储 + 一次读全（成员 / 开销 / 结算）。
///
/// AA 是**纯本地**数据（没有教务接口），所以没有缓存型 `FutureProvider` 需要挂
/// `PageAutoRefresher`：页面只 watch [aaDataProvider]，任何写入之后
/// `ref.invalidate(aaDataProvider)` 即全页刷新。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/aa/data/aa_application.dart';
import 'package:smarter_jxufe/features/aa/data/aa_directory_application.dart';
import 'package:smarter_jxufe/features/aa/data/aa_store.dart';
import 'package:smarter_jxufe/features/aa/domain/aa_settlement.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final aaStoreProvider = FutureProvider<AaStore>(
  (ref) async => (await ref.watch(aaApplicationProvider.future)).store,
);

final aaApplicationProvider = FutureProvider<AaApplication>(
  (ref) => AppKernel.instance.aaApplication(ref.watch(currentAccountProvider)),
);

final aaDirectoryApplicationProvider = FutureProvider<AaDirectoryApplication>((
  ref,
) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.aaDirectoryApplication(
    account,
    loadPeers: (owner, dimension) =>
        ref.read(dzjAccountPeersProvider((owner, dimension)).future),
  );
});

/// 页面唯一的数据源：成员 + 开销 + **结算结果**（结算在领域层算，界面层不重算）。
final aaDataProvider = FutureProvider<AaData>((ref) async {
  final application = await ref.watch(aaApplicationProvider.future);
  return application.readLedger();
});
