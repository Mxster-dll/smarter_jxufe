import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_application.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_controller.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final _accountAvatarApplicationProvider = FutureProvider<AccountAvatarApplication>(
  (ref) => AppKernel.instance.accountAvatars(),
);

/// 当前账号头像（本地文件 + 账户记录字段）。
///
/// 存储就绪 / 账号切换时自动重新绑定并 notify：首页顶栏与「我的」页
/// 共用一个实例，换图后两边同帧更新。
final accountAvatarProvider = ChangeNotifierProvider<AccountAvatarController>((
  ref,
) {
  final controller = AccountAvatarController();

  void sync() {
    controller.bind(
      application: ref.read(_accountAvatarApplicationProvider).valueOrNull,
      cardNumber: ref.read(currentAccountProvider),
    );
  }

  ref.listen(
    _accountAvatarApplicationProvider,
    (_, _) => sync(),
    fireImmediately: true,
  );
  ref.listen(currentAccountProvider, (_, _) => sync());
  return controller;
});
