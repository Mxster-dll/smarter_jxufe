/// 学习通 · providers（唯一装配点）。
library;

import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_operation_queue.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_progress.dart';

import 'chaoxing_dependencies.dart';

/// 取数进度（`null` = 空闲）。
class ChaoxingProgressNotifier extends Notifier<ChaoxingProgress?> {
  @override
  ChaoxingProgress? build() {
    ref.watch(currentAccountProvider);
    return null;
  }

  /// 更新进度 / 置空。
  void set(ChaoxingProgress? progress) {
    if (progress == null) {
      state = null;
      return;
    }
    // 只有阶段或计数真的变了才发通知（34 门课 = 34 次，别让无关重建翻倍）。
    final old = state;
    if (old != null &&
        old.phase == progress.phase &&
        old.done == progress.done &&
        old.total == progress.total) {
      return;
    }
    state = progress;
  }
}

final chaoxingProgressProvider =
    NotifierProvider<ChaoxingProgressNotifier, ChaoxingProgress?>(
      ChaoxingProgressNotifier.new,
    );

/// 页面数据控制器：先给缓存，再由 [ChaoxingController.refresh] 更新。
class ChaoxingController extends AsyncNotifier<ChaoxingSnapshot> {
  @override
  Future<ChaoxingSnapshot> build() async {
    final account = ref.watch(currentAccountProvider);
    final generation = ++_generation;
    _account = account;
    _snapshot = null;
    _cacheMissing = false;
    _inFlight = null;
    _operations = ChaoxingOperationQueue();
    ref.onDispose(() => _generation++);
    final cacheRead = ref.watch(chaoxingRepositoryProvider.future)
        .then((repository) => repository.cached());
    _cacheRead = cacheRead;
    final cached = await cacheRead;
    if (_isCurrent(generation, account)) {
      _snapshot = cached;
      _cacheMissing = cached == null;
    }
    return cached ?? ChaoxingSnapshot.empty;
  }

  int _generation = 0;
  String _account = '';
  ChaoxingSnapshot? _snapshot;
  Future<ChaoxingSnapshot?>? _cacheRead;
  bool _cacheMissing = false;
  final _initialSyncAttempted = <String>{};

  /// Riverpod can retain the previous value during a dependency reload.
  /// Only expose snapshots published by the current controller generation.
  ChaoxingSnapshot? snapshotForAccount(String account) =>
      account == _account ? _snapshot : null;

  bool needsInitialHomeSync(String account) =>
      account.isNotEmpty && account == _account && _cacheMissing &&
      !_initialSyncAttempted.contains(account);

  /// 首页只为本次运行中首次遇到的无缓存账号发起一次自动同步。
  Future<void> syncHomeIfUncached(String account) async {
    if (!needsInitialHomeSync(account) ||
        !_isCurrent(_generation, account) ||
        !ref.read(chaoxingRefreshGateProvider).allowsAutoRefresh ||
        !_initialSyncAttempted.add(account)) {
      return;
    }
    await refresh();
  }

  bool _isCurrent(int generation, String account) =>
      generation == _generation && account == ref.read(currentAccountProvider);

  void _publish(ChaoxingSnapshot snapshot) {
    _snapshot = snapshot;
    _cacheMissing = false;
    state = AsyncData(snapshot);
  }

  Future<T> _run<T>(T cancelled, Future<T> Function(bool Function()) action) {
    final generation = _generation;
    final account = _account;
    bool current() => _isCurrent(generation, account);
    return _operations.run(() async => current() ? await action(current) : cancelled);
  }

  /// 正在进行的那一次取数（**单飞**：同一时刻只允许一次全扫）。
  Future<void>? _inFlight;
  var _operations = ChaoxingOperationQueue();

  /// 全量取数（课程 + 全部课程作业 + 通知）。
  ///
  /// 失败**不抛出**：落成 `AsyncError` 并保留上一份数据（`copyWithPrevious`），
  /// 界面据此显示「数据可能是旧的 + 一条错误提示」，而不是整页白掉。
  /// [force] = true 时忽略仓库的风控冷却（**手动下拉 / 点刷新**用）。
  ///
  /// ⚠ **单飞理由**（实测 2026-09-20）：页面侧有三条触发路径（首帧 `post-frame`
  /// 自动刷新、`RouteAware.didPopNext`、`_openChild().then`），闸门只在**取到新数据后**
  /// 才记账，所以「刚失败 / 刚进页面」时拦不住重复触发。两次全扫各自要打 ~40 个请求，
  /// 既双双撞进学习通风控，又会先后落盘两份残缺快照（实测两帧相差 280 ms：
  /// works=13 与 works=29），后写的那份盖掉前一份。已在飞的那次直接复用即可。
  Future<void> refresh({bool force = false}) {
    final running = _inFlight;
    if (running != null) return running;
    final future = _run<void>(null, (current) => _refreshOnce(current, force: force));
    _inFlight = future;
    void done() {
      if (identical(_inFlight, future)) _inFlight = null;
    }
    future.then<void>((_) => done(), onError: (Object _, StackTrace _) => done());
    return future;
  }

