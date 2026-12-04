import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart'
    show platformGuidProvider;

export 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';

/// 缺少平台标识或标识不属于当前账号时，引导用户检查配置。
bool myMailNeedsGuid(Object error) =>
    error is MyMailGuidRequiredException || error is MyMailAccountMismatchException;

/// 学生邮箱账号 + 初始密码。
///
/// 前置条件：已登录 + 已配置平台 GUID（与校园网/请假/校历共用 Hive `wxPlatform.guid`）。
final myMailboxProvider = FutureProvider<StudentMailbox>((ref) {
  final account = ref.watch(currentAccountProvider);
  final guid = account.trim().isEmpty
      ? null
      : ref.watch(platformGuidProvider.future);
  return AppKernel.instance.myMailbox(
    account: account,
    readGuid: guid == null ? null : () => guid,
  );
});
