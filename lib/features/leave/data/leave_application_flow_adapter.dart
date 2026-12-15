import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_gateway.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application_flow.dart';

/// Binds local draft storage and the remote gateway to one account.
class LeaveApplicationFlowAdapter implements LeaveApplicationFlow {
  LeaveApplicationFlowAdapter({
    required String account,
    required LeaveApplicationDraftStore drafts,
    required Future<LeaveApplicationGateway> Function() gatewayBuilder,
  }) : _account = account,
       _drafts = drafts,
       _gatewayBuilder = gatewayBuilder;

  final String _account;
  final LeaveApplicationDraftStore _drafts;
  final Future<LeaveApplicationGateway> Function() _gatewayBuilder;
  Future<LeaveApplicationGateway>? _gatewayFuture;

  Future<LeaveApplicationGateway> _gateway() =>
      _gatewayFuture ??= _gatewayBuilder();

  @override
  LeaveSavedDraft? readDraft() => _drafts.read(_account);

  @override
  Future<void> saveDraft(LeaveSavedDraft draft) =>
      _drafts.save(_account, draft);

  @override
  Future<void> clearDraft() => _drafts.clear(_account);

  @override
  Future<bool> detachMaterial() => _drafts.detachMaterial(_account);

  @override
  Future<LeaveApplicationContext> prepare() async => (await _gateway()).prepare();

  @override
  Future<LeaveMaterial> uploadMaterial({
    required LeaveApplicationSession session,
    required String fileName,
    required List<int> bytes,
  }) async => (await _gateway()).uploadMaterial(
    session: session,
    fileName: fileName,
    bytes: bytes,
  );

  @override
  Future<List<int>> fetchMaterialPreview({
    required LeaveApplicationSession session,
    required LeaveMaterial material,
  }) async => (await _gateway()).fetchMaterialPreview(
    session: session,
    material: material,
  );

  @override
  Future<LeaveSubmissionReceipt> submit({
    required LeaveApplicationSession session,
    required LeaveDraft draft,
    required LeaveActor actor,
  }) async => (await _gateway()).submit(
    session: session,
    draft: draft,
    actor: actor,
  );
}
