/// 首页服务目录 —— 宫格视图与左侧导航栏视图**共用同一份条目表**。
///
/// 历史：条目原本写在 `home_screen.dart` 的私有 `_items(context)` 里，强调色存在
/// 文件顶层的 `const _tileColors`，两者按**索引**对齐（AGENTS.md §3 的铁律：
/// 增删磁贴必须同步增删色表，否则后面所有磁贴错色）。
/// 2026-09-15 起强调色随条目一起定义（[HomeServiceEntry.accent]），
/// 索引对齐这条约定**作废** —— 侧栏要按分组重排，索引本来就会变。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/aa/presentation/aa_screen.dart';
import 'package:smarter_jxufe/features/campus_address/presentation/campus_address_screen.dart';
import 'package:smarter_jxufe/features/campus_address/presentation/campus_map_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_screen.dart';
import 'package:smarter_jxufe/features/competition_award/presentation/competition_award_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/competition_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/jh_read_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/second_class_credit_screen.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/volunteer_hours_screen.dart';
import 'package:smarter_jxufe/features/data_center/presentation/data_center_screen.dart';
import 'package:smarter_jxufe/features/ehall/presentation/ehall_screen.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_screen.dart';
import 'package:smarter_jxufe/features/fill_form/presentation/fill_form_screen.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/course_selection_screen.dart';
import 'package:smarter_jxufe/features/ims/menu/domain/ims_tab.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/ims/public_query/presentation/classroom_free_screen.dart';
import 'package:smarter_jxufe/features/ims/public_query/presentation/public_query_screen.dart';
import 'package:smarter_jxufe/features/ims/splash/presentation/ims_splash_screen.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_screen.dart';
import 'package:smarter_jxufe/features/materials/presentation/materials_screen.dart';
import 'package:smarter_jxufe/features/my_mail/presentation/my_mail_screen.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_screen.dart';
import 'package:smarter_jxufe/features/ai/presentation/ai_chat_screen.dart';
import 'package:smarter_jxufe/features/campus_wiki/presentation/campus_wiki_screen.dart';
import 'package:smarter_jxufe/features/rules/presentation/rules_home_screen.dart';
import 'package:smarter_jxufe/features/recommendation/presentation/recommendation_screen.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/school_calendar_screen.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/score_estimate_screen.dart';
import 'package:smarter_jxufe/features/site_nav/presentation/site_nav_screen.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_screen.dart';
import 'package:smarter_jxufe/features/zongce/presentation/zongce_screen.dart';

/// 服务分组（只用于**左侧导航栏视图**的排版；宫格视图平铺不分节）。
///
/// 枚举顺序 = 侧栏里的分组顺序。
enum HomeServiceGroup {
  ims('教务系统'),
  study('学习与测评'),
  campus('校园生活'),
  info('数据与信息'),
  /// 填表助手**自成一组**（用户 2026-10-07：「这个填材料的功能应该独立出来」，
  /// 对「放哪个分组」的回答就是「独立」）—— 侧栏里单列一节，不塞进上面任何一组。
  fillForm('评优评先');

  const HomeServiceGroup(this.title);

  /// 侧栏里的分组标题。
  final String title;
}

/// 一条服务入口。
class HomeServiceEntry {
  final IconData icon;
  final String title;
  final String subtitle;

  /// 所属分组（侧栏分组用）。
  final HomeServiceGroup group;

  /// 磁贴 / 侧栏图标的强调色（原来按索引取自 `_tileColors`）。
  final Color accent;

  /// 功能页构造器。
  ///
  /// 宫格视图（`onTap` → push 整页）与**左侧导航栏视图的右侧内嵌面板**
  /// （`HomeDetailPane` 把它装进面板自己的 Navigator）共用这一个入口
  /// —— 用户 2026-09-15 裁定第 2 条：点侧栏不再跳转整页。
  final Widget Function() builder;

  /// 宫格视图的点击行为（push 整页）。
  final VoidCallback onTap;

