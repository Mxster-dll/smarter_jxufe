import 'class_time.dart';
import 'package:smarter_jxufe/domain/entities/teacher.dart';

/// 课表条目 —— 对应教务系统课表 HTML 中的一行
///
/// 包含：上课班级信息、课程信息、任课教师、选课状态、教材信息、
/// 以及从"上课时间地点"解析出的多次上课安排
class ScheduleEntry {
  /// 上课班级代码，如 "001567-056"
  final String classCode;

  /// 上课班级名称，如 "主干+"
  final String className;

  /// 课程代码，如 "1004600282"
  final String courseCode;

  /// 课程名称，如 "大学英语II"
  final String courseName;

  /// 总学时
  final int totalHours;

  /// 学分
  final double credits;

  /// 修读性质，如 "初修"
  final String studyNature;

  /// 任课教师（工号 + 姓名）。
  ///
  /// 2026-10-11 由 `teacherCode` / `teacherName` **两个 String 字段**合成一个实体
  /// （口径见 `lib/domain/entities/teacher.dart`）。便利读法 [teacherCode] /
  /// [teacherName] 仍是 getter，所以既有读点几乎不用改。
  final Teacher teacher;

  /// 选课状态，如 "选中"
  final String selectionStatus;

  /// 是否外年级/专业选课
  final bool isCrossMajor;

  /// 是否有教材
  final bool hasTextbook;

  /// 上课时间地点列表（一门课可能有多个上课时段）
  final List<ClassTime> classTimes;

  /// 备注
  final String? remark;

  const ScheduleEntry({
    required this.classCode,
    required this.className,
    required this.courseCode,
    required this.courseName,
    required this.totalHours,
    required this.credits,
    required this.studyNature,
    required this.teacher,
    required this.selectionStatus,
    required this.isCrossMajor,
    required this.hasTextbook,
    required this.classTimes,
    this.remark,
  });

  /// 任课教师工号（`teacher.code` 的转发；没工号时为 `''`）。
  String get teacherCode => teacher.code;

  /// 任课教师姓名（`teacher.name` 的转发）。
  String get teacherName => teacher.name;

  Map<String, dynamic> toJson() => {
    'classCode': classCode,
    'className': className,
    'courseCode': courseCode,
    'courseName': courseName,
    'totalHours': totalHours,
    'credits': credits,
    'studyNature': studyNature,
    'teacher': {'code': teacher.code, 'name': teacher.name},
    'selectionStatus': selectionStatus,
    'isCrossMajor': isCrossMajor,
    'hasTextbook': hasTextbook,
    'classTimes': classTimes.map((c) => c.toJson()).toList(),
    'remark': remark,
  };

  /// 容错解析：课程名缺失或类型不符时返回 null（旧缓存不得导致崩溃）。
  ///
  /// ⚠ **教师要认三种历史形状**（课表缓存是 JSON 串进 Hive，用户手里有旧存档）：
  /// 1. 新形状：`teacher: {code, name}`；
  /// 2. 旧形状：平铺的 `teacherCode` / `teacherName`（2026-10-11 之前写的）；
  /// 3. 混杂：只有其中一个键。
  ///
  /// **必须都认** —— `str()` 对缺键回 `''`，不报错、不崩，
  /// 于是旧存档会「教师静默变空」，而且没人会发现。
  static ScheduleEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final courseName = raw['courseName'];
    if (courseName is! String || courseName.isEmpty) return null;

    final classTimes = <ClassTime>[];
    final rawTimes = raw['classTimes'];
    if (rawTimes is List) {
      for (final item in rawTimes) {
        final ct = ClassTime.fromJson(item);
        if (ct != null) classTimes.add(ct);
      }
    }

    String str(String key) => raw[key] is String ? raw[key] as String : '';
    num numOf(String key) => raw[key] is num ? raw[key] as num : 0;
    bool boolOf(String key) => raw[key] == true;

    return ScheduleEntry(
      classCode: str('classCode'),
      className: str('className'),
      courseCode: str('courseCode'),
      courseName: courseName,
      totalHours: numOf('totalHours').toInt(),
      credits: numOf('credits').toDouble(),
      studyNature: str('studyNature'),
      teacher: _teacherFromJson(raw),
      selectionStatus: str('selectionStatus'),
      isCrossMajor: boolOf('isCrossMajor'),
      hasTextbook: boolOf('hasTextbook'),
      classTimes: classTimes,
      remark: raw['remark'] is String ? raw['remark'] as String : null,
    );
  }

  /// 教师的三种历史形状 → [Teacher]（见 [fromJson] 的说明）。
  static Teacher _teacherFromJson(Map<dynamic, dynamic> raw) {
    final nested = raw['teacher'];
    if (nested is Map) {
      final code = nested['code'];
      final name = nested['name'];
      return Teacher(
        code: code is String ? code : '',
        name: name is String ? name : '',
      );
    }
    final oldCode = raw['teacherCode'];
    final oldName = raw['teacherName'];
    return Teacher(
      code: oldCode is String ? oldCode : '',
      name: oldName is String ? oldName : '',
    );
  }

  @override
  String toString() =>
      'ScheduleEntry($courseCode $courseName | ${classTimes.length} sessions)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduleEntry &&
          classCode == other.classCode &&
          courseCode == other.courseCode;

  @override
  int get hashCode => Object.hash(classCode, courseCode);
}
