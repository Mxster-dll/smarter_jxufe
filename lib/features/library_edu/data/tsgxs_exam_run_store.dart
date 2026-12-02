import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:smarter_jxufe/features/library_edu/data/anti_corruption/tsgxs_exam_parser.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';

/// A resumable pointer to the server's current exam, not an answer bank.
/// A pending operation is saved before dispatch so an interrupted process
/// cannot accidentally recreate the record or replay an answer on restart.
class TsgxsExamRunStore {
  TsgxsExamRunStore(this._box, String account) : _key = 'exam_run_$account';

  final Box<String> _box;
  final String _key;

  bool get hasRun => _box.containsKey(_key);

  TsgxsExamRun? load() {
    final raw = _box.get(_key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final chapter = json['chapter'];
      final record = json['record'];
      final order = json['order'];
      final cursor = json['cursor'];
      final started = DateTime.tryParse(json['started'] as String? ?? '');
      final pending = json['pending'];
      if (chapter is! String || !isGuid(chapter) || started == null ||
          cursor is! int || cursor < 0 || order is! List ||
          order.any((id) => id is! String || !isGuid(id)) ||
          cursor > order.length ||
          (pending != null && !{'start', 'status', 'answer', 'finish'}.contains(pending)) ||
          (record == null
              ? !({'start', 'status'}.contains(pending) && order.isEmpty)
              : record is! String || !isGuid(record) || order.isEmpty)) {
        return null;
      }
      final retryProps = <String, TsgxsExamProp>{};
      final retryJson = json['retryProps'];
      if (retryJson != null) {
        if (retryJson is! Map<String, dynamic> || cursor == 0) return null;
        for (final entry in retryJson.entries) {
          final value = entry.value;
          if (!isGuid(entry.key) || value is! Map<String, dynamic>) return null;
          final id = value['id'];
          final title = value['title'];
          if (id is! String || id.trim().isEmpty || id == tsgxsNilGuid || title is! String) {
            return null;
          }
          retryProps[entry.key] = TsgxsExamProp(id: id, title: title);
        }
      }
      return TsgxsExamRun(chapter, started, recordId: record as String?,
        order: order.cast<String>(), cursor: cursor, pending: pending as String?,
        retryProps: Map.unmodifiable(retryProps));
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> save(TsgxsExamRun run) async {
    await _box.put(_key, jsonEncode({
      'chapter': run.chapterId,
      'started': run.started.toIso8601String(),
      'record': run.recordId,
      'order': run.order,
      'cursor': run.cursor,
      'pending': run.pending,
      if (run.retryProps.isNotEmpty) 'retryProps': {
        for (final entry in run.retryProps.entries)
          entry.key: {'id': entry.value.id, 'title': entry.value.title},
      },
    }));
  }

  Future<void> clear() async {
    await _box.delete(_key);
  }
}

class TsgxsExamRun {
  const TsgxsExamRun(this.chapterId, this.started, {
    this.recordId, this.order = const [], this.cursor = 0, this.pending,
    this.retryProps = const {},
  });

  final String chapterId;
  final DateTime started;
  final String? recordId;
  final List<String> order;
  final int cursor;
  final String? pending;
  /// Choices from the latest grading receipt for the previous question.
  final Map<String, TsgxsExamProp> retryProps;

  bool get readyToFinish => cursor == order.length;
  String get questionId => order[cursor];
  String? get retryQuestionId => retryProps.isEmpty ? null : order[cursor - 1];

  bool sameCheckpoint(TsgxsExamRun other) =>
      chapterId == other.chapterId && recordId == other.recordId &&
      started == other.started && cursor == other.cursor && pending == other.pending &&
      retryProps.length == other.retryProps.length &&
      retryProps.entries.every((entry) => other.retryProps[entry.key]?.id == entry.value.id);

  TsgxsExamRun begin(String operation) => TsgxsExamRun(chapterId, started,
    recordId: recordId, order: order, cursor: cursor, pending: operation,
    retryProps: retryProps);

  TsgxsExamRun graded({required bool retried, required Map<String, TsgxsExamProp> retryProps}) =>
      TsgxsExamRun(chapterId, started, recordId: recordId, order: order,
        cursor: retried ? cursor : cursor + 1, retryProps: retryProps);
}
