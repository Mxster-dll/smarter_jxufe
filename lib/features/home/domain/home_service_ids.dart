import 'package:smarter_jxufe/features/ims/menu/domain/ims_service_titles.dart';

/// The ordered identities of the home services, shared by both frontends.
/// Titles are persisted in existing grid layouts; a rename needs migration.
enum HomeServiceId {
  ai('AI助手'),
  fillForm('填表助手'),
  curriculum(imsCurriculumTitle),
  schedule(imsScheduleTitle),
  grade(imsGradeTitle),
  graduationRequirements(imsGraduationRequirementsTitle),
  ehall('智慧江财'),
  campusAddress('学校地址'),
  campusMap('校区地图'),
  volunteer('志愿时长'),
  secondClass('第二课堂'),
  competition('学科竞赛'),
  recommendation('推免成绩'),
  competitionAward('竞赛奖励'),
  jhRead('蛟湖阅读'),
  dataCenter('数据中心'),
  electricity('宿舍电费'),
  netFee('校园网'),
  myMail('我的邮箱'),
  leave('请假'),
  aa('AA算账'),
  zongce('综合测评'),
  scoreEstimate('分数估计'),
  tice('体测成绩'),
  materials('材料库'),
  calendar('校历'),
  rules('规章制度'),
  campusWiki('江财校园百科'),
  siteNav('网站导航'),
  publicQuery('公共查询'),
  classroomFree('空闲教室'),
  courseSelection('选课'),
  chaoxing('学习通');

  const HomeServiceId(this.title);

  final String title;
}

final homeServiceTitles = List<String>.unmodifiable(
  HomeServiceId.values.map((service) => service.title),
);
