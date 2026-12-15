/// 学习通「签到」记录模型（只读）。
///
/// 课程统计列表一次返回活动与个人状态；旧活动清单/详情页仍兼容历史缓存。
/// `userStatus` 是个人状态，`status` 是活动状态，两者必须分别保存。
library;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';

/// 一次签到活动的「我的状态」。
///
/// 码值字典出自站方 `dealSignStatus`：`0/null 缺勤(未参与) / 1 已签 / 2 代签 / 4 请假 / 5 缺勤 /
/// 7 病假 / 8 事假 / 9 迟到 / 10 早退 / 11 签到已过期 / 12 公假`。统计列表与详情文案共用状态类别。
enum ChaoxingSignStatus {
  unsigned('未签'),
  absentNotParticipating('缺勤(未参与)'),
  signed('已签'),
  proxy('代签'),
  leave('请假'),
  absent('缺勤'),
  sickLeave('病假'),
  personalLeave('事假'),
  late('迟到'),
  earlyLeave('早退'),
  expired('签到已过期'),
  publicLeave('公假'),

  /// 还没查过 / 查了但认不出（界面要说「状态未知」，别说成「未签」）。
  unknown('');

  const ChaoxingSignStatus(this.label);

  final String label;

  /// 计入「已签」的档（代签也算签到了）。
  bool get isSigned => this == signed || this == proxy;

  /// 计入「没签上」的档（未签 / 缺勤 / 已过期）。
  bool get isAbsent => this == unsigned || this == absentNotParticipating ||
      this == absent || this == expired;

  /// 状态是否已确认（[unknown] = 还没查或认不出）。
  bool get isKnown => this != unknown;

  /// 码值 → 状态（[code] 为 null / 认不出时给 [unknown]）。
  static ChaoxingSignStatus fromCode(Object? code) {
    final n = code is num
        ? code.isFinite && code == code.roundToDouble() ? code.toInt() : null
        : int.tryParse('${code ?? ''}');
    return switch (n) {
      0 => unsigned,
      1 => signed,
      2 => proxy,
      4 => leave,
      5 => absent,
      7 => sickLeave,
      8 => personalLeave,
      9 => late,
      10 => earlyLeave,
      11 => expired,
      12 => publicLeave,
      _ => unknown,
    };
  }

  /// 统计页 `dealSignStatus` 对0/null/空值的原站显示（假），只用于统计列表解析。
  static ChaoxingSignStatus fromStatisticsCode(Object? code) {
    if (code == null || code == false || code == 0 || code == '0' || code == '') {
      return absentNotParticipating;
    }
    return fromCode(code);
  }

  /// 详情页文案 → 状态（「签到成功」是实测真值；其余按同族措辞兜）。
  static ChaoxingSignStatus fromText(String text) {
    final t = text.trim();
    if (t.isEmpty) return unknown;
    // ⚠ 顺序要紧：「未签到」含子串「签到」，「签到已过期」含「签到」。
    for (final pair in const [
      ('未签', unsigned),
      ('缺勤(未参与)', absentNotParticipating),
      ('缺勤', absent),
      ('签到已过期', expired),
      ('已过期', expired),
      ('迟到', late),
      ('早退', earlyLeave),
      ('公假', publicLeave),
      ('病假', sickLeave),
      ('事假', personalLeave),
      ('请假', leave),
      ('代签', proxy),
      ('签到成功', signed),
      ('已签到', signed),
      ('已签', signed),
      ('签到', signed),
    ]) {
      if (t.contains(pair.$1)) return pair.$2;
    }
    return unknown;
  }
}

/// 签到活动的 `activeType`（站方常量：`2` = 签到；选人 / 抢答 / 投票等是别的值）。
const int chaoxingSignActiveType = 2;

/// 一次签到活动。
class ChaoxingSign {
  const ChaoxingSign({
    required this.activeId,
    required this.courseId,
    this.classId = '',
    this.courseName = '',
    this.typeName = '',
    this.startAt,
    this.endAt,
    this.attendCount = 0,
    this.status = ChaoxingSignStatus.unknown,
    this.signedAt,
    this.statusLoaded = false,
    this.activityStatus,
  });

  /// 活动 id（`activeId`，13 位数字）。
  final String activeId;

  final String courseId;

  /// 班级 id（清单里的 `clazzid`）—— 取详情（我的状态）时要原样带上。
  final String classId;

  final String courseName;

  /// 站方给的类型名（`二维码签到` / `手势签到` / `位置签到` / `拍照签到` …）。
  final String typeName;

  /// 活动开始 / 结束时刻（清单里的 `starttimeStr` / `endtimeStr`）。
  final DateTime? startAt;
  final DateTime? endAt;

