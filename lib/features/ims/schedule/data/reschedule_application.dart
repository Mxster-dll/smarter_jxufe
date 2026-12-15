import 'package:smarter_jxufe/features/ims/schedule/data/reschedule_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';

/// Account/term-scoped reschedule use cases shared by the GUI and CLI.
class RescheduleApplication {
  const RescheduleApplication(this._repository);

  final RescheduleRepository _repository;

  static String? validate(Reschedule record) => validateRescheduleRecord(record);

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
