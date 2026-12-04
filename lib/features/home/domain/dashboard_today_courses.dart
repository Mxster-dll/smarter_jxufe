import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule_engine.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_board.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';

/// 今日课程条目（从课表按「今天」过滤后抽出）。
class TodayCourse {
  final String courseName;
  final int startPeriod;
  final int endPeriod;
  final String classroom;
  final String? campus;

  /// 调课标记（调 / 停 / 补）；原课表原样 = [EffectiveMark.normal]。
  final EffectiveMark mark;

  const TodayCourse({
    required this.courseName,
    required this.startPeriod,
    required this.endPeriod,
    required this.classroom,
    this.campus,
    this.mark = EffectiveMark.normal,
  });

  String get periodLabel => '$startPeriod-$endPeriod节';
}

/// Projects today exactly as the home card does, including cancelled classes.
List<TodayCourse> dashboardTodayCourses({
  required List<ScheduleEntry> entries,
  required List<Reschedule> reschedules,
  required DateTime date,
  required int? week,
  required ScheduleCalendarContext calendar,
}) {
  // 校历与教学周都拿不到（离线快照过旧等）→ 退回旧口径：只按星期过滤。
  if (week == null || week < 1) {
    final weekday = date.weekday; // 1=周一 … 7=周日
    final legacy = <TodayCourse>[];
    for (final entry in entries) {
      for (final ct in entry.classTimes) {
        if (ct.dayOfWeek.dayIndex == weekday) {
          legacy.add(
            TodayCourse(
              courseName: entry.courseName,
              startPeriod: ct.startPeriod,
              endPeriod: ct.endPeriod,
              classroom: ct.classroom,
              campus: ct.campus,
            ),
          );
        }
      }
    }
    legacy.sort((a, b) => a.startPeriod.compareTo(b.startPeriod));
    return legacy;
  }

  final classes = effectiveClassesOfDate(
    entries: entries,
    reschedules: reschedules,
    week: week,
    date: date,
    calendar: calendar,
  );
  final result = <TodayCourse>[];
  for (final c in classes) {
    // 「已调走」占位不属于今天 —— 课已经挪到别的时段了（与实况窗同口径）。
    if (c.isMovedAway) continue;
    result.add(
      TodayCourse(
        courseName: c.courseName,
        startPeriod: c.startPeriod,
        endPeriod: c.endPeriod,
        classroom: c.classroom,
        campus: c.campus,
        mark: c.mark,
      ),
    );
  }
  result.sort((a, b) => a.startPeriod.compareTo(b.startPeriod));
  return result;
}
