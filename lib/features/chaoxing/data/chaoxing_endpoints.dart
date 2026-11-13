/// 学习通接入用到的全部地址（唯一出处）。
///
/// ⚠ 不要在各数据源里各写一份字面量：`casServiceUrl` 的 service 是**超星统一认证网关**，
/// 写错一个字符就会得到「未认证授权的服务」（实测：图书馆域名 5 个变体全部被拒），
/// 守卫测试 `test/chaoxing_parser_test.dart` 的「端点与换证链守卫」组就盯着这几串。
library;

/// 学习通（超星）端点表。
class ChaoxingEndpoints {
  ChaoxingEndpoints._();

  /// 学校 CAS 登录入口。
  static const String casLogin = 'https://ssl.jxufe.edu.cn/cas/login';

  /// 超星统一认证网关的票据回调（= CAS 的 `service` 参数）。
  static const String casService =
      'https://unified-auth.chaoxing.com/login_auth/cas/jxufe/index';

  /// 传给 `AuthRepository.getServiceRedirectUrl` 的完整 CAS 入口。
  ///
  /// service 必须写**网关**那个（百分号编码后）—— 图书馆那条链路实测过：
  /// 目标业务域自己的域名不在学校 CAS 白名单里。
  static const String casServiceUrl =
      '$casLogin?service=https%3A%2F%2Funified-auth.chaoxing.com'
      '%2Flogin_auth%2Fcas%2Fjxufe%2Findex';

  /// 网关换证入口（`?refer=` 决定最终落点，**客户端可控**）。
  static const String gatewayInitPath = '/login_auth/jxufe/init';

  /// 网关的身份桥接接口（跳转页里 `jQuery.ajax` 打的那个）。
  static const String gatewayLoginPath = '/login_auth/cas/jxufe/login';

  /// 网关 host。
  static const String gatewayHost = 'unified-auth.chaoxing.com';

  /// 学习空间 host（会话最终归属域）。
  static const String spaceHost = 'i.chaoxing.com';

  /// 学习空间首页（登录链最后一跳落点；收件箱 token 就在这个页面里）。
  static const String spaceBase = 'https://i.chaoxing.com/base';

  /// 换证回跳目标（`firstReferer`，网关页会原样回显并跳过来）。
  ///
  /// ⚠ 与 `libsp` 的差别**只有这一处**：那边写图书馆的 `/find/sso/login/…`，
  /// 这边写学习空间根地址。
  static const String spaceRefer = 'https://i.chaoxing.com';

  /// 课程平台（学生端）host。
  static const String moocHost = 'mooc1.chaoxing.com';

  /// 课程清单（「学生端」）。
  static const String moocCoursesPath = '/visit/courses';

  /// 课程详情（作业 tab 的 `enc`/`openc` 从这里抠）。
  static const String moocCourseMiddlePath = '/visit/stucoursemiddle';

  /// 作业列表（HTML）。
  static const String moocWorkListPath = '/mooc-ans/work/getAllWork';

  /// 作业「能不能做」+ **做题页要的 `standardEnc`**（**JSON**）。
  ///
  /// 2026-10-17 从作业列表页的 JS 里挖出来（原页面点作业时先打它）：
  /// `GET /mooc-ans/work/isExpire?classId=&workRelationId=&cpi=&courseId=`
  /// → `{"status":0|1,"standardEnc":"<32 位 hex>","finishStandard":N,"notShowLastAnswer":0}`。
  /// - `status == 0` → 可以做，返回 `standardEnc`；
  /// - `status == 1` → 章节任务点没达标（原页面弹「章节任务点未完成 N%，不能做作业。」），
  ///   **并且不给 `standardEnc`**。
  static const String moocWorkGatePath = '/mooc-ans/work/isExpire';

  /// 作业**做题页**（题干在这里；mooc2 前端另有 `/mooc-ans/mooc2/work/dowork`，同一份数据）。
  ///
  /// ⚠ **必须把 [moocWorkGatePath] 给的 `standardEnc` 拼在末尾**，否则服务端回一张
  /// 1150 B 的门控页（实测：不带 = 门控页，带上 = 60 KB 真题目页）。
  static const String moocWorkPaperPath = '/mooc-ans/work/doHomeWorkNew';

  /// 收件箱 host。
  static const String noticeHost = 'notice.chaoxing.com';

  /// 通知只读详情路径（列表已含正文；这里仅作为附件权限/Referer上下文）。
  static const String noticeDetailPath = '/pc/notice';

  /// 通知列表（**JSON**）。
  static const String noticeListPath = '/pc/notice/getNoticeList';

  /// 收件箱页面（`?s=<token>`，只用来做 Referer 与取 token 的锚点）。
  static const String noticeInboxPath = '/pc/notice/myNotice';

  /// 通知内云盘附件下载地址解析（读取型 GET；需要当前用户的 UID 与 Cookie）。
  static const String noticeAttachmentHost = 'noteyd.chaoxing.com';
  static const String noticeAttachmentStatusPath = '/screen/note_note/files/status';

  /// 未读红点（`msg` 是布尔）。
  static const String noticeCountPath = '/base/getNoticeCount';

