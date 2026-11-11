/// 学习通 · providers（唯一装配点）。
library;

import 'package:smarter_jxufe/core/logging/app_log.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';

import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_operation_queue.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_progress.dart';

import 'chaoxing_dependencies.dart';

/// 取数进度（`null` = 空闲）。
class ChaoxingProgressNotifier extends Notifier<ChaoxingProgress?> {
  @override
  ChaoxingProgress? build() => null;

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
    final repository = await ref.watch(chaoxingRepositoryProvider.future);
    final cached = await repository.cached();
    return cached ?? ChaoxingSnapshot.empty;
  }

  /// 正在进行的那一次取数（**单飞**：同一时刻只允许一次全扫）。
  Future<void>? _inFlight;
  final ChaoxingOperationQueue _operations = ChaoxingOperationQueue();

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
    final future = _operations.run(() => _refreshOnce(force: force));
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
    return future;
  }

  Future<void> _refreshOnce({required bool force}) async {
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    // ⚠ **previous 不能只看内存**：首帧自动刷新会在 `build()` 读完缓存**之前**触发，
    // 那时 `state` 还停在 loading、`valueOrNull` 是 null —— 仓库那套「只信扫成功、
    // 其余沿用 previous」的兜底会整条失效，本轮没扫到的课（分批轮转的窗口外 /
    // 撞风控后收手）连**缓存里已有的作业一起丢**。实测 2026-09-20：线性代数的作业
    // 就是这样从界面上消失的，而它明明就在磁盘缓存里。所以要回落到磁盘缓存。
    final previous = state.valueOrNull ?? await repository.cached();
    final progress = ref.read(chaoxingProgressProvider.notifier);

    state = const AsyncValue<ChaoxingSnapshot>.loading().copyWithPrevious(state);
    try {
      final snapshot = await repository.refresh(
        previous: previous,
        onProgress: progress.set,
        force: force,
      );
      state = AsyncValue<ChaoxingSnapshot>.data(snapshot);
      ref.read(chaoxingRefreshGateProvider).markUpdated();
    } catch (e, st) {
      state = AsyncValue<ChaoxingSnapshot>.error(e, st).copyWithPrevious(
        AsyncValue<ChaoxingSnapshot>.data(previous ?? ChaoxingSnapshot.empty),
      );
    } finally {
      progress.set(null);
    }
  }

  /// 只重取通知（成本 1 个请求）—— 通知段单独刷新时用。
  Future<void> refreshNoticesOnly() => _operations.run(() async {
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    final previous = state.valueOrNull;
    if (previous == null) return;
    final notices = await repository.fetchNoticesOnly();
    if (notices == null) return;
    state = AsyncValue<ChaoxingSnapshot>.data(
      previous.copyWith(notices: notices, noticesAvailable: true),
    );
    ref.read(chaoxingRefreshGateProvider).markUpdated();
  });

  /// **按需**取一条签到活动的状态（成本 1 个请求）。
  ///
  /// 用于「点开某条签到」：清单接口不给我自己的状态（见 `chaoxing_sign.dart`），
  /// 所以状态是**点开才补**的。已有结论（`statusLoaded`）的条目不再重复请求。
  /// 失败不抛出，返回 false（界面照旧显示「状态未知」）。
  Future<bool> loadSignDetail(ChaoxingSign sign) => _operations.run(() async {
    final current = state.valueOrNull;
    if (current == null) return false;
    if (sign.statusLoaded && sign.status.isKnown) return true;
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    try {
      final next = await repository.refreshSignDetail(current, sign);
      state = AsyncValue<ChaoxingSnapshot>.data(next);
      return true;
    } catch (e) {
      appLog('[chaoxing] 签到 ${sign.key} 状态取数失败：$e');
      return false;
    }
  });

  /// **手动全量更新签到**（清单 + 我的状态；见仓库的 `refreshSignsFull`）。
  ///
  /// ⚠ 这是本模块唯一可能一次发几十个请求的入口（≈60 个/窗口就撞风控），
  /// 所以只由用户点按钮触发，并如实回报「撞风控就停、已拿到的照算」。
  Future<void> refreshSignsFull({bool allCourses = false, ChaoxingCourse? course}) =>
      _operations.run(() async {
        final repository = await ref.read(chaoxingRepositoryProvider.future);
        final previous = state.valueOrNull;
        if (previous == null) return;
        final progress = ref.read(chaoxingProgressProvider.notifier);
        try {
          final next = await repository.refreshSignsFull(
            previous,
            allCourses: allCourses,
            course: course,
            onProgress: progress.set,
          );
          state = AsyncValue<ChaoxingSnapshot>.data(next);
          ref.read(chaoxingRefreshGateProvider).markUpdated();
        } catch (e, st) {
          state = AsyncValue<ChaoxingSnapshot>.error(e, st).copyWithPrevious(
            AsyncValue<ChaoxingSnapshot>.data(previous),
          );
        } finally {
          progress.set(null);
        }
      });

  /// 丢弃会话与缓存（「清除本机学习通数据」）。
  Future<void> clear() => _operations.run(() async {
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    repository.invalidateSession();
    await repository.store.clear();
    state = const AsyncValue<ChaoxingSnapshot>.data(ChaoxingSnapshot.empty);
  });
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
