import 'package:dio/dio.dart';
import 'package:riverpod/riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/data/teaching_plan_repository.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final teachingPlanRepositoryProvider = Provider<TeachingPlanRepository>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.teachingPlanRepositoryForAccount(account);
});

// Riverpod 刷新时保留旧值；账号必须进入缓存键，而不能只作为依赖。
typedef TeachingPlanRequest = ({String account, TeachingPlanQuery query});

final teachingPlanReportProvider =
    FutureProvider.autoDispose.family<TeachingPlanReport, TeachingPlanRequest>(
      (ref, request) {
        if (ref.watch(currentAccountProvider) != request.account) {
          throw const TeachingPlanException('教务账号已切换，请重新查询。');
        }
        final cancel = CancelToken();
        ref.onDispose(cancel.cancel);
        return ref.watch(teachingPlanRepositoryProvider).fetch(
          request.query,
          cancelToken: cancel,
        );
      },
    );
