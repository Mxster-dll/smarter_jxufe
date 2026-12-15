import 'leave_application.dart';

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

  factory LeaveSavedDraft.fresh(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return LeaveSavedDraft(
      type: LeaveApplicationType.personal,
      leavesNanchang: false,
      start: today,
      end: today,
      reason: '',
      promised: false,
      classHours: '',
    );
  }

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