  const HomeServiceEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.group,
    required this.accent,
    required this.builder,
    required this.onTap,
  });
}

/// 全部服务入口（顺序 = 宫格里的铺排顺序；侧栏按 [HomeServiceGroup] 重排）。
///
/// [push] 由调用方给（页面用 `Navigator.of(context).push`，测试可注入记录器）。
///
/// [brightness] 决定每条 [HomeServiceEntry.accent] 取浅色档还是深色档
/// （`FeatureColors.forBrightness`，深色下自动提亮）；**带默认值**，老调用点
/// （含 `test/home_service_grid_test.dart` 等）不传也能编译，且浅色结果逐值不变。
List<HomeServiceEntry> homeServiceEntries({
  required void Function(Widget screen) push,
  Brightness brightness = Brightness.light,
}) => [
  for (final page in _homeServices(brightness))
    HomeServiceEntry(
      icon: page.icon,
      title: page.title,
      subtitle: page.subtitle,
      group: page.group,
      accent: page.accent,
      builder: page.builder,
      onTap: () => push(page.builder()),
    ),
];

/// GUI assembly uses the same destinations as the grid and sidebar, without
/// needing a grid click callback. IDs are part of the Windows CLI contract.
Map<String, ({String label, ServiceScreenBuilder builder})> homeDesktopPages() => {
  for (final page in _homeServices(Brightness.light))
    ?page.desktopPageId: (label: page.title, builder: page.builder),
};

typedef _HomeService = ({
  String? desktopPageId,
  IconData icon,
  String title,
  String subtitle,
  HomeServiceGroup group,
  Color accent,
  ServiceScreenBuilder builder,
});

