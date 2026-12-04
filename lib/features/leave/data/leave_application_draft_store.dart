import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';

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

class LeaveSavedDraft {
  const LeaveSavedDraft({
    required this.type,
    required this.leavesNanchang,
    required this.start,
    required this.end,
    required this.reason,
    required this.promised,
    required this.classHours,
    this.material,
  });

  final LeaveApplicationType type;
  final bool leavesNanchang;
  final DateTime start;
  final DateTime end;
  final String reason;
  final bool promised;
  final String classHours;
  final LeaveMaterial? material;

  LeaveSavedDraft withMaterial(LeaveMaterial? value) => LeaveSavedDraft(
    type: type,
    leavesNanchang: leavesNanchang,
    start: start,
    end: end,
    reason: reason,
    promised: promised,
    classHours: classHours,
    material: value,
  );

  LeaveDraft withPrefill(LeaveDraftPrefill prefill) => LeaveDraft(
    type: type,
    sex: prefill.sex,
    className: prefill.className,
    dormitory: prefill.dormitory,
    phone: prefill.phone,
    parentPhone: prefill.parentPhone,
    leavesNanchang: leavesNanchang,
    start: start,
    end: end,
    reason: reason,
    promised: promised,
    classHours: classHours,
    material: material,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'type': type.name,
    'leavesNanchang': leavesNanchang,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'reason': reason,
    'promised': promised,
    'classHours': classHours,
    'material': material == null
        ? null
        : <String, dynamic>{
            'fileName': material!.fileName,
            'filePath': material!.filePath,
            'sizeBytes': material!.sizeBytes,
          },
  };

  factory LeaveSavedDraft.fromJson(Map<String, dynamic> json) {
    final typeName = json['type']?.toString();
    final type = LeaveApplicationType.values.firstWhere(
      (value) => value.name == typeName,
      orElse: () => LeaveApplicationType.personal,
    );
    final materialJson = json['material'];
    LeaveMaterial? material;
    if (materialJson is Map) {
      final mapped = materialJson.map(
        (key, value) => MapEntry(key.toString(), value),
      );
      final fileName = mapped['fileName']?.toString() ?? '';
      final filePath = mapped['filePath']?.toString() ?? '';
      if (fileName.isNotEmpty && filePath.isNotEmpty) {
        material = LeaveMaterial(
          fileName: fileName,
          filePath: filePath,
          sizeBytes: (mapped['sizeBytes'] as num?)?.toInt() ?? 0,
        );
      }
    }
    final now = DateTime.now();
    final start = DateTime.tryParse(json['start']?.toString() ?? '') ?? now;
    final end = DateTime.tryParse(json['end']?.toString() ?? '') ?? start;
    return LeaveSavedDraft(
      type: type,
      leavesNanchang: json['leavesNanchang'] == true,
      start: DateTime(start.year, start.month, start.day),
      end: DateTime(end.year, end.month, end.day),
      reason: json['reason']?.toString() ?? '',
      promised: json['promised'] == true,
      classHours: json['classHours']?.toString() ?? '',
      material: material,
    );
  }
}
