import 'package:smarter_jxufe/features/ims/schedule/data/reschedule_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';

/// Account/term-scoped reschedule use cases shared by the GUI and CLI.
class RescheduleApplication {
  const RescheduleApplication(this._repository);

  final RescheduleRepository _repository;

  static String? validate(Reschedule record) {
    if (record.id.trim().isEmpty) return '记录 ID 不能为空';
    if (record.courseName.trim().isEmpty) return '请填写课程名称';
    if (record.week < 1 || record.week > 24) return '生效周必须在 1 到 24 周之间';
    if (record.kind == RescheduleKind.cancel) return null;
    final start = record.targetStartPeriod;
    final end = record.targetEndPeriod;
    if (record.targetDay == null || start == null || end == null) {
      return '调课或补课必须填写目标星期与节次';
    }
    if (start < 1 || end > 12 || start > end) {
      return '目标节次必须在 1 到 12 节之间，且起始节次不能晚于结束节次';
    }
    if (record.kind == RescheduleKind.move &&
        record.originDay == record.targetDay &&
        record.originStartPeriod == start &&
        record.originEndPeriod == end &&
        record.targetClassroom.trim() == record.originClassroom.trim() &&
        (record.newTeacher ?? record.originTeacher).trim() ==
            record.originTeacher.trim()) {
      return '时间和地点都没变，无需调课';
    }
    if (record.kind != RescheduleKind.extra &&
        (record.originDay == null ||
            record.originStartPeriod == null ||
            record.originEndPeriod == null)) {
      return '调课或停课必须指定原课程时段';
    }
    return null;
  }

  Future<List<Reschedule>> list({
    required String year,
    required String semester,
    bool previewOnly = false,
  }) => _repository.load(year: year, semester: semester, previewOnly: previewOnly);

  Future<void> clear({required String year, required String semester}) =>
      _repository.save(year: year, semester: semester, records: const []);

  Future<void> upsert({
    required String year,
    required String semester,
    required Reschedule record,
  }) async {
    final error = validate(record);
    if (error != null) throw FormatException(error);
    final records = (await list(year: year, semester: semester)).toList();
    final index = records.indexWhere((item) => item.id == record.id);
    if (index < 0) {
      records.add(record);
    } else {
      records[index] = record;
    }
    await _repository.save(year: year, semester: semester, records: records);
  }

  Future<bool> remove({
    required String year,
    required String semester,
    required String id,
  }) async {
    final records = await list(year: year, semester: semester);
    final remaining = records.where((record) => record.id != id).toList();
    if (remaining.length == records.length) return false;
    await _repository.save(year: year, semester: semester, records: remaining);
    return true;
  }
}
