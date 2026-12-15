import 'leave_application.dart';
import 'leave_saved_draft.dart';

/// Account-scoped capabilities for the shared leave-application flow.
///
/// The caller does not choose storage keys or construct remote gateways; an
/// instance is bound to one account by AppKernel.
abstract interface class LeaveApplicationFlow {
  LeaveSavedDraft? readDraft();

  Future<void> saveDraft(LeaveSavedDraft draft);

  Future<void> clearDraft();

  Future<bool> detachMaterial();

  Future<LeaveApplicationContext> prepare();

  Future<LeaveMaterial> uploadMaterial({
    required LeaveApplicationSession session,
    required String fileName,
    required List<int> bytes,
  });

  Future<List<int>> fetchMaterialPreview({
    required LeaveApplicationSession session,
    required LeaveMaterial material,
  });

  Future<LeaveSubmissionReceipt> submit({
    required LeaveApplicationSession session,
    required LeaveDraft draft,
    required LeaveActor actor,
  });
}
