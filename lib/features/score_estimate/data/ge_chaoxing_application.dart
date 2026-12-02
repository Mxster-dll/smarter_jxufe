import '../../chaoxing/domain/chaoxing_snapshot.dart';
import '../domain/ge_chaoxing_sync.dart';
import '../domain/ge_models.dart';
import 'ge_chaoxing_works.dart';
import 'ge_store.dart';

enum GeHomeworkSyncState {
  noSnapshot, noScoredHomework, noEligiblePart, requiresConsent, unchanged, updated,
}

typedef GeHomeworkSync = ({
  GeCourse course,
  GePart? part,
  GeChaoxingHomework? homework,
  GeHomeworkSyncState state,
  GeChaoxingSyncResult? change,
});

class GeHomeworkTargetError extends StateError {
  GeHomeworkTargetError(super.message);
}

/// Both frontends use the same offline lookup and update the latest ledger.
class GeChaoxingApplication {
  GeChaoxingApplication({required this.loadStore, required this.loadSnapshot});

  final Future<GeStore> Function() loadStore;
  final Future<ChaoxingSnapshot?> Function() loadSnapshot;

  Future<GeHomeworkSync> previewCourse(GeCourse course) async =>
      _evaluate(course, await loadSnapshot());

  Future<GeHomeworkSync> previewCourseById(String courseId) async {
    final store = await loadStore();
    final courses = await store.loadCourses();
    return previewCourse(courses[_courseIndex(courses, courseId)]);
  }

  Future<GeHomeworkSync> syncCourse(String courseId, {
    bool force = false,
    String? expectedPartId,
  }) async {
    final store = await loadStore();
    final snapshot = await loadSnapshot();
    return store.editCourses((courses) => _sync(
      courses, _courseIndex(courses, courseId), snapshot, force, expectedPartId,
    ));
  }

  /// A batch uses one snapshot and one write against the current account ledger.
  Future<List<GeHomeworkSync>> syncAll({bool force = false}) async {
    final store = await loadStore();
    final snapshot = await loadSnapshot();
    return store.editCourses((courses) => [
      for (var i = 0; i < courses.length; i++)
        _sync(courses, i, snapshot, force, null),
    ]);
  }

  int _courseIndex(List<GeCourse> courses, String courseId) {
    final index = courses.indexWhere((course) => course.id == courseId);
    if (index < 0) throw GeHomeworkTargetError('课程不存在：$courseId');
    return index;
  }

  GeHomeworkSync _sync(
    List<GeCourse> courses,
    int index,
    ChaoxingSnapshot? snapshot,
    bool force,
    String? expectedPartId,
  ) {
    final result = _evaluate(courses[index], snapshot,
      force: force, expectedPartId: expectedPartId,
    );
    if (result.change case final change?) courses[index] = change.course;
    return result;
  }

  GeHomeworkSync _evaluate(
    GeCourse course,
    ChaoxingSnapshot? snapshot, {
    bool force = false,
    String? expectedPartId,
  }) {
    final part = geHomeworkPartOf(course);
    if (expectedPartId != null && part?.id != expectedPartId) {
      throw GeHomeworkTargetError('作业分项已变更，请重新确认。');
    }
    final homework = geChaoxingHomeworkFor(snapshot, course.name);
    final change = homework == null ? null : geApplyChaoxingHomework(
      course, average: homework.average, workCount: homework.count,
      fetchedAt: homework.fetchedAt, force: force,
    );
    final state = switch ((snapshot, homework, part, change)) {
      (null, _, _, _) => GeHomeworkSyncState.noSnapshot,
      (_, null, _, _) => GeHomeworkSyncState.noScoredHomework,
      (_, _, null, _) => GeHomeworkSyncState.noEligiblePart,
      (_, _, _, GeChaoxingSyncResult()) => GeHomeworkSyncState.updated,
      (_, _, GePart(:final mode, :final source), _) when
        mode != GePartMode.score && source != gePartSourceChaoxing =>
          GeHomeworkSyncState.requiresConsent,
      _ => GeHomeworkSyncState.unchanged,
    };
    return (course: course, part: part, homework: homework, state: state, change: change);
  }
}
