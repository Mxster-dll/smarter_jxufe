import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/device_profile_repository_provider.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_api_guard_interceptor.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart'
    show bnAppSecret;

/// 请假接口专用 Dio（平台管理域 .edu.cn，与校历/网费同款来源头）。
///
/// 服务端按来源放行：须带 servicewechat 页面 Referer 与浏览器 UA；
/// GUID + bn 签名的鉴权在请求体内（见 [LeaveRemoteDataSource]）。
final leaveDioProvider = Provider<Dio>((ref) {
  final deviceProfileRepo = ref.watch(deviceProfileRepositoryProvider);
  final dio = createAppDio(
    baseUrl: 'https://wxcourse.jxufe.edu.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfileRepo.userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
    },
  );
  dio.interceptors.add(LeaveApiGuardInterceptor(dio));
  return dio;
});

/// 请假远程数据源（复用校历签名模块内置的共享 appSecret）。
final leaveRemoteDataSourceProvider = Provider<LeaveRemoteDataSource>(
  (ref) =>
      LeaveRemoteDataSource(ref.watch(leaveDioProvider), secret: bnAppSecret),
);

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
  final ds = ref.watch(leaveRemoteDataSourceProvider);
  return ds.fetchList(guid: guid!.trim(), wxUsername: account);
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
      final ds = ref.watch(leaveRemoteDataSourceProvider);
      final info = await ds.fetchDetail(
        guid: guid!.trim(),
        wxUsername: account,
        instanceId: instanceId,
      );
      List<LeaveApprovalStep> approvals = const [];
      try {
        approvals = await ds.fetchApprovals(
          guid: guid.trim(),
          wxUsername: account,
          instanceId: instanceId,
        );
      } catch (_) {
        // 审批历史非关键路径：失败不阻断详情展示。
      }
      return LeaveDetailBundle(info: info, approvals: approvals);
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
      final guid = await ref.watch(platformGuidProvider.future);
      final problem = leavePreconditionError(guid);
      if (problem != null) {
        throw LeaveApiException(problem.replaceFirst('请假记录', '请假证明'));
      }
      return ref
          .watch(leaveRemoteDataSourceProvider)
          .fetchOfficialProof(
            wxUsername: info.appliedByUsername.isEmpty
                ? account
                : info.appliedByUsername,
            instanceId: info.instanceId,
            name: info.appliedByName,
            applyDate: info.applyDate,
          );
    });
