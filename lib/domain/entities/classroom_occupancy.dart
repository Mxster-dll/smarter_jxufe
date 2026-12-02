/// 一间教室的**整学期占用** —— 独立于教室实体（2026-10-11 立）。
///
/// ## 为什么占用不进 `ClassroomInfo`
///
/// 用户 2026-10-11 拍板：「占用是独立对象，实体当它的外键」。
/// 理由是教室在**三个来源**里出现，其中学生课表只给一个裸名字
/// （`ClassTime.classroom` = `蛟三教3101`，**没有教室码、没有容量、没有类型**）。
/// 若占用长在实体上，同一个类型就会「一半有值一半空」——
/// 课表里造出来的教室永远填不出占用。
///
/// 所以拆成两层：
/// - [ClassroomInfo]（`lib/domain/entities/classroom.dart`）= **身份 + 静态属性**；
/// - 本类 = **身份 + 占用槽**（外加只有报表才给的 `楼房`）。
///
/// ## 兼容口径（这是本次「行为零变化」的关键）
///
/// `建立` 原文里是个**平铺**类（自带 `code/name/capacity/kind` 字段）。
/// 本次改成真持有 [classroom]，同时把四个属性做成 **getter 转发** ——
/// 于是 `room.code` / `room.name` / `room.capacity` / `room.kind` 这四类读点
/// **一行都不用改**（应用侧 11 处 + 测试）。
///
/// 先例 = `features/ims/schedule/domain/live_session.dart:50` 的
/// `String get teacherName => teacherOverride ?? entry.teacherName;`（派生值走 getter）。
///
/// ⚠ **不变量**：`classroom.name` 必须非空（三来源的教室名都不为空，
/// 且下拉解析对空名回 `null`）；`classroom.code` 可空（课表来源没有教室码）。
library;

import 'classroom.dart';
import 'schedule_slot.dart';

/// 一间教室的**整学期占用**（槽来自教室课表报表）。
///
/// `slots` 为空 = 整学期都没排课（一直空闲）。
class ClassroomOccupancy {
  /// 教室身份（外键）。
  final ClassroomInfo classroom;

  /// 楼房名（报表的 `楼房` 字段优先，其次为空）。
  ///
  /// ⚠ 只有报表给这一项，**不在 [ClassroomInfo] 上** —— 课表来源没有楼房字段。
  final String building;

  final List<ScheduleSlot> slots;

  const ClassroomOccupancy({
    required this.classroom,
    this.building = '',
    this.slots = const [],
  });

  /// 教室码（来自下拉清单；只出现在报表里的教室为 `''`）。
  String get code => classroom.code;

  /// 教室名（与报表描述块的 `教室：xxx` 同字面）。
  String get name => classroom.name;

  /// 教室类型（报表的 `教室类型` 字段优先，其次取下拉名里的 `[...]`）。
  String get kind => classroom.kind;

  /// 容量（只有下拉清单里有；0 = 未知）。
  int get capacity => classroom.capacity;

  /// 与课表报表里的教室名对齐用的键。
  String get matchKey => classroom.matchKey;

  /// `蛟北区G301 · 69 座 · 公共实验室`。
  String get label => [
    name,
    if (capacity > 0) '$capacity 座',
    if (kind.isNotEmpty) kind,
  ].join(' · ');

  /// 第 [period] 节是否被占（含单双周与周次区间判定）。
  bool busyAt({
    required int week,
    required int weekday,
    required int period,
  }) {
    for (final s in slots) {
      if (s.occupies(weekday, period, week: week)) return true;
    }
    return false;
  }

  /// `[startPeriod, endPeriod]` 整段是否**全部**空闲（任一节被占即 false）。
  /// 不指定周次时，任一周的排课都算占用；不指定节次范围时查整天。
  bool freeIn({
    required int? week,
    required int weekday,
    required int? startPeriod,
    required int? endPeriod,
  }) {
    if (startPeriod != null && endPeriod != null && endPeriod < startPeriod) {
      return true;
    }
    return !slots.any((slot) =>
        slot.weekday == weekday &&
        (week == null || slot.coversWeek(week)) &&
        (startPeriod == null || slot.endPeriod >= startPeriod) &&
        (endPeriod == null || slot.startPeriod <= endPeriod));
  }

  /// 占用某格的课程名（用于「为什么这间不行」）。
  String occupyingCourse({
    required int week,
    required int weekday,
    required int period,
  }) {
    for (final s in slots) {
      if (s.occupies(weekday, period, week: week)) return s.courseName;
    }
    return '';
  }

  @override
  String toString() => 'ClassroomOccupancy($name, ${slots.length} 槽)';
}
