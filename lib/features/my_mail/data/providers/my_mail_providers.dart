import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart'
    show platformGuidProvider;

export 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';

/// 判断某个错误是不是「缺 GUID」（页面据此决定要不要给配置入口）。
bool myMailNeedsGuid(Object error) =>
    error is MyMailApiException && error.message.contains('GUID');

/// 门户域专用 Dio（智慧江财平台 `.cn` 域，与电费/校历同源反代）。
///
/// 服务器按来源放行：必须携带 servicewechat 页面 Referer 与浏览器 UA。
final myMailDioProvider = Provider<Dio>((ref) {
  return AppKernel.instance.myMailDio;
});

/// 我的邮箱远程数据源。
final myMailRemoteDataSourceProvider = Provider<MyMailRemoteDataSource>(
  (ref) => MyMailRemoteDataSource(ref.watch(myMailDioProvider)),
);

/// 学生邮箱账号 + 初始密码。
///
/// 前置条件：已登录 + 已配置平台 GUID（与校园网/请假/校历共用 Hive `wxPlatform.guid`）。
final myMailboxProvider = FutureProvider<StudentMailbox>((ref) async {
  final account = ref.watch(currentAccountProvider);
  if (account.isEmpty) {
    throw const MyMailApiException('请先登录后再查看我的邮箱');
  }
  final guid = (await ref.watch(platformGuidProvider.future))?.trim();
  if (guid == null || guid.isEmpty) {
    throw const MyMailApiException(kMyMailNeedGuid);
  }
  return AppKernel.instance.myMailbox(account: account, guid: guid);
});
