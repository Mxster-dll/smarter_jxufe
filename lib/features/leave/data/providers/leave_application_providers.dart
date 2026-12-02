import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_gateway.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final leaveApplicationDraftStoreProvider =
    FutureProvider<LeaveApplicationDraftStore>(
      (ref) => AppKernel.instance.leaveApplicationDraftStore(),
    );

final leaveApplicationGatewayProvider = FutureProvider<LeaveApplicationGateway>(
  (ref) async {
    final account = ref.watch(currentAccountProvider);
    // GUID changes invalidate this provider; the kernel owns credential reads.
    await ref.watch(platformGuidProvider.future);
    return AppKernel.instance.leaveApplicationGateway(account: account);
  },
);

/// 流程准备 + 官方动态表单默认值。
///
/// 八项申请人信息直接复用校方 `getRespData(formId=174)`，与原小程序同源，
/// 不再依赖教务缓存是否完整或新鲜。
final leaveApplicationContextProvider =
    FutureProvider.autoDispose<LeaveApplicationContext>((ref) async {
      final gateway = await ref.watch(leaveApplicationGatewayProvider.future);
      return gateway.prepare();
    });