  /// 参与人数（清单里的 `attendNum`，是**全班**的签到人数，不是我的）。
  final int attendCount;

  /// 我的状态（统计列表给出；缺失或无法识别时保持unknown）。
  final ChaoxingSignStatus status;

  /// 我的签到时刻（详情页 `#st`；只有签上了才有）。
  final DateTime? signedAt;

  /// 是否已读取并识别个人状态（统计列表或旧详情）；false不等于未签。
  final bool statusLoaded;

  /// 快照已有可展示的个人状态，不必再补读单条详情。
  bool get hasKnownStatus => statusLoaded && status.isKnown;

  /// 活动状态，2为结束、1为进行中；旧缓存/未识别值保留时间语义。
  final int? activityStatus;

  /// 唯一键（跨课不会撞：`activeId` 本身全局唯一，带上 `courseId` 便于按课过滤）。
  String get key => '$courseId/$activeId';

  /// 旧快照可能没有班级编号；有编号时不得混入同课的其他班级。
  bool belongsToCourse(ChaoxingCourse course) =>
      courseId == course.courseId && (classId.isEmpty || classId == course.classId);

  /// 这门课里这一次签到现在还在进行中。
  bool isOpenAt(DateTime now) {
    if (activityStatus == 2) return false;
    if (activityStatus == 1) {
      final start = startAt;
      return start == null || !now.isBefore(start);
    }
    final end = endAt;
    if (end != null) return !now.isAfter(end);
    final start = startAt;
    return start != null && !now.isBefore(start);
  }

  /// 时长文案（`45 秒` / `8 分钟` / `1 小时 20 分`）。
  String? get durationText {
    final s = startAt, e = endAt;
    if (s == null || e == null) return null;
    final d = e.difference(s);
    if (d.inMinutes < 1) return '${d.inSeconds} 秒';
    if (d.inHours < 1) return '${d.inMinutes} 分钟';
    final rest = d.inMinutes % 60;
    return rest == 0 ? '${d.inHours} 小时' : '${d.inHours} 小时 $rest 分';
  }

  ChaoxingSign copyWith({
    String? courseName,
    String? typeName,
    DateTime? startAt,
    DateTime? endAt,
    int? attendCount,
    ChaoxingSignStatus? status,
    DateTime? signedAt,
    bool? statusLoaded,
    int? activityStatus,
  }) => ChaoxingSign(
    activeId: activeId,
    courseId: courseId,
    classId: classId,
    courseName: courseName ?? this.courseName,
    typeName: typeName ?? this.typeName,
    startAt: startAt ?? this.startAt,
    endAt: endAt ?? this.endAt,
    attendCount: attendCount ?? this.attendCount,
    status: status ?? this.status,
    signedAt: signedAt ?? this.signedAt,
    statusLoaded: statusLoaded ?? this.statusLoaded,
    activityStatus: activityStatus ?? this.activityStatus,
  );

  Map<String, dynamic> toJson() => {
    'activeId': activeId,
    'courseId': courseId,
    'classId': classId,
    'courseName': courseName,
    'typeName': typeName,
    'startAt': startAt?.toIso8601String(),
    'endAt': endAt?.toIso8601String(),
    'attendCount': attendCount,
    'status': status.name,
    'signedAt': signedAt?.toIso8601String(),
    'statusLoaded': statusLoaded,
    'activityStatus': activityStatus,
  };

  /// 容错解析（旧缓存没有的字段一律走默认值）。
  factory ChaoxingSign.fromJson(Map<String, dynamic> json) {
    final statusName = _str(json['status']);
    return ChaoxingSign(
      activeId: _str(json['activeId']),
      courseId: _str(json['courseId']),
      classId: _str(json['classId']),
      courseName: _str(json['courseName']),
      typeName: _str(json['typeName']),
      startAt: _date(json['startAt']),
      endAt: _date(json['endAt']),
      attendCount: _int(json['attendCount']),
      status: ChaoxingSignStatus.values.firstWhere(
        (s) => s.name == statusName,
        orElse: () => ChaoxingSignStatus.unknown,
      ),
      signedAt: _date(json['signedAt']),
      statusLoaded: json['statusLoaded'] == true,
      activityStatus: _nullableInt(json['activityStatus']),
    );
  }

  static String _str(Object? v) => v == null ? '' : '$v';

  static int? _nullableInt(Object? v) {
    if (v is num) return v.isFinite && v == v.roundToDouble() ? v.toInt() : null;
    return int.tryParse('${v ?? ''}');
  }

  static int _int(Object? v) {
    if (v is num) return v.toInt();
    return int.tryParse('${v ?? ''}') ?? 0;
  }

  static DateTime? _date(Object? v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse('$v');
  }
}
