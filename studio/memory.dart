import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';

// Adapter for the production editor. The demo has just one fictional term.
class RescheduleTerm {
  const RescheduleTerm();
  String get label => '模拟学期';
}

class RescheduleStore {
  final account = 'mock';
  final records = <Reschedule>[];
  List<Reschedule> recordsOf(RescheduleTerm term) => List.unmodifiable(records);
  Future<void> upsert(RescheduleTerm term, Reschedule record) async {
    records.removeWhere((r) => r.id == record.id);
    records.add(record);
  }

  Future<void> remove(RescheduleTerm term, String id) async {
    records.removeWhere((r) => r.id == id);
  }
}
