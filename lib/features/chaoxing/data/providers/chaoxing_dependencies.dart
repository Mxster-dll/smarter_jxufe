/// 学习通 · providers（唯一装配点）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_gate.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 快照缓存（**按账号隔离**：box 名 `chaoxing_<账号>`）。
final chaoxingStoreProvider = FutureProvider<ChaoxingStore>(
  (ref) => AppKernel.instance.chaoxingStore(ref.watch(currentAccountProvider)),
);

/// 仓库（会话 + 并发扫描 + 缓存）。
///
/// `currentTermCode` = **当下学期**的学期码（`261`），由校历口径的
/// `currentSchoolTerm()` 推出 —— 仓库据此**只扫当下学期**（作业是唯一没有统一
/// 接口的数据，逐课 2 请求，全扫必然撞风控；见 `domain/chaoxing_scan.dart`）。
/// 拿不到学期时传空串 = 不筛（退回全课程轮转）。
final chaoxingRepositoryProvider = FutureProvider<ChaoxingRepository>((ref) async {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.chaoxingRepository(account: account);
});

/// 刷新闸门（**非 autoDispose**：1 分钟窗口必须跨越页面重建）。
final chaoxingRefreshGateProvider = Provider<ChaoxingRefreshGate>(
  (ref) {
    ref.watch(currentAccountProvider);
    return ChaoxingRefreshGate();
  },
);
