/// 图书馆订阅词云同步 · GUI 生命周期与控制器。服务装配由 AppKernel 统一负责。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/storage/local_data_revision.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_dirty_watch.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_controller.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 控制器（界面唯一入口）。
///
/// 在这里装配「本机有改动」监听：白名单 box（6 个偏好 + 账号级分数估计）一旦被写
/// → 控制器开 60s 防抖窗口 → 到点自动上传（Q12）。监听失败只降级成「没有防抖」
/// （回前台对账那条路仍在），绝不阻塞界面。
///
/// 另外装配「恢复之后叫醒页面」：偏好 store 自己订阅了 box（`BoxReloadWatcher`），
/// 写盘即跟上；而分数估计 / 综测这类**把数据读进自己 State** 的页面不会自己知道，
/// 靠这个版本号让它们重读（用户 2026-09-17 报「恢复后设置不会变」的同源问题）。
final libspSyncControllerProvider = ChangeNotifierProvider<LibspSyncController>(
  (ref) {
    final controller = LibspSyncController(
      service: (account) => AppKernel.instance.libspSyncService(account: account),
      prefs: ref.read(libspSyncPrefsProvider.notifier),
      gate: ref.watch(libspSyncGateProvider),
      account: () => ref.read(currentAccountProvider),
      onRestored: () => ref.read(localDataRevisionProvider.notifier).bump(),
    );
    final watcher = LibspDirtyWatcher(
      account: ref.read(currentAccountProvider),
      onDirty: controller.markDirty,
    );
    controller.dirtyWatcher = watcher;
    unawaited(watcher.start());
    ref.onDispose(() => unawaited(watcher.dispose()));
    return controller;
  },
);

final _libspLocalRevisionProvider = StreamProvider.autoDispose.family<int, String>(
  (ref, account) {
    final events = StreamController<int>();
    var revision = 0;
    void changed() {
      if (!events.isClosed) events.add(++revision);
    }
    final watcher = LibspDirtyWatcher(
      account: account,
      onDirty: changed,
      comparisonOnly: true,
    );
    unawaited(watcher.start().then((_) => changed()));
    ref.onDispose(() {
      unawaited(watcher.dispose());
      unawaited(events.close());
    });
    return events.stream;
  },
);

final libspLocalChangesProvider = FutureProvider.autoDispose.family<LibspLocalChanges, String>(
  (ref, account) {
    if (account.isEmpty) return LibspLocalChanges.unknown;
    ref.watch(_libspLocalRevisionProvider(account));
    ref.watch(libspSyncPrefsProvider);
    return AppKernel.instance.libspLocalChanges(account: account);
  },
);
