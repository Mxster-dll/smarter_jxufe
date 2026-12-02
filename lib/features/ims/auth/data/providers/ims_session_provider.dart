import 'package:riverpod/riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 同步跟踪 GUI 当前账号。会话、Dio 与换票由内核统一装配。
final imsSessionProvider = Provider<ImsSession>((ref) {
  final account = ref.watch(currentAccountProvider);
  final session = AppKernel.instance.imsSessionForAccount(account);
  // 切号只释放内存令牌，保留该账号的磁盘会话。
  ref.onDispose(session.release);
  return session;
});
