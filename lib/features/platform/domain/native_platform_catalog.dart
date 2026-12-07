import 'package:smarter_jxufe/features/ims/menu/domain/ims_service_titles.dart';

/// Native destinations shown by the app's platform picker. This is not the
/// catalog of remote services embedded in the ehall WebView.
enum NativePlatform {
  ims('ims', '教学信息服务', 'IMS 教务管理系统'),
  comprehensive('comprehensive', '综合管理服务平台', '志愿服务时长等'),
  dataCenter('data-center', '数据中心', '学业成绩 · 消费 · 图书 · 校园卡全景');

  const NativePlatform(this.id, this.title, this.subtitle);

  static const pickerTitle = '智慧江财';
  static const pickerPrompt = '请选择服务平台';

  final String id;
  final String title;
  final String subtitle;
}

enum ImsMenuEntry {
  curriculum(imsCurriculumTitle, '查看专业培养方案与教学计划'),
  schedule(imsScheduleTitle, '查看本学期课程安排'),
  grade(imsGradeTitle, '查看各学期考试成绩'),
  graduationRequirements(imsGraduationRequirementsTitle, '查看毕业学分要求'),
  studentInfo('我的', '查看个人信息与学籍状态');

  const ImsMenuEntry(this.title, this.subtitle);

  final String title;
  final String subtitle;
}

enum ComprehensiveMenuEntry {
  volunteer('志愿时长', '查看学生志愿活动时长统计'),
  secondClass('第二课堂', '成绩单与学分预警 · 毕业达标进度'),
  jhRead('蛟湖阅读', '蛟湖阅读考核记录 · 入馆学习与借阅达标');

  const ComprehensiveMenuEntry(this.title, this.subtitle);

  final String title;
  final String subtitle;
}
