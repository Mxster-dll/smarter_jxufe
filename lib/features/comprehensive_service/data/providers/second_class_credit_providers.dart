import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/second_class_credit.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/second_class_credit_repository.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';

/// SecondClassCredit 仓库：Riverpod 只跟踪当前账号，装配与 CLI 共用。
final secondClassCreditRepositoryProvider = FutureProvider<SecondClassCreditRepository>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.secondClassRepository(account);
});

/// 当前账户的第二课堂学分总览。
///
/// 首次进入自动换取综合管理平台会话；会话过期时自动刷新并重试一次。
final secondClassCreditOverviewProvider = FutureProvider<SecondClassOverview>((
  ref,
) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw SspApiException('请先登录后再查看第二课堂学分');
  }
  final repository = await ref.watch(
    secondClassCreditRepositoryProvider.future,
  );
  return repository.fetchOverview(account);
});
