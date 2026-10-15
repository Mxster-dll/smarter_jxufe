import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';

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

/// 流程准备 + 教务学籍预填。学籍取不到不阻断，用户仍可手动填写。
final leaveApplicationContextProvider =
    FutureProvider.autoDispose<LeaveApplicationContext>((ref) async {
      final gateway = await ref.watch(leaveApplicationGatewayProvider.future);
      final session = await gateway.prepare();
      var prefill = LeaveDraftPrefill(phone: session.mobile);
      try {
        final repository = await ref.watch(
          studentInfoRepositoryProvider.future,
        );
        final result = await repository.getStudentInfo();
        result.fold((_) {}, (info) {
          prefill = LeaveDraftPrefill(
            sex: info.gender,
            className: info.className,
            dormitory: info.dormInfo.isEmpty ? info.dormName : info.dormInfo,
            phone: info.phone.isEmpty ? session.mobile : info.phone,
            parentPhone: info.familyContactPhone,
          );
        });
      } catch (_) {
        // 学籍只负责预填；流程身份已准备成功时不应被它阻断。
      }
      return LeaveApplicationContext(session: session, prefill: prefill);
    });
