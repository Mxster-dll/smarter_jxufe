import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/volunteer_activity.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/volunteer_hours_repository.dart';

/// VolunteerHours 仓库：Riverpod 只跟踪当前账号，装配与 CLI 共用。
final volunteerHoursRepositoryProvider = FutureProvider<VolunteerHoursRepository>((ref) {
  final account = ref.watch(currentAccountProvider);
  return AppKernel.instance.volunteerHoursRepository(account);
});

/// 当前账户的志愿服务活动列表。
///
/// 首次进入会自动换取综合管理平台会话；会话过期时自动刷新并重试一次。
final volunteerActivitiesProvider = FutureProvider<List<VolunteerActivity>>((
  ref,
) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw SspApiException('请先登录后再查看志愿服务时长');
  }
  final repository = await ref.watch(volunteerHoursRepositoryProvider.future);
  return repository.fetchActivities(account);
});
