import 'package:uuid/uuid.dart';

import '../../ims/schedule/data/schedule_application.dart';
import '../../ims/schedule/domain/schedule_entry.dart';
import '../../school_calendar/data/wxcal_repository.dart';
import '../../school_calendar/domain/school_term.dart';
import '../domain/ge_change_confirmation.dart';
import '../domain/ge_format.dart';
import '../domain/ge_models.dart';
import 'ge_store.dart';

class GeScheduleImportCandidate {
  final String name;
  final String courseCode;
  final String teacher;
  final double scheduleCredits;

  GeScheduleImportCandidate._(ScheduleEntry entry)
    : name = entry.courseName.trim(),
      courseCode = entry.courseCode.trim(),
      teacher = entry.teacherName.trim(),
      scheduleCredits = entry.credits;

  double get credits => _hasCredits ? scheduleCredits : 1;
  bool get _hasCredits => scheduleCredits.isFinite && scheduleCredits > 0;

  String get note => [
    if (teacher.isNotEmpty) '教师：$teacher',
    if (_hasCredits) '学分 ${geFmt(scheduleCredits)}',
  ].join(' · ');
}

class GeScheduleImportPreview {
  final GeScheduleImport _owner;
  final ({int xn, int xq}) term;
  final List<GeScheduleImportCandidate> candidates;
  final int skipped;
  final bool fromCache;

  GeScheduleImportPreview._(
    this._owner, {
    required this.term,
    required List<GeScheduleImportCandidate> candidates,
    required this.skipped,
    required this.fromCache,
  }) : candidates = List.unmodifiable(candidates);

  GeChangeConfirmation? get confirmation {
    if (candidates.isEmpty) return null;
    final termLabel = '${term.xn}-${term.xn + 1} 学年 · 第${term.xq + 1}学期';
    const daily = GeCourse.defaultDailyPercent;
    return GeChangeConfirmation(
      title: '从课表导入',
      summary: '将添加 $termLabel 课表中的 ${candidates.length} 门课程'
          '${skipped > 0 ? '（已跳过 $skipped 门已存在）' : ''}：',
      impact: '导入后默认平时 ${geFmt(daily)}% / 期末 ${geFmt(100 - daily)}%，'
          '点入课程即可设置分项开始计分。',
      confirmLabel: '导入 ${candidates.length} 门',
    );
  }
}

/// 从本账号当前学期课表导入。前端可只预览，也可明确提交预览中的课程。
class GeScheduleImport {
  final Future<ScheduleApplication> Function() _schedule;
  final Future<GeStore> Function() _store;

  GeScheduleImport({
    required Future<ScheduleApplication> Function() schedule,
    required Future<GeStore> Function() store,
  }) : _schedule = schedule,
       _store = store;

  /// 严格缓存模式无可用课表时返回 null；在线模式沿用课表的降级策略。
  Future<GeScheduleImportPreview?> preview({
    required DateTime now,
    bool cachedOnly = false,
  }) async {
    final term = currentSchoolTerm(now, terms: wxcalOfflineToDomain());
    final app = await _schedule();
    final schedule = cachedOnly
        ? await app.cached(term: term)
        : await app.refresh(term: term);
    if (schedule == null || (cachedOnly && schedule.isEmpty)) return null;

    final byName = <String, GeScheduleImportCandidate>{};
    for (final entry in schedule.entries) {
      final name = entry.courseName.trim();
      if (name.isEmpty || _isNoise(entry, name)) continue;
      byName.putIfAbsent(name, () => GeScheduleImportCandidate._(entry));
    }
    final courses = await (await _store()).loadCourses();
    final existing = {for (final course in courses) course.name.trim()};
    final candidates = [
      for (final item in byName.values)
        if (!existing.contains(item.name)) item,
    ];
    return GeScheduleImportPreview._(
      this,
      term: term,
      candidates: candidates,
      skipped: byName.length - candidates.length,
      fromCache: schedule.fromCache,
    );
  }

  /// 重读账本，仅追加确认过的课程，不覆盖预览期间的编辑或重复导入。
  Future<List<GeCourse>> apply(
    GeScheduleImportPreview preview, {
    required DateTime now,
  }) async {
    if (!identical(preview._owner, this)) {
      throw ArgumentError('不能提交另一导入会话的预览');
    }
    if (preview.candidates.isEmpty) return const [];
    final store = await _store();
    final added = <GeCourse>[];
    await store.editCourses((courses) {
      final existing = {for (final course in courses) course.name.trim()};
      for (final item in preview.candidates) {
        if (!existing.add(item.name)) continue;
        final course = GeCourse(
          id: const Uuid().v4(),
          name: item.name,
          courseCode: item.courseCode,
          credits: item.credits,
          note: item.note,
          createdAt: now.millisecondsSinceEpoch + added.length,
        );
        courses.add(course);
        added.add(course);
      }
    });
    return added;
  }

  static bool _isNoise(ScheduleEntry entry, String name) =>
      entry.classTimes.isEmpty &&
      (entry.courseCode.trim().isEmpty || const {
        '课程', '上课班级', '上课班级名称', '总学时', '学分', '修读性质',
        '任课教师', '选课状态', '教材', '上课时间地点', '备注',
      }.contains(name));
}
