import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 请假链路的统一前置条件：用户已配置平台 GUID。
///
/// appSecret 是所有用户共用的应用级签名材料，已在签名模块单点内置；这里不再
/// 把它当成用户或构建环境需要配置的条件。
String? leavePreconditionError(String? guid) {
  if (guid == null || guid.trim().isEmpty) {
    return '未配置平台标识（GUID），无法读取请假记录';
  }
  return null;
}

/// 「我的请假」记录列表。
///
/// 前置条件：已登录（学号）+ 已配置平台 GUID。缺任一项抛面向 UI 的
/// [LeaveApiException]；共享 appSecret 已由签名模块随包提供。
final leaveListProvider = FutureProvider<List<LeaveListRecord>>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const LeaveApiException('请先登录后再查看请假记录');
  }
  final guid = await ref.watch(platformGuidProvider.future);
  final problem = leavePreconditionError(guid);
  if (problem != null) {
    throw LeaveApiException(problem);
  }
  return AppKernel.instance.leaveList(guid: guid!.trim(), account: account);
});

/// 单条请假详情（信息 + 审批历史）。
final leaveDetailBundleProvider =
    FutureProvider.family<LeaveDetailBundle, String>((ref, instanceId) async {
      final account = ref.watch(currentAccountProvider);
      if (account.isEmpty) {
        throw const LeaveApiException('请先登录后再查看请假详情');
      }
      final guid = await ref.watch(platformGuidProvider.future);
      final problem = leavePreconditionError(guid);
      if (problem != null) {
        throw LeaveApiException(problem.replaceFirst('请假记录', '请假详情'));
      }
      return AppKernel.instance.leaveDetailWithApprovals(
        guid: guid!.trim(),
        account: account,
        instanceId: instanceId,
      );
    });

/// 校方电子签章「学生请假证明」PDF。
///
/// `autoDispose`：一份证明就是一次下载，离开页面即释放，不为几十条记录常驻内存。
/// 入参是 [LeaveDetailInfo] 整个对象（不是 instanceId）—— 官方 URL 同时需要
/// 学号 / 姓名 / 申请日期，只给 instanceId 就拼不出路径。
final leaveOfficialProofProvider = FutureProvider.autoDispose
    .family<LeaveOfficialProof, LeaveDetailInfo>((ref, info) async {
      final account = ref.watch(currentAccountProvider);
      if (account.isEmpty) {
        throw const LeaveApiException('请先登录后再查看请假证明');
      }
      // 保留 GUID 变更时自动重取；由内核读取并校验当前值。
      await ref.watch(platformGuidProvider.future);
      return AppKernel.instance.leaveOfficialProof(account: account, info: info);
    });
