import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application_flow.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

final leaveApplicationDraftStoreProvider =
    FutureProvider<LeaveApplicationDraftStore>(
      (ref) => AppKernel.instance.leaveApplicationDraftStore(),
    );

/// GUI and CLI share the account-scoped leave application workflow.
/// Constructing it only opens local draft storage; remote setup stays lazy.
final leaveApplicationFlowProvider = FutureProvider<LeaveApplicationFlow>(
  (ref) {
    // Observe GUID changes without forcing remote credentials for local drafts.
    ref.watch(platformGuidProvider);
    return AppKernel.instance.leaveApplicationFlow(
      account: ref.watch(currentAccountProvider),
    );
  },
);

/// 流程准备 + 官方动态表单默认值。
///
/// 八项申请人信息直接复用校方 `getRespData(formId=174)`，与原小程序同源，
/// 不再依赖教务缓存是否完整或新鲜。
final leaveApplicationContextProvider =
    FutureProvider.autoDispose<LeaveApplicationContext>((ref) async {
      // Keep the existing refresh dependency while routing the capability
      // through the same workflow interface used by CLI commands.
      await ref.watch(platformGuidProvider.future);
      final flow = await ref.watch(leaveApplicationFlowProvider.future);
      return flow.prepare();
    });
