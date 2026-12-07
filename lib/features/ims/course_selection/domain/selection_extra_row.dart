import 'package:smarter_jxufe/features/ims/course_selection/domain/data_table_page.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_format.dart';

typedef SelectionExtraRows = ({List<SelectionExtraRow> rows, int? total});

/// Empty copy applies only after a report has been read successfully.
enum SelectionExtraPage {
  timetable('没有检索到课程'),
  expansion('没有可申请扩容的教学班'),
  cancelled('没有被取消的选课');

  const SelectionExtraPage(this.emptyMessage);

  final String emptyMessage;

  static const expansionApplicationMessage =
      '这里列出可申请扩容的教学班；结果栏显示教务的审核状态与意见。'
      '提交申请请在教务系统「申请扩容」页操作。';
}

/// The visible fields shared by the timetable and expansion review views.
/// Keep the portal text even when it cannot be represented as a number.
class SelectionExtraRow {
  SelectionExtraRow.fromCells(
    Map<String, String> cells, {
    required bool timetable,
  })
    : _timetable = timetable,
      course = splitCodedName(cells['kc'] ?? ''),
      classCode = cells['skbjdm'],
      teacher = cells['rkjs'],
      time = cells['sksj'],
      place = cells['skdd'],
      enrolledText = cells['xkrs'],
      creditsText = timetable ? cells['xf'] : null,
      availableText = timetable ? cells['qdrs'] : null,
      category = timetable ? cells['kclb'] : null,
      department = timetable ? cells['cddw'] : null,
      campus = timetable ? cells['xqmc'] : null,
      weeks = timetable ? cells['qsz'] : null,
      totalHours = timetable ? cells['zongxs'] : null,
      limitText = timetable ? null : cells['xkrssx'],
      reviewStatus = timetable ? null : cells['shzt'],
      reviewOpinion = timetable ? null : cells['hfyj'];

  final bool _timetable;
  final ({String code, String name}) course;
  final String? classCode, teacher, time, place, enrolledText;
  final String? creditsText, availableText, category, department, campus, weeks,
      totalHours;
  final String? limitText, reviewStatus, reviewOpinion;

  SelectionExtraDisplay get display => SelectionExtraDisplay._(
    title: course.name.isEmpty ? '课程' : course.name,
    subtitle: [
      for (final text in [classCode, teacher, time, place])
        if (text != null && text.isNotEmpty) text,
    ].join(' · '),
    trailing: [
      if (creditsText case final String text when text.isNotEmpty) '$text 学分',
      if (limitText case final String text when text.isNotEmpty) '限选 $text',
      if (enrolledText case final String text when text.isNotEmpty) '已选 $text',
      if (availableText case final String text when text.isNotEmpty) '可选 $text',
    ].join(' · '),
    details: [
      for (final (label, value) in _timetable ? [
        ('课程类别', category),
        ('承担单位', department),
        ('开课校区', campus),
        ('周次', weeks),
        ('总学时', totalHours),
      ] : [
        ('审核状态', reviewStatus),
        ('审核意见', reviewOpinion),
      ])
        if (value != null && value.isNotEmpty) (label: label, value: value),
    ],
  );
}

/// The card text shared by the Flutter and command-line report views.
class SelectionExtraDisplay {
  const SelectionExtraDisplay._({
    required this.title,
    required this.subtitle,
    this.trailing = '',
    this.details = const [],
  });

  factory SelectionExtraDisplay.cancelled(CancelledCourse course) =>
      SelectionExtraDisplay._(
        title: course.name,
        subtitle: [
          if (course.courseCode.isNotEmpty) course.courseCode,
          if (course.credits case final credits?) '${geFmt(credits)} 学分',
          if (course.teacher.isNotEmpty) course.teacher,
          if (course.classCode.isNotEmpty) course.classCode,
        ].join(' · '),
      );

  final String title, subtitle, trailing;
  final List<({String label, String value})> details;
}
