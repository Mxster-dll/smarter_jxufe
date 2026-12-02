import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';

/// Holds the account and platform identifier for one leave application flow.
class LeaveApplicationGateway {
  LeaveApplicationGateway({
    required String? guid,
    required String account,
    required LeaveApplicationRemoteDataSource remote,
  }) : _guid = guid?.trim() ?? '',
       _account = account.trim(),
       _remote = remote {
    if (_account.isEmpty) throw const LeaveApiException('请先登录后再发起请假');
    if (_guid.isEmpty) throw const LeaveApplicationGuidMissingException();
  }

  final String _guid;
  final String _account;
  final LeaveApplicationRemoteDataSource _remote;

  /// Both frontends use the same official form defaults and approval route.
  Future<LeaveApplicationContext> prepare() async {
    final session = await _remote.prepareApplication(
      guid: _guid,
      wxUsername: _account,
    );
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
  }

  Future<LeaveMaterial> uploadMaterial({
    required LeaveApplicationSession session,
    required String fileName,
    required List<int> bytes,
  }) async {
    _requireOwnSession(session);
    return _remote.uploadMaterial(
      session: session,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<List<int>> fetchMaterialPreview({
    required LeaveApplicationSession session,
    required LeaveMaterial material,
  }) async {
    _requireOwnSession(session);
    return _remote.fetchMaterialPreview(session: session, material: material);
  }

  Future<LeaveSubmissionReceipt> submit({
    required LeaveApplicationSession session,
    required LeaveDraft draft,
    required LeaveActor actor,
  }) async {
    _requireOwnSession(session);
    return _remote.submit(
      guid: _guid,
      session: session,
      draft: draft,
      actor: actor,
    );
  }

  void _requireOwnSession(LeaveApplicationSession session) {
    if (session.username != _account) {
      throw const LeaveApiException('流程账号与当前登录账号不一致，请重新登录后再试');
    }
  }
}

class LeaveApplicationGuidMissingException extends LeaveApiException {
  const LeaveApplicationGuidMissingException()
    : super('未配置平台标识（GUID），无法准备请假申请');
}
