/// 一次上课占用（一个班 / 一位教师 / 一间教室 / 一门课的一条时间安排）。
///
/// ## 为什么住在 `lib/domain/`（2026-10-11 立）
///
/// 原文在 `lib/features/ims/public_query/domain/free_time.dart`，本次上提到实体层，
/// 理由是它已经被**三类实体**共用：
/// - 教室占用（`ClassroomOccupancy.slots`）；
/// - 「我的课表」（`lib/features/ai/tools/my_schedule_data.dart` 的 `MyScheduleSlots`）；
/// - 公共查询的「多班对照找无课时间」。
///
/// 它只依赖 [WeekParity]（同目录），**不碰 IO、不碰 Flutter**。
///
/// ⚠ **本次只做「搬 + 留转发」**：`free_time.dart` 仍在原处 `export` 本文件，
/// 所以既有的 `import '.../free_time.dart';` 一处都不用改。
///
/// ⚠ **「课表 `ClassTime` → 占用槽」的转换不在本类里**：`ClassTime` 属于
/// `features/ims/schedule/`，而实体层只许依赖 `lib/domain/` 内部。
/// 转换留在 feature 侧 —— `free_time.dart` 的 `scheduleSlotOfClassTime` /
/// `slotsFromClassTimes`（本类原文里的 `fromClassTime` 工厂已随之搬走）。
library;

import 'week_parity.dart';

/// 一次上课占用（一个班、一门课的一条时间安排）。
class ScheduleSlot {
  /// 星期，1 = 周一 … 7 = 周日。
  final int weekday;

  /// 起始节次、结束节次（含），1 起。
  final int startPeriod;
  final int endPeriod;

  /// 生效周次区间（含），1 起。
  final int startWeek;
  final int endWeek;

  /// 单双周。教务「1-16周(单)」这类安排必须带上，否则第 2 周会被误判成占用。
  final WeekParity parity;

  /// 展示用：课程名 / 归属（班级、教师、教室…）。
  final String courseName;
  final String owner;

  const ScheduleSlot({
    required this.weekday,
    required this.startPeriod,
    required this.endPeriod,
    this.startWeek = 1,
    this.endWeek = 30,
    this.parity = WeekParity.every,
    this.courseName = '',
    this.owner = '',
  });

  /// 该槽在第 [week] 教学周是否生效（含单双周判定）。
  bool coversWeek(int week) {
    if (week < startWeek || week > endWeek) return false;
    return switch (parity) {
      WeekParity.every => true,
      WeekParity.odd => week.isOdd,
      WeekParity.even => week.isEven,
    };
  }

  /// 该槽在第 [week] 周的星期 [weekday]、第 [period] 节是否占用。
  bool occupies(int weekday, int period, {required int week}) =>
      this.weekday == weekday &&
      coversWeek(week) &&
      period >= startPeriod &&
      period <= endPeriod;

  @override
  String toString() =>
      'ScheduleSlot(周$weekday $startPeriod-$endPeriod 节, '
      '$startWeek-$endWeek 周${parity.displayName}, $owner/$courseName)';
}
