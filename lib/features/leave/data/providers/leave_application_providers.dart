import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';

final leaveApplicationDraftStoreProvider =
    FutureProvider<LeaveApplicationDraftStore>((ref) async {
      final box = await Hive.openBox<String>(leaveApplicationDraftBoxName);
      return LeaveApplicationDraftStore(box);
    });

final leaveApplicationRemoteDataSourceProvider =
    Provider<LeaveApplicationRemoteDataSource>(
      (ref) => LeaveApplicationRemoteDataSource(
        ref.watch(leaveDioProvider),
        secret: bnAppSecret,
      ),
    );

/// UI 唯一使用的发起模块：持有同一次账号/GUID 与流程数据源。
class LeaveApplicationGateway {
  const LeaveApplicationGateway({
    required this.guid,
    required this.account,
    required this.remote,
  });

  final String guid;
  final String account;
  final LeaveApplicationRemoteDataSource remote;

  Future<LeaveApplicationSession> prepare() =>
      remote.prepareApplication(guid: guid, wxUsername: account);

  Future<LeaveMaterial> uploadMaterial({
    required LeaveApplicationSession session,
    required String fileName,
    required List<int> bytes,
  }) =>
      remote.uploadMaterial(session: session, fileName: fileName, bytes: bytes);

  Future<List<int>> fetchMaterialPreview({
    required LeaveApplicationSession session,
    required LeaveMaterial material,
  }) => remote.fetchMaterialPreview(session: session, material: material);

  Future<LeaveSubmissionReceipt> submit({
    required LeaveApplicationSession session,
    required LeaveDraft draft,
    required LeaveActor actor,
  }) => remote.submit(guid: guid, session: session, draft: draft, actor: actor);
}

final leaveApplicationGatewayProvider = FutureProvider<LeaveApplicationGateway>(
  (ref) async {
    final account = ref.watch(currentAccountProvider);
    if (account.isEmpty) {
      throw const LeaveApiException('请先登录后再发起请假');
    }
    final guid = await ref.watch(platformGuidProvider.future);
    final problem = leavePreconditionError(guid);
    if (problem != null) throw LeaveApiException(problem);
    return LeaveApplicationGateway(
      guid: guid!.trim(),
      account: account,
      remote: ref.watch(leaveApplicationRemoteDataSourceProvider),
    );
  },
);

/// 流程准备 + 官方动态表单默认值。
///
/// 八项申请人信息直接复用校方 `getRespData(formId=174)`，与原小程序同源，
/// 不再依赖教务缓存是否完整或新鲜。
final leaveApplicationContextProvider =
    FutureProvider.autoDispose<LeaveApplicationContext>((ref) async {
      final gateway = await ref.watch(leaveApplicationGatewayProvider.future);
      final session = await gateway.prepare();
      return LeaveApplicationContext(
        session: session,
        prefill: LeaveDraftPrefill(
          sex: session.sex,
          className: session.className,
          dormitory: session.dormitory,
          phone: session.mobile,
          parentPhone: session.parentPhone,
        ),
      );
    });