  /// 学习通 App 侧 host（签到 / 活动都在这边）。
  static const String signHost = 'mobilelearn.chaoxing.com';

  /// 签到活动清单 —— ⚠ **POST**（form：`courseId` / `classId` / `puid`）。
  ///
  /// 这是站方学生端活动页自己打的读取型接口（见 `util2.js` 的 `activeList`），
  /// 本模块仍然**只读**：只查清单，不提交任何签到（提交是 `pptSign/stuSignajax`，
  /// 本模块永不调用）。
  static const String signListPath = '/widget/pcpick/stu/activeList';

  /// 课程个人签到统计列表（GET，一次返回所有记录与个人状态）。
  static const String signStatisticsListPath = '/v2/apis/signStat/getActiveList';

  /// 签到统计页，仅用作Referer，不读取页面/姓名/班级/汇总。
  static const String signStatisticsPagePath = '/page/sign/signStatisticsDetail';

  /// 学生端活动首页（清单请求的 Referer；`?courseId=&jclassId=`）。
  static const String signPagePath = '/widget/pcpick/stu/index';

  /// 单个签到活动的详情页（GET，`?activeId=&classId=&courseId=`）——
  /// 保留兼容旧按需详情；统计列表已可一次读取个人状态。
  static const String signDetailPath = '/widget/sign/pcStuSignController/preSign';

  /// 课程页 host（**mooc2 新版前端**；课程主页 / 章节都在这个域）。
  ///
  /// 实测 2026-10-17：用户给的「每个课程都有的那个页面」=
  /// `https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu?courseid=&clazzid=&cpi=&enc=&t=&pageHeader=&v=2`
  /// —— 它是个 **100 KB 的壳**（`pageHeader` 只决定 JS 高亮哪个 tab，服务端返回的 HTML 一模一样），
  /// 里面用 `data-url` 登记了 10 个 tab 的数据地址：
  /// 章节 `/mooc2-ans/mycourse/studentcourse`、作业 `mooc1.chaoxing.com/mooc2/work/list`、
  /// 考试 `exam-ans/mooc2/exam/exam-list`、资料 `/mooc2-ans/coursedata/stu-datalist`、
  /// 错题 `/mooc2-ans/wrongque/page`、学习记录 `stat2-ans.chaoxing.com/study-data/index`、
  /// 图谱 `stat2-ans.chaoxing.com/study-knowledge/index`、讨论 `groupweb.chaoxing.com/…`、
  /// 任务 `mobilelearn.chaoxing.com/page/active/stuActiveList`、AI 助教 `course-ans/ai/getStuAiWorkBench`。
  static const String mooc2AnsHost = 'mooc2-ans.chaoxing.com';

  /// 课程页的**资料清单**（HTML 表格）；`?courseid=&clazzid=&cpi=&ut=s`。
  static const String moocMaterialPath = '/mooc2-ans/coursedata/stu-datalist';

  /// 课程资料下载（仅行`isdown=1`时开放，需dataId/classId/cpi/courseId/ut）。
  static const String materialDownloadHost = 'mooc1.chaoxing.com';
  static const String materialDownloadPath = '/coursedata/downloadData';

  /// 课程页的**学习记录**（HTML；**stat2 域**）。
  ///
  /// 页面请求按壳参数带 `courseid/clazzid/cpi/ut/t/stuenc`；页面返回`contextPath/pEnc`。
  /// 后续study-data XHR路径以contextPath拼接，Referer必须用响应的实际页面URL。
  /// 少页面参数会返回403，统计XHR Referer错误也会403。
  static const String studyRecordHost = 'stat2-ans.chaoxing.com';
  static const String studyRecordPath = '/study-data/index';

  /// 讨论区 host（**独立系统**，`groupweb` 域；页面可达、话题列表接口另需它自己的会话，
  /// 见 `reverse_engineering/学习通接口.md` §12.8）。
  static const String discussHost = 'groupweb.chaoxing.com';

  /// 课程页的**章节与任务点进度**（**HTML**，服务端渲染）。
  ///
  /// `GET /mooc2-ans/mycourse/studentcourse?courseid=&clazzid=&cpi=&ut=s&searchKeyFlag=1`
  /// → 章（`已完成任务点 X/Y` + 进度条 `width:N%`）+ 节（`1.1 节名` + `N个待完成任务点`）。
  /// ⚠ 实测这一页**一次只返回一章**（带不带 `searchKeyFlag=1` 都一样）。
  static const String moocChapterPath = '/mooc2-ans/mycourse/studentcourse';

  /// 章节任务点只读查看页（由章节页官方toOld/transfer逻辑打开）。
  static const String moocStudentStudyPath = '/mycourse/studentstudy';
  static const String moocTransferPath = '/mycourse/transfer';

  /// 学习通登录页 host（会话失效时被踢到这里）。
  static const String passportHost = 'passport2.chaoxing.com';
  /// 江西财经大学在超星侧的单位号（教学网 `fidflag`）。
  ///
  /// 当前链路（CAS 网关换证）**用不到**它 —— 留档：若将来要走教学网
  /// `passport2.chaoxing.com/login?fid=1412` 那条路，这里是唯一出处。
  static const String fid = '1412';
}
