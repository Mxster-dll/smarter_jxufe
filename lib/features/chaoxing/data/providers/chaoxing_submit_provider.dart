/// 学习通 · providers（唯一装配点）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';

import 'chaoxing_dependencies.dart';

/// 作业**提交 / 暂存**（2026-10-17 立 · 本模块唯一的写操作）。
///
/// - 只有**用户确认后**才会被调用（界面上两个按钮都挂确认框；守卫钉着）；
/// - `draft: true` → 暂存（`saveStatus=1`，不改变作业状态）；`false` → 正式提交（**不可撤回**）；
/// - 失败**不自动重试**（除会话失效），结果原样留在 [ChaoxingWorkSubmitResult] 里给界面显示。
class ChaoxingWorkSubmitController
    extends AutoDisposeAsyncNotifier<ChaoxingWorkSubmitResult?> {
  @override
  Future<ChaoxingWorkSubmitResult?> build() async => null;

  /// 提交一次（[request] 由 `buildChaoxingWorkSubmitRequest` 构建）。
  Future<ChaoxingWorkSubmitResult?> submit({
    required ChaoxingWorkSubmitRequest request,
    required String referer,
  }) async {
    final repository = await ref.read(chaoxingRepositoryProvider.future);
    state = const AsyncValue<ChaoxingWorkSubmitResult?>.loading()
        .copyWithPrevious(state);
    try {
      final result = await repository.submitWork(
        request: request,
        referer: referer,
      );
      state = AsyncValue<ChaoxingWorkSubmitResult?>.data(result);
      return result;
    } catch (e, st) {
      state = AsyncValue<ChaoxingWorkSubmitResult?>.error(
        e,
        st,
      ).copyWithPrevious(state);
      return null;
    }
  }

  /// 清掉上一次的结果（换作业 / 重新编辑时用）。
  void reset() => state = const AsyncValue<ChaoxingWorkSubmitResult?>.data(null);
}

final chaoxingWorkSubmitProvider =
    AsyncNotifierProvider.autoDispose<
      ChaoxingWorkSubmitController,
      ChaoxingWorkSubmitResult?
    >(ChaoxingWorkSubmitController.new);