  Future<void> _refreshOnce(bool Function() current, {required bool force}) async {
    // ⚠ **previous 不能只看内存**：首帧自动刷新会在 `build()` 读完缓存**之前**触发，
    // 那时 `state` 还停在 loading、`valueOrNull` 是 null —— 仓库那套「只信扫成功、
    // 其余沿用 previous」的兜底会整条失效，本轮没扫到的课（分批轮转的窗口外 /
    // 撞风控后收手）连**缓存里已有的作业一起丢**。实测 2026-09-20：线性代数的作业
    // 就是这样从界面上消失的，而它明明就在磁盘缓存里。所以要回落到磁盘缓存。
    final progress = ref.read(chaoxingProgressProvider.notifier);
    var previous = _snapshot;
    try {
      final repository = await ref.read(chaoxingRepositoryProvider.future);
      if (!current()) return;
      // 与 build 共用磁盘读取，避免两个 cache Future 让旧快照晚于刷新结果发布。
      previous ??= await _cacheRead;
      if (!current()) return;
      _snapshot = previous;
      state = previous == null
          ? const AsyncLoading()
          : const AsyncLoading<ChaoxingSnapshot>().copyWithPrevious(AsyncData(previous));
      final snapshot = await repository.refresh(
        previous: previous,
        onProgress: (value) { if (current()) progress.set(value); },
        force: force,
      );
      if (!current()) return;
      _publish(snapshot);
      ref.read(chaoxingRefreshGateProvider).markUpdated();
    } catch (e, st) {
      if (!current()) return;
      state = AsyncValue<ChaoxingSnapshot>.error(e, st).copyWithPrevious(
        AsyncValue<ChaoxingSnapshot>.data(previous ?? ChaoxingSnapshot.empty),
      );
    } finally {
      if (current()) progress.set(null);
    }
  }

  /// 只重取通知（成本 1 个请求）—— 通知段单独刷新时用。
  Future<void> refreshNoticesOnly() => _run<void>(null, (current) async {
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    final previous = _snapshot;
    if (!current() || previous == null) return;
    final notices = await repository.fetchNoticesOnly();
    if (!current() || notices == null) return;
    _publish(previous.copyWith(notices: notices, noticesAvailable: true));
    ref.read(chaoxingRefreshGateProvider).markUpdated();
  });

  /// **按需**取一条签到活动的状态（成本 1 个请求）。
  ///
  /// 用于旧缓存或统计接口未给出可识别状态的人工兜底（见 `chaoxing_sign.dart`），
  /// 仅在用户主动查询时补读。已有结论（`statusLoaded`）的条目不再重复请求。
  /// 失败不抛出，返回 false（界面照旧显示「状态未知」）。
  Future<bool> loadSignDetail(ChaoxingSign sign) => _run(false, (current) async {
    final snapshot = _snapshot;
    if (snapshot == null) return false;
    if (sign.statusLoaded && sign.status.isKnown) return true;
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    try {
      if (!current()) return false;
      final next = await repository.refreshSignDetail(snapshot, sign);
      if (!current()) return false;
      _publish(next);
      return true;
    } catch (e) {
      appLog('[chaoxing] 签到 ${sign.key} 状态取数失败：$e');
      return false;
    }
  });

  /// **手动批量更新签到**（每课程一个统计请求返回记录与个人状态）。
  ///
  /// 单课程一次请求；兼容多课程调用时每课一个请求，
  /// 仅由用户点按钮触发，并如实回报失败/风控与旧结果保留。
  Future<void> refreshSignsFull({bool allCourses = false, ChaoxingCourse? course}) =>
      _run<void>(null, (current) async {
        final repository = await ref.read(chaoxingRepositoryProvider.future);
        final previous = _snapshot;
        if (!current() || previous == null) return;
        final progress = ref.read(chaoxingProgressProvider.notifier);
        try {
          final next = await repository.refreshSignsFull(
            previous,
            allCourses: allCourses,
            course: course,
            onProgress: (value) { if (current()) progress.set(value); },
          );
          if (!current()) return;
          _publish(next);
          ref.read(chaoxingRefreshGateProvider).markUpdated();
        } catch (e, st) {
          if (!current()) return;
          state = AsyncValue<ChaoxingSnapshot>.error(e, st).copyWithPrevious(
            AsyncValue<ChaoxingSnapshot>.data(previous),
          );
        } finally {
          if (current()) progress.set(null);
        }
      });

  /// 丢弃会话与缓存（「清除本机学习通数据」）。
  Future<void> clear() {
    final account = _account;
    return _run<void>(null, (current) async {
      try {
        await AppKernel.instance.clearChaoxingCache(account, beforeWrite: () {
          if (!current()) throw const ChaoxingCacheClearException();
        });
        if (current()) _publish(ChaoxingSnapshot.empty);
      } catch (_, stack) {
        if (!current()) return;
        state = AsyncValue<ChaoxingSnapshot>.error(
          const ChaoxingCacheClearException(), stack,
        ).copyWithPrevious(AsyncData(_snapshot ?? ChaoxingSnapshot.empty));
      }
    });
  }
}

final chaoxingControllerProvider =
    AsyncNotifierProvider<ChaoxingController, ChaoxingSnapshot>(
      ChaoxingController.new,
    );

/// 当前快速状态（概览卡与磁贴角标用）：待做作业数 / 未读通知数。
final chaoxingBadgeProvider = Provider<({int todo, int unread})>((ref) {
  final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull;
  return (
    todo: snapshot?.todoCount ?? 0,
    unread: snapshot?.unreadNoticeCount ?? 0,
  );
});
