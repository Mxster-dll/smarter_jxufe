import 'package:smarter_jxufe/features/ims/course_selection/domain/data_table_page.dart';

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
    : course = splitCodedName(cells['kc'] ?? ''),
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

  final ({String code, String name}) course;
  final String? classCode, teacher, time, place, enrolledText;
  final String? creditsText, availableText, category, department, campus, weeks,
      totalHours;
  final String? limitText, reviewStatus, reviewOpinion;
}
