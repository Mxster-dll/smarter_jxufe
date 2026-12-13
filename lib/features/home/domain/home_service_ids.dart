import 'package:smarter_jxufe/features/ims/menu/domain/ims_service_titles.dart';

/// The ordered identities of the home services, shared by both frontends.
/// Titles are persisted in existing grid layouts; a rename needs migration.
enum HomeServiceId {
  ai('AI助手', 'ai'),
  fillForm('填表助手', 'fillForm'),
  curriculum(imsCurriculumTitle, 'curriculum'),
  schedule(imsScheduleTitle, 'schedule'),
  grade(imsGradeTitle, 'grades'),
  graduationRequirements(imsGraduationRequirementsTitle, 'graduationRequirements'),
  ehall('智慧江财', null),
  campusAddress('学校地址', 'campusAddress'),
  campusMap('校区地图', 'campusMap'),
  volunteer('志愿时长', 'volunteer'),
  secondClass('第二课堂', 'secondClass'),
  competition('学科竞赛', 'competition'),
  recommendation('推免成绩', 'recommendation'),
  competitionAward('竞赛奖励', 'competitionAward'),
  jhRead('蛟湖阅读', 'jhRead'),
  dataCenter('数据中心', 'dataCenter'),
  electricity('宿舍电费', 'electricity'),
  netFee('校园网', 'netFee'),
  myMail('我的邮箱', 'myMail'),
  leave('请假', 'leave'),
  aa('AA算账', 'aa'),
  zongce('综合测评', 'zongce'),
  scoreEstimate('分数估计', 'scoreEstimate'),
  tice('体测成绩', 'tice'),
  materials('材料库', 'materials'),
  calendar('校历', 'calendar'),
  rules('规章制度', 'rules'),
  campusWiki('江财校园百科', 'campusWiki'),
  siteNav('网站导航', 'siteNav'),
  publicQuery('公共查询', 'publicQuery'),
  classroomFree('空闲教室', 'classroomFree'),
  courseSelection('选课', 'courseSelection'),
  chaoxing('学习通', 'chaoxing');

  const HomeServiceId(this.title, this.desktopPageId);

  final String title;

  /// Stable Windows navigation ID. Null explicitly excludes desktop opening.
  final String? desktopPageId;
}

final homeServiceTitles = List<String>.unmodifiable(
  HomeServiceId.values.map((service) => service.title),
);
