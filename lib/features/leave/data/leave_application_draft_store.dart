import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/leave/domain/leave_saved_draft.dart';

export 'package:smarter_jxufe/features/leave/domain/leave_saved_draft.dart';

const leaveApplicationDraftBoxName = 'leaveApplicationDrafts';

class LeaveApplicationDraftStore {
  const LeaveApplicationDraftStore(this._box);

  final Box<String> _box;

  LeaveSavedDraft? read(String account) {
    final raw = _box.get(account);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return LeaveSavedDraft.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String account, LeaveSavedDraft draft) =>
      _box.put(account, jsonEncode(draft.toJson()));

  /// Remove only the local reference. This never deletes the uploaded file.
  Future<bool> detachMaterial(String account) async {
    final draft = read(account);
    if (draft == null || draft.material == null) return false;
    await save(account, draft.withMaterial(null));
    return true;
  }

  Future<void> clear(String account) => _box.delete(account);
}
