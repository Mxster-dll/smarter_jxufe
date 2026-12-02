import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';

/// 成绩查询参数。
class GradesQueryParams {
  final String enrollYear;
  final TimeLimit timeLimit;
  final bool showRawGrade;
  final bool selectMajor;
  final bool selectMinor;
  final bool selectWeiZhuan;
  final bool onlyNotPassed;
  final String? semesterXq;
  final String? academicYear;
  final String? academicYearNext;

  const GradesQueryParams({
    required this.enrollYear,
    this.timeLimit = TimeLimit.semester,
    this.showRawGrade = false,
    this.selectMajor = true,
    this.selectMinor = true,
    this.selectWeiZhuan = true,
    this.onlyNotPassed = false,
    this.semesterXq,
    this.academicYear,
    this.academicYearNext,
  });

  /// 将成绩页与 CLI 共用的筛选映射为教务查询；学年以起始年份为准。
  factory GradesQueryParams.forSelection({
    required String enrollYear,
    required TimeLimit timeLimit,
    int? academicYear,
    String? semesterXq,
    bool showRawGrade = false,
    bool selectMajor = true,
    bool selectMinor = true,
    bool selectWeiZhuan = true,
    bool onlyNotPassed = false,
  }) => GradesQueryParams(
    enrollYear: enrollYear,
    timeLimit: timeLimit,
    showRawGrade: showRawGrade,
    selectMajor: selectMajor,
    selectMinor: selectMinor,
    selectWeiZhuan: selectWeiZhuan,
    onlyNotPassed: onlyNotPassed,
    semesterXq: timeLimit == TimeLimit.semester ? semesterXq : null,
    academicYear: timeLimit == TimeLimit.sinceEnrollment
        ? null : academicYear?.toString(),
    academicYearNext: timeLimit == TimeLimit.sinceEnrollment || academicYear == null
        ? null : (academicYear + 1).toString(),
  );

  @override
  bool operator ==(Object other) =>
      other is GradesQueryParams &&
      enrollYear == other.enrollYear &&
      timeLimit == other.timeLimit &&
      showRawGrade == other.showRawGrade &&
      selectMajor == other.selectMajor &&
      selectMinor == other.selectMinor &&
      selectWeiZhuan == other.selectWeiZhuan &&
      onlyNotPassed == other.onlyNotPassed &&
      semesterXq == other.semesterXq &&
      academicYear == other.academicYear &&
      academicYearNext == other.academicYearNext;

  @override
  int get hashCode => Object.hash(
    enrollYear,
    timeLimit,
    showRawGrade,
    selectMajor,
    selectMinor,
    selectWeiZhuan,
    onlyNotPassed,
    semesterXq,
    academicYear,
    academicYearNext,
  );
}