List<_HomeService> _homeServices(Brightness brightness) {
  final f = FeatureColors.forBrightness(brightness);
  Widget imsTab(ImsTab tab) => ImsSplashScreen(initialTab: tab);

  _HomeService entry(
    HomeServiceId service,
    // Null means the desktop bridge must not open this page by ID.
    String? desktopPageId,
    IconData icon,
    String subtitle,
    HomeServiceGroup group,
    Color accent,
    ServiceScreenBuilder screen,
  ) => (
    desktopPageId: desktopPageId,
    icon: icon,
    title: service.title,
    subtitle: subtitle,
    group: group,
    accent: accent,
    builder: screen,
  );

  _HomeService build(HomeServiceId service) => switch (service) {
    // 内置 AI 助手（用户 2026-09-19 立项）：**宫格第一格**。
    //
    // ⚠ 2026-10-11 改：侧栏那一侧**不再固定**了 —— 用户原话
    // 「把 ai 功能从顶部移动到底部固定区」+「侧边栏顶部不留 AI 了」，
    // 于是 2026-09-19 那条「AI 助手在侧边栏放到和"数据一览"下方紧贴」作废，
    // 本条目也不再固定到侧栏顶部（那个标志位连同取用函数一并删除）。
    // 它现在由 `home_screen` 底部固定区的**第一行**打开（在右栏内嵌）。
    // **宫格不动**（用户明确「对宫格不动」）：仍按目录顺序排第一格。
    HomeServiceId.ai => entry(
      service,
      kServiceAi,
      Icons.auto_awesome_outlined,
      '用对话查成绩 / 课表 / 校规，也能改设置',
      HomeServiceGroup.info,
      f.cardAccent,
      () => const AiChatScreen(),
    ),
    // 填表助手（用户 2026-10-07 从材料库里**独立**出来）：宫格排第 2 格
    // （不抢 AI 助手 2026-09-19 定下的第一格），侧栏自成一组「评优评先」。
    HomeServiceId.fillForm => entry(
      service,
      'fillForm',
      Icons.assignment_turned_in_outlined,
      '上传学校下发的 docx · 自动识别待填项并填好',
      HomeServiceGroup.fillForm,
      f.fillForm,
      () => const FillFormScreen(),
    ),
    HomeServiceId.curriculum => entry(
      service,
      'curriculum',
      ImsTab.curriculum.icon,
      ImsTab.curriculum.subtitle,
      HomeServiceGroup.ims,
      f.curriculum,
      () => imsTab(ImsTab.curriculum),
    ),
    HomeServiceId.schedule => entry(
      service,
      'schedule',
      ImsTab.schedule.icon,
      ImsTab.schedule.subtitle,
      HomeServiceGroup.ims,
      f.schedule,
      () => imsTab(ImsTab.schedule),
    ),
    HomeServiceId.grade => entry(
      service,
      kServiceGrades,
      ImsTab.grade.icon,
      ImsTab.grade.subtitle,
      HomeServiceGroup.ims,
      f.grade,
      () => imsTab(ImsTab.grade),
    ),
    HomeServiceId.graduationRequirements => entry(
      service,
      'graduationRequirements',
      ImsTab.graduationRequirements.icon,
      ImsTab.graduationRequirements.subtitle,
      HomeServiceGroup.ims,
      f.graduation,
      () => imsTab(ImsTab.graduationRequirements),
    ),
    // 「我的」不在宫格里（用户 2026-09-11 裁定）——入口 = 顶栏右上角头像。
    // 智慧江财（ehall 综合服务门户）（用户 2026-10-08 立项：「我希望内置一个 webview，
    // 用于加载原生网页：http://ehall.jxufe.edu.cn/，但是支持直接复用当前项目里的
    // 登录 cookie」）—— 全应用**第一个带登录态的内嵌网页**：把统一认证的 TGC 写进
    // 内嵌浏览器的 Cookie 罐，页面直接是已登录门户（口径与实测链见 docs/agents/40）。
    // 排位：紧接四枚教务磁贴之后 —— 它是教务 / 学工 / 后勤 / 图书馆的总入口，
    // 「门户」挨着「教务」最符合找东西的顺序。
    HomeServiceId.ehall => entry(
      service,
      null,
      Icons.apps_outlined,
      '综合服务门户 · 复用统一认证登录态直接进',
      HomeServiceGroup.campus,
      f.ehall,
      () => const EhallScreen(),
    ),
    HomeServiceId.campusAddress => entry(
      service,
      'campusAddress',
      Icons.place_outlined,
      '四校区地址与邮编一览',
      HomeServiceGroup.campus,
      f.campus,
      () => const CampusAddressScreen(),
    ),
    HomeServiceId.campusMap => entry(
      service,
      'campusMap',
      Icons.map_outlined,
      '官网四校区地图与交通示意图',
      HomeServiceGroup.campus,
      f.campusMap,
      () => const CampusMapScreen(),
    ),
    HomeServiceId.volunteer => entry(
      service,
      'volunteer',
      Icons.volunteer_activism,
      '查看学生志愿活动时长统计',
      HomeServiceGroup.campus,
      f.volunteer,
      () => const VolunteerHoursScreen(),
    ),
    HomeServiceId.secondClass => entry(
      service,
      'secondClass',
      Icons.school_outlined,
      '成绩单与学分预警 · 毕业达标进度',
      HomeServiceGroup.study,
      f.secondClass,
      () => const SecondClassCreditScreen(),
    ),
    HomeServiceId.competition => entry(
      service,
      'competition',
      Icons.emoji_events_outlined,
      '竞赛申请与公示 · 证书上传 · 团队报名',
      HomeServiceGroup.study,
      f.competition,
      () => const CompetitionScreen(),
    ),
    HomeServiceId.recommendation => entry(
      service,
      'recommendation',
      Icons.flight_takeoff,
      '推免加权 + 附加分测算 · 加分项取自规章制度',
      HomeServiceGroup.study,
      f.recommendation,
      () => const RecommendationScreen(),
    ),
    HomeServiceId.competitionAward => entry(
      service,
      'competitionAward',
      Icons.military_tech_outlined,
      '学科竞赛目录与奖励标准 · 手选时间范围合计',
      HomeServiceGroup.study,
      f.competitionAward,
      () => const CompetitionAwardScreen(),
    ),
    HomeServiceId.jhRead => entry(
      service,
      'jhRead',
      Icons.auto_stories_outlined,
      '阅读学分四部分进度 · 入馆教育与借阅达标',
      HomeServiceGroup.study,
      f.jhRead,
      () => const JhReadScreen(),
    ),
    HomeServiceId.dataCenter => entry(
      service,
      kServiceDataCenter,
      Icons.insights,
      '学业成绩 · 消费 · 图书 · 校园卡全景',
      HomeServiceGroup.info,
      f.dataCenter,
      () => const DataCenterScreen(),
    ),
    HomeServiceId.electricity => entry(
      service,
      'electricity',
      Icons.electrical_services,
      '选择宿舍查询剩余电量 · 未绑定可一键绑定',
      HomeServiceGroup.campus,
      f.electricity,
      () => const ElectricityScreen(),
    ),
    HomeServiceId.netFee => entry(
      service,
      'netFee',
      Icons.wifi_outlined,
      '余额充值 · 网络服务',
      HomeServiceGroup.campus,
      f.netFee,
      () => const NetFeeScreen(),
    ),
    HomeServiceId.myMail => entry(
      service,
      'myMail',
      Icons.mark_email_read_outlined,
      '学校学生邮箱账号与初始密码 · 一键复制',
      HomeServiceGroup.campus,
      f.myMail,
      () => const MyMailScreen(),
    ),
    HomeServiceId.leave => entry(
      service,
      'leave',
      Icons.event_note_outlined,
      '学生请假申请记录 · 审批进度查看',
      HomeServiceGroup.campus,
      f.leave,
      () => const LeaveScreen(),
    ),
    // AA 算账（用户 2026-09-19 立项）：纯本地记账，与教务无关，归「校园生活」。
    HomeServiceId.aa => entry(
      service,
      'aa',
      Icons.receipt_long_outlined,
      '聚餐 / 出行分摊 · 自动算出谁该给谁转多少钱',
      HomeServiceGroup.campus,
      f.aaAccount,
      () => const AaScreen(),
    ),
    HomeServiceId.zongce => entry(
      service,
      'zongce',
      Icons.workspace_premium_outlined,
      '证明材料自动测算 · 五育等次参考',
      HomeServiceGroup.study,
      f.zongce,
      () => const ZongceScreen(),
    ),
    HomeServiceId.scoreEstimate => entry(
      service,
      'scoreEstimate',
      Icons.calculate_outlined,
      '平时分项计数 · 期末反推 · 达线预警',
      HomeServiceGroup.study,
      f.scoreEstimate,
      () => const ScoreEstimateScreen(),
    ),
    HomeServiceId.tice => entry(
      service,
      'tice',
      Icons.fitness_center,
      '国家体质测试总分与分项 · 本人成绩查询',
      HomeServiceGroup.study,
      f.tice,
      () => const TiceScreen(),
    ),
    HomeServiceId.materials => entry(
      service,
      kServiceMaterials,
      Icons.folder_outlined,
      '证明文件归档 · 自动带入综测',
      HomeServiceGroup.study,
      f.materials,
      () => const MaterialsScreen(),
    ),
    HomeServiceId.calendar => entry(
      service,
      'calendar',
      Icons.calendar_month,
      '学期教学周历 · 开学与假期起止一览',
      HomeServiceGroup.info,
      f.calendar,
      () => const SchoolCalendarScreen(),
    ),
    HomeServiceId.rules => entry(
      service,
      'rules',
      Icons.rule_folder_outlined,
      '校规校纪 · 学分学籍 · 竞赛目录 · 奖助办法',
      HomeServiceGroup.info,
      f.rules,
      () => const RulesHomeScreen(),
    ),
    // 江财校园百科（用户 2026-10-11 立项：把腾讯文档《江财校园百科》收进 App）。
    // 形态与「规章制度」同族（只读内容页：目录 + 检索 + 正文），故紧挨着它排；
    // 内容随包进 `assets/campus_wiki/`、运行时解析，图片已本地化。
    // 口径见 docs/agents/53-江财校园百科.md。
    HomeServiceId.campusWiki => entry(
      service,
      'campusWiki',
      Icons.menu_book_outlined,
      '新生手册 · 吃住行与办事指南 · 全篇可搜',
      HomeServiceGroup.info,
      f.campusWiki,
      () => const CampusWikiScreen(),
    ),
    // 网站导航（用户 2026-09-19 立项：「我希望添加一个网站导航的功能」，给了 8 条
    // 起点并要求「各学院你去找，然后非学院官网的应该也还要很多其他网站」）。
    // 138 条站点目录 + 搜索 / 分类筛选 + 星标收藏（Hive）——
    // **一律用系统浏览器打开**（用户同日拍板否掉内嵌 WebView）。
    HomeServiceId.siteNav => entry(
      service,
      'siteNav',
      Icons.hub_outlined,
      '全校官网一站直达 · 学院 / 部门 / 服务系统 / 科研机构',
      HomeServiceGroup.info,
      f.siteNav,
      () => const SiteNavScreen(),
    ),
    // 「上课实况窗」2026-09-15 从宫格迁到设置页（用户裁定：主页不要显示）。
    HomeServiceId.publicQuery => entry(
      service,
      'publicQuery',
      Icons.travel_explore_outlined,
      '按教师/班级/教室/课程查课表 · 多班对照找共同空课时间',
      HomeServiceGroup.ims,
      f.publicQuery,
      () => const PublicQueryScreen(),
    ),
    // 「找空闲教室」2026-09-19 二轮**独立成磁贴** —— 用户原话：「我希望是把查空教室独立，
    // 而不是查无课时间独立」（上一版做反了对象）。原网页 SB11 / SB12 两个子功能，
    // 公共查询页也留了一张入口卡；「多班对照找无课时间」仍走公共查询页那张卡。
    HomeServiceId.classroomFree => entry(
      service,
      'classroomFree',
      Icons.meeting_room_outlined,
      '按时间挑教室 · 按教室看整学期空闲时段',
      HomeServiceGroup.ims,
      f.publicQuery,
      () => const ClassroomFreeScreen(),
    ),
    HomeServiceId.courseSelection => entry(
      service,
      'courseSelection',
      Icons.how_to_reg_outlined,
      '网上选课与选课结果 · 可选课程/教学班 · 退选与扩容申请',
      HomeServiceGroup.ims,
      f.courseSelection,
      () => const CourseSelectionScreen(),
    ),
    // 学习通（超星）（用户 2026-09-19 立项：从「智慧江财 → 网络教学 → 江财教学网 →
    // 学习空间」这条路发现可以接进来 —— 实测不必绕教学网，直接复用超星统一认证网关
    // 换证即可，详见 `reverse_engineering/学习通接口.md`）。
    // **只读**：课程 / 作业 / 通知，不写任何学习通数据。
    HomeServiceId.chaoxing => entry(
      service,
      'chaoxing',
      Icons.assignment_outlined,
      '课程 · 待做作业与截止时间 · 通知消息（只读）',
      HomeServiceGroup.study,
      f.chaoxing,
      () => const ChaoxingScreen(),
    ),
  };
  return [for (final service in HomeServiceId.values) build(service)];
}

/// 取某个分组的条目（保持 [homeServiceEntries] 的原始顺序）。
///
/// 分组并集 = 全目录（`test/home_tile_alignment_test.dart` 的不变量）。
/// ⚠ 2026-10-11 起**没有"顶部固定项"那种例外**了：那个标志位已删
/// （AI 助手从侧栏顶部移到**底部固定区**，见 `home_screen.dart`），
/// 所以本函数返回的就是侧栏该分组要画的全部条目。
List<HomeServiceEntry> homeServiceEntriesInGroup(
  List<HomeServiceEntry> all,
  HomeServiceGroup group,
) => [
  for (final e in all)
    if (e.group == group) e,
];
