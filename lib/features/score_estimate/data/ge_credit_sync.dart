import '../domain/ge_change_confirmation.dart';
import '../domain/ge_models.dart';
import 'ge_curriculum.dart';
import 'ge_store.dart';

typedef GeCreditChange = ({GeCourse course, double next});

class GeCreditPreview {
  final GeCreditSync _owner;
  final GeCurriculumIndex index;
  final List<GeCreditChange> changes;
  final List<String> unmatched;

  GeCreditPreview._(this._owner, this.index, List<GeCreditChange> changes,
      List<String> unmatched)
      : changes = List.unmodifiable(changes),
        unmatched = List.unmodifiable(unmatched);

  GeChangeConfirmation? get confirmation => changes.isEmpty
      ? null
      : GeChangeConfirmation(
          title: '按培养方案补齐学分',
          summary: '培养方案：${index.majorName}。以下 ${changes.length} 门课程的学分将更新：',
          impact: '学分只影响「总加权平均」，不影响单门课的估分与达线预警。',
          confirmLabel: '更新 ${changes.length} 门',
          unmatchedLabel: unmatched.isEmpty ? null : '未在培养方案中找到（保留原学分）：',
        );
}

/// Preview the account's plan, then write only the changes still applicable.
class GeCreditSync {
  GeCreditSync({required this.loadIndex, required this.loadStore});

  final Future<GeCurriculumIndex> Function(bool cachedOnly) loadIndex;
  final Future<GeStore> Function() loadStore;

  Future<GeCreditPreview?> preview({bool cachedOnly = false}) async {
    final index = await loadIndex(cachedOnly);
    if (index.isEmpty) return null;
    final changes = <GeCreditChange>[];
    final unmatched = <String>[];
    for (final course in await (await loadStore()).loadCourses()) {
      final credits = index.creditsOf(course.ref.asRecord);
      if (credits == null) {
        unmatched.add(course.name);
      } else if ((credits - course.credits).abs() > 1e-9) {
        changes.add((course: course, next: credits));
      }
    }
    return GeCreditPreview._(this, index, changes, unmatched);
  }

  Future<List<GeCreditChange>> apply(GeCreditPreview preview) async {
    if (!identical(preview._owner, this)) {
      throw ArgumentError('不能提交另一学分同步会话的预览');
    }
    final byId = {for (final change in preview.changes) change.course.id: change};
    if (byId.isEmpty) return const [];
    return (await loadStore()).editCourses((courses) {
      final applied = <GeCreditChange>[];
      for (var i = 0; i < courses.length; i++) {
        final current = courses[i];
        final change = byId[current.id];
        if (change == null || current.name != change.course.name ||
            current.courseCode != change.course.courseCode ||
            current.credits != change.course.credits) {
          continue;
        }
        courses[i] = current.copyWith(credits: change.next);
        applied.add(change);
      }
      return applied;
    });
  }
}
