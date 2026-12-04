import 'package:smarter_jxufe/features/score_estimate/domain/ge_format.dart';

import 'selection_models.dart';
import 'selection_parsers.dart' show CourseSection;

/// GUI 确认弹窗和 CLI 预览共用的核对内容，不授予写入权限。
class SelectionConfirmation {
  SelectionConfirmation._(this.courseLabel, List<String> details, {
    required this.title,
    required this.acknowledgement,
    this.notices = const [],
  }) : details = List.unmodifiable(details);

  factory SelectionConfirmation.submit({
    required OptionalCourse course,
    required CourseSection section,
    required bool buyBook,
  }) => SelectionConfirmation._('${course.name}（${course.courseCode}）', [
    '教学班：${section.classCode}',
    if (section.teacher.isNotEmpty) '任课教师：${section.teacher}',
    if (section.timePlace.isNotEmpty) '上课时间地点：${section.timePlace}',
    '购买教材：${buyBook ? '是' : '否'}',
  ], title: '确认选课',
    acknowledgement: '我已核对：要选的是《${course.name}》· 教学班 ${section.classCode}',
  );

  factory SelectionConfirmation.drop({
    required SelectedCourse course,
    required String termLabel,
  }) => SelectionConfirmation._('${course.name}（${course.courseCode}）', [
    '学期：$termLabel',
    if (course.teacher.isNotEmpty) '任课教师：${course.teacher}',
    if (course.credits case final credits?) '学分：${geFmt(credits)}',
    if (course.timePlace.isNotEmpty) '上课时间地点：${course.timePlace}',
    '退选码（提交给教务）：${course.itemCode}',
  ], title: '退选这一门课？',
    acknowledgement: '我已核对：要退选的是《${course.name}》',
    notices: const [
      '以上信息取自刚刚重新读取的选课结果。',
      '退选后需要重新选课才能恢复。',
    ],
  );

  final String title;
  final String courseLabel;
  final List<String> details;
  final List<String> notices;
  final String acknowledgement;

  Map<String, Object> toJson() => {
    'title': title,
    'courseLabel': courseLabel,
    'details': details,
    'notices': notices,
    'acknowledgement': acknowledgement,
  };
}
