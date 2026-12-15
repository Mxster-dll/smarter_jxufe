import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';

// CLI 覆盖台账，不参与 GUI 路由或业务装配。首页条目由目录守卫双向核对。
class CliFeatureCoverage {
  const CliFeatureCoverage(
    this.id,
    this.title,
    this.surface,
    this.status,
    this.commands,
    this.note,
  );

  final String id;
  final String title;
  final String surface;
  final String status;
  final List<String> commands;
  final String note;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'surface': surface,
    'status': status,
    'commands': commands,
    if (note.isNotEmpty) 'note': note,
  };
}

CliFeatureCoverage _home(
  String id,
  String title, [
  String status = 'missing',
  List<String> commands = const [],
  String note = '',
]) => CliFeatureCoverage(id, title, 'home-catalog', status, commands, note);

final cliFeatureCoverage = List<CliFeatureCoverage>.unmodifiable([
  _home(
    'ai',
    'AI助手',
    'partial',
    ['ai'],
    'ai chat 的最终 JSON 通过 toolTraces 返回本轮已开放工具的动作名称和成败，沿用 GUI 中文动作名，不输出参数、工具结果或调用 ID；不要求实时模式。'
    'ai chat --live 可在 stderr 按 JSON 行输出共享对话的临时正文进度；--live-tools 另输出已开放工具的开始、结束及成功状态；--live-degradations 在重试前输出能力降级原因码及固定提示。生成中可按 Ctrl+C 停止，不写入未完成的续聊。'
    '--live-reasoning 独立开启供应商返回的临时推理预览，仅写 stderr，不改变最终回复或本机历史。'
    '供应商不支持流式或工具调用时，成功用 data.degradations、降级后请求失败用 error.details.degradations 返回稳定原因码；--human 显示与 GUI 共用的提示，不写入历史。'
    'ai presets 离线列出 GUI 同源的内置供应商与默认模型；ai models/test --stdin 复用同一客户端检测未保存草稿，不读取已保存密钥、不改本机配置，只请求模型列表。'
    'ai profile PROFILE_ID --show-sensitive 离线读取单个已存档的端点路径及附加提示词，过滤已保存的密钥。'
    'ai models 的 modelOptions 标明每项是实时取得还是预设建议，并返回与 GUI 共用的来源说明；连通不代表取到了模型名。'
    'ai profiles/status 返回 GUI 同源的生效档回退与缺失字段提示；档案副标题由 AiConfig.profileSubtitle 统一生成，合成回归覆盖字段优先级、顺序与不泄露密钥。'
    'ai starters 离线列出 GUI 新对话的建议问题，不会发送给模型。'
    'ai page 离线解析 GUI 同源的首页服务名和命令组，简称歧义时列候选；AI 对话通过 pageHints 返回同源入口建议，仅供查询用法，不执行。'
    'ai setting-preview 与 GUI 共用五项 AI 可改设置的校验和确认文案；AI 对话通过 settingProposals 交付只读提案，须另起 ai apply-setting 并加 --force 才能写入。'
    'ai delete-preview 离线预览删除指定配置档的影响，与 GUI 共用确认文案和后继生效档判定；不修改配置。'
    'ai edit --stdin --apply-preset 与 GUI 共用预设切换规则，供应商或端点变化时不复用旧密钥；操作全程离线。'
    'ai chat 遵循配置档的常驻快照开关，与 GUI 共用离线时间、学期、教学周及可选学期；默认快照不附带本机学籍身份。'
    'ai chat --account ID --with-student-context 在当前配置档启用快照时，允许本次向模型发送核验归属的姓名、学院、专业、入学年级和班级；GUI 和 CLI 使用同一离线白名单，不改历史、个人工具或降级数据规则。'
    'ai chat --account ID --with-fallback-context 显式授权本次工具不可用时从同账号本机数据补充本周课表、近期截止事项和综测摘要；不自动联网补取、不扩大默认发送范围。'
    'ai history / clear-history 支持显式选择 --guest，与 GUI 游客记录同源，和已保存账号相互隔离；ai chat --guest 不使用个人工具，仅加 --continue 才发送游客历史并保存完整问答。'
    'ai history --human 按角色显示 GUI 同源的可见对话、保留多行正文和本机提示。可追加从 1 开始的消息序号，仅输出该条可见消息原文；'
    'ai clear-history-preview 离线核对显式选择的账号或游客范围，返回 GUI 同源的清空确认说明，不读取或删除对话。'
    '本人课表缓存与 GUI 共用内核的账号归属规则，不读取其他账号的缓存。'
    '可新增、局部编辑、切换及明确确认后删除 GUI 共用的配置档；API Key 从标准输入接收且不回显。连接测试与实时模型候选复用 GUI 客户端，离线仅返回预设。可离线读取或确认后清除显式指定账号的 GUI 本机对话；也可显式续聊，发送可见历史并追加完整问答，不重发历史工具协议数据。多轮对话共用编排，只从 CLI 命令表发现只读工具，含教师/班级/课程/教室课表名称解析；教室查询必须唯一匹配校区和教室，个人工具按账号显隐。模型工具名称双向覆盖由 test/cli_ai_tool_coverage_test.dart 守卫。',
  ),
  _home('fill-form', '填表助手', 'supported', [
    'fill-form',
  ], '与 GUI 共用 DOCX 字段识别、正文/表格分组、非空计数、学年自动建议与导出；preview 可核对手动覆盖与清空后的值，不生成文件；默认只读本地，显式 --refresh-volunteer 可按同一校历口径刷新志愿时长，失败时回退同账号同学年快照；系统文件选择和分享留给 GUI'),
  _home('curriculum', '培养方案', 'supported', [
    'curriculum',
    'practice-curriculum',
    'teaching-plan',
  ], '可列出年级、学院、专业，读取本专业或指定方案；理论课程明细、学期侧表、实践类别学分、两表重叠数及教学进度计划可读，搜索、快筛、分组与 GUI 共用'),
  _home('schedule', '课表', 'supported', [
    'schedule',
    'today',
    'live-class',
    'reschedules',
  ], '周课表与 GUI 共用默认周、日期锚点、教学周上界、实时优先校历、假期、补课取源及调课投影；--date 与 GUI 共用日期选周，只在当下学期有日期锚点时使用，支持省略年份跨年选周，不自动切换学期；--template 查看整学期模板及单次调课提示，--all 显示已调走或停课占位；--cached 严格离线，并按课表周次回退。结构化输出含完整作息表及课次起止节次；另有当天课程、上课实况（含 GUI 同源预览和今日课程逐行文案，--prefer-cache 复用 GUI 的账号级课表缓存优先策略）和按账号/学期读写的调课记录；调停课可预览删除单条或清空学期的影响；reschedules clear 显式确认后只清指定账号和学期。网格布局和分页手势属于呈现'),
  _home('grades', '成绩', 'supported', ['grades', 'weighted', 'transcript'], '与 GUI 共用查询筛选、课程加权/GPA、推免加权、课程地位、贡献排序与临时重修模拟；加权排名支持读取共用离线快照，类型 1 返回人数、比例与分母来源；成绩单可离线查看投递和计分说明、预览同一默认邮箱，也可在线查询类型并显式投递到邮箱；transcript open-verify 交给系统浏览器打开 GUI 同源的学信网验证页，不传应用会话或成绩单'),
  _home('graduation', '毕业学分', 'supported', ['graduation'], '毕业报告、必修与实践完成门数、选修分项和在修进度可读；compulsory.pending 返回 GUI 同源的待修必修课清单、学分合计与逐门状态；requirementsNotice 与 GUI 共用选修区状态文案，挂科时 failedWarning 与 GUI 共用警示标题、说明和挂科学分合计；选修不可用不遮住其他分区'),
  _home(
    'ehall',
    '智慧江财',
    'partial',
    ['ehall', 'ehall-browser'],
    '只读 JSONL history-state 返回可达的前进/后退方向，不返回历史地址。'
    '门户提供源码、DOM 树、语义 snapshot、截图、历史导航和安全 GET 刷新；snapshot 同时摘要布局中可见且浏览器可访问的同源嵌入页，跳过跨源、不透明和可识别的登录文档；默认不返回控件值，显式 includeValues:true 时只返回限定类型的可见普通输入值（单值最多 500 字符），仍排除密码、文件及选择控件内部值；始终不返回链接目标或属性转储。portal-entries 保留三个已知名称的分类计数，并返回当前主文档可见链接、按钮和菜单项的 navigation 标签及 portal_link/other_link/control 粗分类；最多扫描 1,000 项、返回 200 项、单标签最多 200 字符，truncated 与 navigationTruncated 分别说明扫描或列表受限；只读、不导航、不返回链接目标，观察结果不证明服务可用。浏览器与 GUI 共用启动入口及会话配置，ready/navigate 报告经验证的门户落点；页面读取只在前后均为同一非认证门户主文档时返回；显式 --allow-actions 可启用受限滚动、白名单按键、唯一可见链接/按钮点击、普通文本字段填写、原生单选/多选下拉框选择、原生复选框与单选项设置、指定文件交给唯一可见原生文件输入框以及脚本操作；这些操作可能有页面副作用，填写、控件选择与文件设置均不回显输入数据、不主动提交表单；ehall open 不传递应用 Cookie；各项门户服务仍无结构化契约',
  ),
  _home('campus-address', '学校地址', 'supported', ['campus'], '地址、邮编和我的校区偏好可访问；copyText 返回 GUI 同源的整条通信地址，不操作系统剪贴板；campus hint 在线只读当前账号的数据中心校区及与本地设置的差异；campus sync 仅在空设置时写入，沿用 GUI 的手选优先规则'),
  _home('campus-map', '校区地图', 'supported', [
    'campus-map',
  ], '随包原始矢量数据及官网原图可访问；矢量摘要与 GUI 共用解析后的建筑、道路及标注计数，区分数据稀疏与文件不可读；building-at 离线按坐标查建筑，与 GUI 点击共用命中规则；可定位卡片对应的官网原图及同校区所有原图；默认矢量校区与官网原图置顶顺序跟随 GUI 共用的「我的校区」偏好；style 返回同源风格状态和切换目标，系统亮度未知时不猜测；绘制和缩放留给前端'),
  _home('volunteer', '志愿时长', 'supported', ['volunteer'], '本人活动（含 GUI 同源日期文案）、累计认定时长、分数、进度比例与达标档位可读；成功空列表返回 GUI 同源空态，列表结构错误不会伪装为空；可原样下载认定登记表到指定路径，已确认空列表拒绝导出，系统分享留给 GUI'),
  _home('second-class', '第二课堂', 'supported', ['second-class'], '本人成绩、学分预警和 GUI 同源的总进度与各板块进度可读；返回共用的板块要求、达标标签和学分记录文案，保留原始数值；成绩单抬头默认省略，只有同时指定 --show-sensitive --force 且学号与所选账号一致才返回'),
  _home('competition', '学科竞赛', 'supported', [
    'competition',
  ], '本人申请、公示、比赛、奖项、团队成员均可查；本人申请和公示的成功空页返回 GUI 同源说明，无法识别的列表报读取失败。applicant 复用 GUI「加自己」的本人学籍归属与成员目录核验；applications --with-awards 返回 GUI 同源的当页预计或已评定加分；application-award 返回 GUI 同源的评定状态、分值说明和高亮档位；公示详情与 publicity --with-awards 返回 GUI 同源的获奖等级；逐行读取均区分缺项与读取失败。apply-preview 用与正式提交相同的草稿和校验，返回参考分、团队顺序及附件数，不上传或提交。delete-preview 只读核对本人申请，返回 GUI 同源的确认文案。显式确认后才可重新校验并上传证书、提交个人/团队申请或删除本人申请，写后核对；详情默认只返回附件地址，显式 --open-attachment N 才会核验列表归属，把该证书交给系统浏览器，不传递应用会话'),
  _home('recommendation', '推免成绩', 'supported', [
    'recommendation', 'rules',
  ], '离线读取推免加权、加分规则、自动带入材料与挂科记录；免登录搜索加分目录并生成草稿；可增删改手填记录、忽略或恢复材料、读取规则原文；record remove-preview 离线显示 GUI 同源的删除确认说明'),
  _home(
    'competition-award',
    '竞赛奖励',
    'supported',
    ['competition-award', 'rules'],
    '离线共用 GUI 的竞赛奖励报告、日期范围、材料自动带入与金额计算；ranges 无需账号即可列出同源日期预设和区间；可搜索目录并预填、登记前测算、增删改手填记录、忽略或恢复材料及维护经验系数；record/coefficient remove-preview 离线显示 GUI 同源的删除确认说明；规则原文可按文档 ID 读取',
  ),
  _home('jh-read', '蛟湖阅读', 'partial', ['jh-read', 'read-credit', 'library-edu', 'cxstar'],
    'jh-read screen 的 settings.argv 对应页头入馆教育设置，离线或未登录时也可发现。'
    'jh-read --human 单独显示本人加分记录或空态；行结构损坏时不把残缺结果当成无记录。'
    'jh-read screen 一次读取同源四部分进度、学分说明和学工平台加分记录，区分分区成功、空记录和失败；SSP 缺少考核表或表体时算读取失败。离线或未登录仍可读学分说明。本人记录复用 GUI 的名称及未录入标签。'
    'read-credit rules 离线读取完整的学分说明卡（含 GUI 标题与副标题），--human 可直接阅读；jh-read screen 的 rules 区共用同一内容。'
    '四张进度卡的 open 返回与 GUI 同源的目的地和 CLI 参数，不执行后续命令；学工平台确无本人记录时附 GUI 同源说明，不等于学分未达标。'
    '入馆教育成绩与 GUI 共用校方分区解析：currentGrade 只取本次成绩，examHistory 独立保留历史；无法识别的页面不是空成绩。'
    '章节列表和详情返回与 GUI 共用的状态标签、上一章 ID、线索显示名和当前答题模式下的章节入口状态，不探测考试；'
    '线索正文共用 GUI 的空态与前后节、章节地图导航；只返回命令参数，不自动打开另一节或附加 --force。'
    'library-edu screen 分区读取首页学分卡、成绩和章节地图，并返回与 GUI 共用的批量入口可见/可用状态；学分卡提供同源标题和明细参数 detailsArgv，仅供发现，不打开考试；'
    'library-edu exam-preview CHAPTER_ID --force 读取 GUI 章节页的考试状态。访问平台可能开启考试，有本地考试检查点时跳过请求，预览不写入本地检查点。'
    '考试首题失效时，exam-start 最多重开一次；exam-reopen 须显式确认并先重读首题；exam-question 不重开。探底模式与 GUI 共用重开被明确拒绝后的补扫检查：仅补扫已解锁且有未完成线索的可考试章节，服务端复核放行后再试一次；回执不明则停止；'
    'exam-pass-all 在单章返回可识别错误时仍保留本轮已确认的批量进度，并单列停止后未尝试的章节；回执不明仍是 outcome_unknown，不继续尝试；'
    'cxstar screen 将畅想之星实时统计及逐书报告与学分平台认定的经典阅读明细分区返回，不开启阅读会话；未登录时仍尝试读取畅想之星总览，个人学分区单独返回 not_logged_in；'
    '本人 SSP 考核记录可读；hasDetail 为 true 对应 GUI 的已生成详单提示，不返回内部详单 ID；姓名、学号、学院和班级仅在 --show-sensitive --force 双重确认且身份核验后输出；阅读学分明细身份同样须双重确认并验证读者号；入馆教育成绩、章节进度、排行榜（含 GUI 同源榜首名次）和个人资料可读，可显式重建指定账号会话；summary 与 GUI 同口径返回本次成绩，单项读取失败不丢弃另一项；'
    'chapter 只读取首页列出的目标章地图和同账号本机线索进度，两端共用未解锁判定，CLI 返回上一章 ID；本地题库题数可离线读取；可显式确认后阅读并记进度，返回与 GUI 共用的正文图片地址，章节视图也返回线索图标地址；image 可用这些地址单张导出公开位图，不登录、不重新记录阅读、不覆盖文件；考试支持手动逐题答题、题库优先探底和自动重开；exam-pass 提供单章流程，exam-pass-all 按服务端顺序串行通过并在首个未通过章节停止；CLI 可按上一题回执使用可用道具重答；题库条目管理没有 GUI 可见入口，未作为 CLI 功能开放'),
  const CliFeatureCoverage(
    'read-credit',
    '阅读学分',
    'library-edu',
    'partial',
    ['read-credit', 'cxstar'],
    'cxstar overview 和 screen 区分会话来源和账号身份，返回回退说明及与 GUI 共用的阅读会话面板（账号类型、提示、可见操作）；离线 session status 只检查本机手工令牌是否配置。'
    '没有本地账号时，总览按 GUI 路径尝试手工令牌或校园网公用会话；书架、目录与续读位置只接受个人会话，可用本机手工令牌。显式指定不存在的账号不降级，个人学分、独立报告命令和开启阅读会话的操作仍需本地账号。'
    'cxstar overview --with-reports 可附加同一个人会话的逐书报告，并与 GUI 共用「已读完」判定；默认不查逐书报告。overview-report 先核对当前个人阅读总览中的书目，再用同一会话读取单书报告，不开启阅读会话。'
    '统计卡与阅读记录返回 GUI 同源的时长、读完本数、笔记/书评、书名兜底、副标题与完成状态标签；保留原始字段。'
    '逐书报告的 display 与 GUI 共用卡片摘要、弹窗文案和分钟精度说明；原有数字字段保持不变。'
    'cxstar screen 一次读取页面两套数据源，单区读取失败不丢弃另一侧；经典阅读明细与 read-credit detail classic 共用投影，身份卡须双重确认并匹配本人读者号，无法核验时该分区标记 unavailable。'
    '四类明细包含与 GUI 共用的页首统计、记录标题、时长文案和合法空表提示，同时保留不含身份列的原始表；--human 使用同源的统计与记录文本；身份卡须双重确认并匹配本人读者号；'
    'read-credit progress 返回与 GUI 共用的学分与蛟湖文化活动状态标签，保留平台原始状态；总学分状态未取到时标为未知，仍返回可用的分项进度；'
    'read-credit score --human 展示总学分状态、平台分项判定、更新时间及计数；'
    'cxstar books CATEGORY_ID --shelf-group 核对指定体系里 GUI 可选的根分类或直属子分类，返回分类路径及同源结果栏标题；无法唯一核对时不取书单。'
    '书单和搜索结果逐书标明能否打开阅读器，与 GUI 书卡共用书号校验；不验证平台阅读权限，不开始计时。'
    'cxstar hot-search 返回 GUI 同源的标题、空态和提示，附逐词检索参数；读取推荐词不会提交检索。'
    '平台总览、四类明细及 GUI 同源四部分实时进度可读；学分说明免登录、可离线读取；畅想之星支持统计、阅读记录、书架分类、热搜、分页书单/检索（共用书卡副标题、空态与分页规则）、逐书目录/续读位置/报告；两端共用个人会话重建和本机手工回退令牌管理，CLI 只从 stdin 接收令牌；可显式开启一次个人阅读会话并保存续读位置、导出单页加密 PDF 或用本机 PDFium 渲染 PNG，也可在终端或显式 --stdin 管道查看同源目录、按页定位和来回翻页；'
    '连续阅读复用 GUI 的续读规则；缺总页数时用续读页（无续读位时用第 1 页）作为本次导航上限，而不将其报为总页数。'
    '阅读会话内的 status 不额外取数，显示与 GUI 底栏同源的页码与计时文案；退出结果附翻页可用状态。'
    '只在成功切换到另一页时保存续读位，不将起始页或失败回退页直接写回。首次到达各页时默认导出加密 PDF，可用 --format png 经本机 PDFium 渲染，PNG 结果不返回口令；重复翻页不覆盖文件，越界提示不退出；取页或渲染失败可在当前会话用 retry 重试，不保存失败页的续读位；每 60 秒发阅读心跳并刷新 GUI 同源的今日已计分钟数；阅读会话可能记入平台时长，必须显式 --force，终端关闭或超时会停止心跳；GUI 内嵌阅读与 CLI PNG 导出共用加密页打开逻辑',
  ),
  _home(
    'data-center',
    '数据中心',
    'supported',
    ['data-center'],
    'relations 的 rosterArgv 指向对应关系的名单，可在同一账号下另行读取并筛选。'
    'screen 一次读取 GUI 首页的个人概览、子页面目录、补充模块和关系卡，分区失败保留其他已取得的内容；子页可按目录给出的命令逐一读取；关系卡与 GUI 共用排序、同班/舍友合并人数及同年级占比，名单可另行读取并筛选；可重新建立指定账号的会话；首页班主任电话脱敏，基础信息与子页面敏感字段省略',
  ),
  _home('electricity', '宿舍电费', 'partial', [
    'electricity',
  ], '余额、宿舍目录、本机选房与确认后的线上绑定可用；select --with-room-reading 按 GUI 手动选房顺序先记住房间再查所选房的电量和充值记录，共用未绑定判定，不发起绑定；'
    '首页、电费页和小组件前台同步与 CLI 共用本机宿舍记忆，损坏记录按无有效绑定处理；'
    'campuses 附带本账号记住房间优先、我的校区其次的本机预选 campus ID，仍保留远端原目录；预选值未必出现在目录中；'
    'buildings 保留原始目录及顺序，并返回与 GUI 共用的系列分组、自然排序及楼栋简称；'
    'building-rooms 保留全部原始楼层，同时用 picker 标明 GUI 实际显示的非空楼层及无房提示；目录响应格式异常时返回 network_failed，不冒充空房或完整目录；'
    'bind --remembered-room ROOM_ID --force 对齐 GUI 直接绑定已记住宿舍：确认同账号本机房间 ID，不重查目录或改写本机记忆；'
    'bind --with-room-reading 在收到绑定回执后按 GUI 同源规则选择读回房间，区分目录目标和校方充值房间，读回失败不改变已确认的绑定结果；'
    'campus-card --with-room-reading 在受理后按 GUI 同源规则读回同一房间的电量与记录，即使电量读取失败也尝试读取记录；读回失败或超时不会覆盖已确认的受理状态或再次扣款；'
    'recharge-channels 无需账号和房间即可独立读取渠道，与 recharge-options 和 GUI 共用渠道顺序及可用性，区分空目录与读取失败；微信只展示、不下单，校园卡渠道地址不符或重复时，两端均不可提交；'
    'validQuickAmountsYuan 单列符合房间金额限制的快选档位，defaultQuickAmountYuan 返回 GUI 实际预选的金额或 null；充值选项和预览与 GUI 共用校方房名，房名缺失时只展示校方绑定编号；'
    'electricity recharge-options form 复用 GUI 判定，返回表单初始状态和「继续」是否可用；'
    'recharge-preview 返回与 GUI 共用的扣款确认标题、说明和按钮文案，不下单、不扣款；'
    'bind-preview 复用正式绑定的目标核验，可离线核对本机记住房间，不写线上绑定或本机记忆；'
    'screen 区分缺本机选房与 GUI 所提示的校方未绑定，并标明未绑定发生在充值房间查找还是电量查询；bindingTarget 返回 GUI 同源的待绑定宿舍 ID、名称和操作标签，区别于实际查询目标；'
    '充值记录返回 GUI 同源的标题、金额、副标题和分钟级时间文案，保留原始备注及完整时间；成功空页和取数失败分开呈现；'
    '详情充值记录读取失败时保留余额并提供同源错误标题及重试参数；重试沿用同一账号，房间已变更时不查询其他房间。'
    'screen 共用 GUI 电费详情页的自动查房规则，返回本机记忆、实际查询房间、余额与最近 20 条充值记录；校方报告尚未绑定时，两端保留本机房间并给出绑定入口，读取本身不自动绑定；CLI 的 binding_required 错误附 rememberedRoomId，stage=balance 时另含查询 roomId；buildings 省略校区时复用 GUI 的账号房间记忆及我的校区预选，building-rooms 复用整栋分层查询；check --recharge-room 经身份核验后只读查询校方充值绑定房间电量；records 独立分页读取本机记住房间或经身份核验的校方充值房间，失败不冒充无记录；首页在线余额共用 GUI 的读数差值规则，本机宿舍记忆和余额快照可离线读取；可查充值条件及 GUI 快选金额，用 recharge-preview 核对指定房间、金额和扣款方式而不扣款，并显式确认后从校园卡充值；省略身份凭据及原始支付回执，回执不明时须先核对记录'),
  _home(
    'network',
    '校园网',
    'partial',
    ['network', 'net-fee'],
    'network overview 提供本人核验后的 userName，与 GUI 账号卡和微信充值预填来源一致。'
    'network services 与 GUI 共用账号服务入口；缺平台标识或显式离线时，仅账号卡片返回错误，服务入口仍可读，不发起网络请求。'
    'network status-options 可离线读取与 GUI 共用的报停、复通效果、立即/预约方式及日期要求；reopen-options 返回共用日期窗口，两端提交前校验同一范围。'
    'network bills 在保留原始金额和日期的同时，data.display 与 items[].display 返回 GUI 同源的年度与逐期账单文案；--human 同源，确认空表时年度 display 为 null。'
    'stop-preview/reopen-preview 可离线核对选中的办理方式、效果及预约复通日期；与正式命令共用日期校验，不查询账号或提交。'
    '上网记录支持近一年、今年、去年或自定义日期；计费、时长、流量和充值合计与 GUI 共用统计规则。'
    '上网记录只在服务端成功返回空明细时标记 no_records；响应格式异常或 HTTP 请求失败返回错误，两端不显示为空。'
    '历史账单与 GUI 共用快捷年份和无出账提示；仅明确的空明细标记 no_records，失败不显示为空。'
    'network device-screen 对应 GUI「我的设备」，分别返回当前在线与已绑定分区的结果；一侧查询失败不抹掉另一侧，异常响应不作为空列表。'
    'disconnect-preview 与 unbind-preview 只读核验本人设备目标，返回与 GUI 确认框共用的标题、确认按钮文案和操作后果，不返回 IP/MAC；目标过期或不唯一时拒绝，实际提交仍单独要求 --force 并重新核验。'
    'sessions、history、records、devices、device-screen 默认省略 IP/MAC，联网核验本人且同时指定 --show-sensitive --force 才显示相应字段。'
    'operations 和 payments 共用 GUI 的明细标题、时间原文、逐笔充值金额及充值合计文案；JSON 保留原字段并附 display，--human 使用同源摘要。联网核验本人且显式确认后才显示受理终端和备注，摘要也遵守这一限制；profile 返回与 GUI 同口径的计费周期文案。'
    'network services 对应 GUI「账号服务」页签：只读本人状态卡、办理入口和运营商绑定不可用提示；状态卡读取失败不隐藏入口，入口可见不代表校方允许提交。'
    'network plans 对应 GUI「资费介绍」页签；JSON 与 --human 提供同源办理提示和合法空表文案，不返回套餐内部 ID，异常响应不视为空。'
    'network service-logs 对应 GUI「办理记录」页签，分别返回报停、复通、套餐变更分区；失败不视为空、不遮住其他分区。三个单独入口仍可用，备注与复通说明仅在联网核验本人且明确确认后返回。'
    '办理记录的分区标题、空态和逐行文案与 GUI 共用；JSON 保留原始字段并附 display，人读输出遵循相同的敏感字段限制。'
    'package-options 返回与 GUI 共用的套餐候选、预约生效时点和可确认候选的 planRef；reserve-package 须传回 --plan-ref 并明确确认，套餐或说明变更时重新查看。'
    '无法唯一核对的套餐标记为不可预约，JSON 提供稳定原因，--human 显示与 GUI 共用的警示。'
    'GUI 保存联系方式与 CLI update-profile 从同一内核操作校验本人后提交；GUI 提交前切换账号时中止。CLI 从标准输入明确提供四项资料，留空须写成空字符串，省略字段不会被视为留空。'
    '微信订单可用 checkout --qr-inline --json 返回 GUI 同源的付款码 JPEG Base64，加 --with-wechat-link 返回内核从同一二维码解出的微信付款链接；不落盘、不查单、不自动付款。需要同次查单时使用 --qr-out 文件模式。'
    'net-fee recharge-preview --payment-method card 离线返回与 GUI 共用的直接扣款确认摘要，不联网核验本人、不下单、不扣款。'
    '微信充值预览和下单可选择一种账号比对依据：--verify-network-account 实时读取 GUI 同源的网络服务账号卡，读取失败或账号不符即停止；--use-cached-network-account 只使用同账号同 GUID 且计费源明确返回账号的网费卡快照；--own-network-account 使用调用者所填账号。代充下单须另加 --confirm-other-recipient；均省略时兼容原命令，不判定本人。'
    '本人概览、账户资料、流量、账单、充值记录、在线会话、近期/区间上网记录、绑定设备、资费、业务办理/报停/复通/套餐记录及可选套餐可读；profile 与 GUI 共用本人账号核验及证件号掩码，上网密码默认掩码，仅 --show-password --force 显示；报停、复通、套餐预约、会话下线、设备解绑、修改上网密码和个人资料更新与 GUI 共用内核；可读网费充值说明、预览金额，显式确认后可发起微信扫码订单或从本人校园卡直接扣款；微信订单可在同一次 CLI 调用内查单和补导二维码，不保存或接管其他进程的收银台会话；usage 返回与 GUI 同口径的本周期流量变化文案，离线 usage --cached 返回 GUI 同源快照及保存时间；取消预约未接入 GUI 或 CLI；不输出会话凭据和内部标识',
  ),
  const CliFeatureCoverage(
    'net-fee',
    '网费余额',
    'home-overview',
    'supported',
    ['net-fee'],
    'net-fee recharge-preview USER --amount YUAN --payment-method card 返回与 GUI 同源的确认文案；可加 --use-cached-network-account 比对计费快照里的上网账号，全程离线且不扣款；'
    '余额、与上次成功余额的变化量（balanceChange，元；无变化或缓存不可得时为 null）及充值记录复用 GUI 双源汇总；recordsChanged 返回 GUI 同源的记录变更信号，离线或刷新回退时为 false；--cached 严格只读本地快照；另可读取充值答疑/须知，离线读取与 GUI 同源的常用金额、目标余额档位及支付方式，预览充值金额及给定余额时的预计到账余额；'
    'web-pay 离线生成 GUI 同源的校方备用充值网页地址，预填账号与金额；默认只返回链接，显式 --open 才交给系统浏览器，不创建订单、不自动支付；微信订单和校园卡扣款功能见校园网',
  ),
  _home('mail', '我的邮箱', 'supported', [
    'mail',
  ], 'mail 返回 GUI 同屏展示的邮箱说明；mail info --cached 可离线单独读取说明。读取账号前核验所选学号与平台返回的地址一致，初始密码默认掩码，显式 --show-password 才返回明文'),
  _home('leave', '请假', 'supported', [
    'leave',
  ], 'leave list 提供逐条 detailArgv 和与 GUI 同源的空态。'
    'compress 与 GUI 共用请假图片压缩，可离线按给定字节上限导出 JPEG，不上传、不改草稿或覆盖文件；'
    'draft preview 与 GUI 共用班主任预选和提交确认摘要；表单有效且候选唯一确定时才返回摘要，预览不会上传或提交；'
    'flowchart 离线读取与 GUI 同源的内置请假审批流程图，无需账号或平台 GUID，不代表实时审批路径；本人请假列表、详情与审批记录可读，detail --with-approvals 返回同 GUI 的审批时间线，区分空记录和未能读取；详情默认省略学号、宿舍、性别及本人/家长电话，仅同时指定 --show-sensitive --force 且核验申请人与记录匹配后才返回；详情报告材料是否已上传及 GUI 是否显示签章证明入口，不返回材料引用，也不保证 PDF 已生成；GUI 共用草稿可查询、保存、清除和联网预览，并支持上传和导出材料；draft detach --force 仅移除选定账号本机草稿的材料引用，保留表单、不删除校方文件；提交须显式选择班主任并确认，回执不明时先核对列表；通过审批后可导出签章 PDF 原件或共用渲染的 PNG（需本地 PDFium），不覆盖已有文件、不回显下载地址；proof-link --show-sensitive --force 核验本人记录并查到 PDF 后才输出含个人信息的下载地址，不落盘；不提供撤回'),
  _home(
    'aa',
    'AA算账',
    'supported',
    ['aa'],
    '与 GUI 共用账本、成员净额和转账建议；列表及账本 JSON 附有与 GUI 同源的 display 投影（成员 detail 为学号·班级，另含成员活动摘要及开销垫付人/分摊人数/日期/金额文案），保留所有原始数值字段；成员和开销支持增删改，可用成员 ID 指定垫付人与分摊参与人；members editor [ID] 与 expenses editor [ID] 离线读取 GUI 新建/编辑预填，开销还返回候选成员；expenses preview 离线显示 GUI 同源的人均提示及每人精确分摊，不保存；delete-preview 离线展示垫付阻止、重分摊、不再计入结算或开销移除影响；self、import-roommates、backfill 分别添加本人、导入舍友、补全成员资料',
  ),
  _home(
    'zongce',
    '综合测评',
    'supported',
    ['zongce', 'materials'],
    '共用五育测算、手动输入、计入的德育及智育竞赛材料和教务成绩快照；--refresh-curriculum 可按 GUI 口径补取缺失的实践环节，不刷新成绩；志愿时长优先手填，否则可离线读取同账号同学年的共用快照，显式 --refresh-volunteer 才联网；--refresh-tice 仅读取实测体测用于本次计算，tice save 则将其回填到同账号同学年的共用账本（免测不写）；manual set 可局部更新手动项；rules 和 options 可离线读取规则、可选学年、权重预设和排名选项；材料明细及增删改见 materials',
  ),
  _home(
    'score-estimate',
    '分数估计',
    'supported',
    ['score-estimate'],
    '从课表导入和按培养方案补学分的预览返回与 GUI 共用的确认说明；没有待改课程时不显示确认。'
    '与 GUI 共用加权、估分、分项占比、未填期末时的总评区间及及格差值；可反推目标分、对照课程的加权贡献、编辑课程和分项、管理截止事项及备忘录、导入课表、补齐培养方案学分、预览及同步学习通作业；删课程、截止事项和备忘录图片可离线预览 GUI 同源的确认说明，实际删除须 --force；备忘录图片可通过 image-preview --json 离线读取已登记图片并返回 MIME 与 Base64（最多 4 MiB），不返回本机路径或备忘录正文；默认离线，--refresh-curriculum 可按 GUI 缓存优先口径补取培养方案，不刷新成绩；系统通知排期和图表绘制留给 GUI',
  ),
  _home('tice', '体测成绩', 'supported', [
    'tice',
  ], '与 GUI 共用本人分项、估分覆盖、四学年总评和缺项折算；可管理未来测试学年估分，estimate preview 按 GUI 换算原始成绩或分数，不联网、不保存；离线查两性别大学评分表与官方原文；已发布实测成绩需要联网'),
  _home(
    'materials',
    '材料库',
    'supported',
    ['materials'],
    '共用 GUI 的材料类型、列表分组、添加向导候选目录、计分、校验和账本；支持新增、局部编辑、删除及附件列出、导入、移除和导出；附件按登记索引导出到新文件且不覆盖已有目标；delete-preview 与 GUI 共用删除确认摘要，区分尝试清理和仍被引用而保留的附件；AI 识图预填返回待核对草稿；可按输入顺序将本地图片合成 PDF，不覆盖已有输出',
  ),
  _home('calendar', '校历', 'supported', ['calendar'], '可查教学周、教务月历、完整官方安排、GUI 同口径的学年时间线与逐日角标/事件详情；学年时间线按培养层次筛选（未知则不过滤），学籍条件和角标偏好取当前账号本地缓存及 GUI 共用设置，不联网刷新学籍；calendar day 支持 --year / --term 选择教务月历（含第二阶段），离线只读内置安排，区分未覆盖日期和无角标，不推断教务标注；calendar source 离线读取官方安排来源说明，查询结果另带本次来源及回退原因'),
  _home('rules', '规章制度', 'supported', ['rules'], '版本目录及筛选、带覆盖状态的全文检索、结构化正文、通知与附件互链；PDF 原件默认只返回路径，显式 --open 可交给系统查看器'),
  _home('campus-wiki', '江财校园百科', 'supported', [
    'wiki',
  ], '离线目录、标题和正文检索；区分未搜正文、完整、部分和正文不可用；返回原始 Markdown、GUI 同源的结构化正文和出处，支持按页内序号定位随包图片，也可用 image --preview --json 读取单张 WebP 的 Base64，不返回本机路径'),
  _home('site-nav', '网站导航', 'supported', ['sites'], '目录、筛选、全局收藏；与 GUI 共用未筛选的候选计数、去除收藏置顶重复行后的命中数及空态；sites open 仅允许精确匹配目录条目的 URL，并交给系统默认浏览器打开'),
  _home(
    'public-query',
    '公共查询',
    'supported',
    ['terms', 'timetable', 'free-time', 'public-options'],
    'AI 可按唯一名称查询教师/班级/课程/教室课表；教室需唯一匹配校区与教室；CLI 提供 GUI 的筛选候选与完整课表，格子返回 GUI 同源的大节序号、首行文字和拆分片段；本人空闲走账号课表缓存；可查班级或混合教师与班级的已知占用、共同空闲与最长连续空档，未取得全部课表时不确认共同空闲；班级课表和班级空闲支持培养层次筛选，默认本科，显式空值为不限；timetable --account-defaults 可按 GUI 账号预填本班或教室校区，未匹配不查更宽范围；public-options classes --account-defaults 只预填候选范围，不自动选班，free-time 继续接收用户选定的班级代码',
  ),
  _home(
    'free-classroom',
    '空闲教室',
    'supported',
    ['free-classroom', 'classroom-aliases'],
    'free-classroom rooms 单独提供 GUI 同源的校区教室目录、名称/类型搜索和楼层分组，返回可传给 --room 的教室码；复用 GUI 教室课表占用算法；--use-defaults 共用教务已发布学期的选择规则、我的校区、默认教学楼与当前时间选节；支持多星期/多节次、按楼层分组、区分全部所选日与仅部分日期空闲、按教室查看整学期排课条数、指定周占用与最长空档、整学期固定空档；可列出和登记 GUI 共用的别名、删除单个键，或用回执撤销一次登记（有冲突不写入，保留无关改动）；--room 可用教室名称和已登记别名定位实时清单中的教室，无法核对报表身份时不报空闲；两端都不包含临时借用等课表外占用',
  ),
  _home(
    'course-selection',
    '选课',
    'partial',
    ['course-selection'],
    '可选课程返回与 GUI「已选」同源的 alreadySelected，保留教务原始状态；JSON 的 display 和 --human 共用 GUI 的课程标题、明细和「已选／选择」文案，显示选择入口不代表允许提交；两端共用默认课程范围和年级/专业筛选规则。'
    'result / all 与 GUI 共用报表校验，维护页或不完整的报表返回 network_failed，不冒充没有已选课程。'
    'result / all 与 GUI 共用学分统计文案、已选课程标题、课程行摘要和确认空表后的提示，保留原有结构化字段。'
    'cancelled / timetable / expansion 与 GUI 共用空态校验与说明；不能确认结果时报错，课表与扩容总数可大于本页记录数。expansion 同时返回 GUI 的教务网页申请指引。'
    'optional 返回窗口状态和 GUI 同源的空结果原因，并提示何时可清空类别/属性或尝试包含已满课程。'
    'optional 的 listTitle 与 GUI 共用可选课程计数标题，保留教务总数、实际返回数、筛选后条数三个字段；没有可见课程时只显示空态。'
    'optional --reconcile-filters 在检索结果变化后按 GUI 规则保留仍有效的类别和属性；appliedFilters 标明实际使用的条件。默认仍严格校验。'
    'submit-preview 返回轮次引用 roundRef；正式选课须传回 --round-ref，和 GUI 共用轮次核对，同学期换轮次后须重新预览。'
    '选课和退选预览的 JSON confirmation 与 GUI 确认框共用标题、课程、核对明细、提示和勾选文案；--human 保留同源核对摘要。'
    'optional --with-credit-targets 的 creditTarget.displayText 复用 GUI 的逐门学分抵扣说明。'
    'sections 同次查询返回学期、轮次名称、选课窗口和 GUI 同源表单默认值；教材没有默认选择，窗口关闭不等同于没有教学班。'
    'submit-preview --human 与 GUI 确认框共用课程及教学班核对语句；'
    '教学班条目的 display 与 GUI 共用标题和明细，--human 同源；仅确认空表才返回 emptyMessage，无法识别的报表返回 network_failed。'
    'timetable、expansion、cancelled 的 display 和 --human 与 GUI 共用标题、人数/学分文案、教学班摘要及审核明细；原始字段仍保留。'
    '本学期与入学以来结果（含 GUI 同口径剩余学分）、被取消课程、可选课程、教学班、开课课表和扩容审核列表均可读；result/all --with-drop-status 附带 GUI 同口径的正选窗口及逐门退选菜单状态，--with-credit-gap 附带同屏毕业学分缺口；sections 接受 optional 返回的课程范围，沿同一范围读取教学班；session、scopes、quota 提供 GUI 同源轮次时段、课程范围及应修学分进度；credit-gap 可独立或离线读取 GUI 同源缺口卡和未修必修明细，无需选课轮次，optional --with-credit-targets 另附逐门课归类；依据不全时不猜；submit-preview 与 drop-preview 只读核对目标，正式选课与退选仍须显式确认、写前核验与写后对账；扩容申请仍由教务网页处理',
  ),
  _home(
    'chaoxing',
    '学习通',
    'partial',
    ['chaoxing', 'chaoxing-browser'],
    'chaoxing today 离线返回与 GUI 共用的今天工作台：进行中签到、待做与最近完成作业、未读通知及尚未匹配到作业的通知提醒，并提供作业扫描范围及本轮覆盖告警（稳定原因码和同源文案）；'
    'chaoxing courses 离线返回 GUI 同源的学期候选、显示计数和空态，按教学班区分作业已扫描、失败、待扫、往期跳过和未确认，不把未取到当作无作业；'
    'chaoxing works 返回 GUI 同源的筛选计数、扫描覆盖和空态说明；'
    'chaoxing notices 离线返回 GUI 同源的筛选标签、计数、旧数据告警和空态，不标记已读；'
    'chaoxing check-now --record 显式记录本机桌面设置可见的检查结果，不投递、不改桌面推送基线或轮询时间；'
    '课程作业与 GUI 共用排序：待做优先，同组按截止时间排序，未给日期排在组尾；'
    '作业对象的 display 与 GUI 作业行共用状态、逾期标记、截止和倒计时文案，保留平台原始 status；'
    '课程概览的 learningTools 列出 GUI 同源的按需读取入口、对应查询分区及讨论区不可读提示，不访问远端；讨论区不可读不代表没有话题；'
    '章节进度与 GUI 共用任务点摘要及取数范围提示；只能代表本次返回的章节，没有可解析章节时不当作已完成全课；'
    '课程学习统计保留真实零值，并与 GUI 共用指标展示值、每日访问标签和缺项列表；--human 逐项列出指标和每日访问，单独提示缺项；远端未返回任何可用统计时返回 unavailable；可能含姓名的 GUI 页头默认省略，显式 --show-sensitive --force 后才返回；'
    '章节进度区分未取得可解析章节与真实零进度，只统计本次取到的章节；与 GUI 共用待完成小节数及课件入口条件，不返回课件所需的内部凭据；'
    'slides --page N --preview --json 复用内核的课件页序校验及单页下载，仅返回指定页的 Base64 图片和页码，不写文件；'
    '通知详情 JSON 与 --human 返回 GUI 同源的标题、标签、时间、空正文/嵌入页说明及附件操作提示；区分关联作业、可预览或下载、发件人禁止下载及不支持的类型；'
    '通知与实时收件箱的附件、可信位图，以及快照与实时教学班的作业附件，沿用同一权限及格式判定；显式 --preview --json 才返回可预览 PDF 或图片的 Base64 正文，不落盘，普通列表与详情不返回正文；'
    '作业 draft-preview / submit-preview 只读核对最新题页和答案文件，返回 GUI 同源的作答统计和确认说明，不发送答案、不执行暂存或提交；'
    'clear-cache-preview 离线核对指定账号是否有快照及与 GUI 共用的清除边界；clear-cache 经确认才删除快照并丢弃本进程同账号会话，不影响其他进程或线上数据；'
    '学习空间浏览器只刷新已知 GET 的当前主文档；历史操作确认实际条目，读取源码、DOM 和截图时不返回已经跳离学习空间或跳回认证页的结果；'
    '学习空间浏览器在 --allow-actions 下支持受限滚动、白名单按键、唯一可见链接/按钮点击、普通文本字段填写、原生单选/多选下拉框选择、原生复选框与单选项设置、将明确指定的本地文件交给唯一可见原生文件输入框及脚本操作；文件路径、输入值和控件状态不回显，也不主动提交表单，网页仍可能因文件设置而立即上传；'
    'space 在会话落地页识别已知收件箱和课程入口的字面路由，给出相关命令；未知或含冲突时不猜，不输出原地址或执行导航；'
    'space inbox 的关键词、未读及置顶筛选与 GUI 共用规则，只限当前可取页；分别返回页内原始条数、匹配条数及独立的首页红点；'
    'space inbox NOTICE_ID 复用原生通知页的正文分块与附件语义，支持实时当前页的通知详情、允许下载的附件和可信位图，不标已读、不读写快照；'
    '课程章节、学习统计、资料、课件与签到统计支持 --live，可直接使用 space courses 返回的教学班键，不依赖本机快照；实时签到统计只读，不执行签到，安全验证后在本进程内停止至冷却结束；'
    '课程资料只在识别到合法空目录时返回 GUI 同源 emptyState；非资料页或读取失败返回 network_failed，不冒充空目录；'
    '资料目录返回 GUI 同源标题、行副标题、打开及下载状态；folderTrail 的逐层 entryKey 可复用来精确进入重名资料夹，不返回站方 ID 或签名；'
    'detail --section works --live 只查指定教学班的实时作业列表，与 GUI 共用待做优先和截止时间排序，不扫描其他课程或修改快照；'
    'detail --section notices --live 按 GUI 课程概览规则筛当前可取的收件箱页，保留覆盖范围，不标已读或修改快照；'
    '未指定 --live 时，单课 works 和 notices 分区读取 GUI 同源快照；返回一致的摘要、扫描状态或可用性及空态，不因本轮未取到数据而声称没有记录；'
    'work --live --course-key 仅从指定教学班的实时列表定位作业，不读写快照；支持读取、导出和预览；正式暂存／提交仍须 --force 并重新核对题页，回执不明不自动重试；'
    '会话过期且统一认证要求二次验证时，CLI 返回 auth_failed / mfa_required，用户可显式登录后重试；'
    '签到列表与 GUI 共用进行中分区、按课程分组的历史签到及每组小结，也共用空态和覆盖提示，区分筛选未命中、本轮读取失败、覆盖未确认和指定教学班无记录；'
    'refresh-signs-preview 离线核对 GUI 同源的批量更新说明，并列出当前账号快照里的预计教学班范围，不建立会话或更新签到；'
    '单条签到可按教学班精确定位并离线读取，返回与 GUI 同口径的状态、方式、时间、时长、是否进行及签到人数；联网未识别个人状态时标为 unconfirmed，不当作未签到；'
    'sign --live --course-key 可沿实时签到统计返回的活动键查个人状态和签到时间，不执行签到、不读写快照；活动必须在指定教学班唯一匹配；'
    'chaoxing-browser 的只读 JSONL history-state 返回可达的前进/后退方向，不返回历史地址；'
    'chaoxing-browser 与 ehall-browser 共用 JSONL snapshot：同一隔离探针摘要已核验的主文档及最多 10 个布局中可见、浏览器可访问的同源嵌入页；跳过跨源、不透明及可识别的登录文档。嵌入页每类最多 min(limit, 50) 项，文本最多 5,000 字符，截断显式标记，不返回嵌入页地址或 ID。'
    '控件值默认关闭，显式 includeValues:true 才读取受限类型的普通表单文本；可编辑正文不混入通用文案。无嵌入页动作，不等于站内业务契约；'
    '课程、作业、签到状态及通知读取 GUI 共用快照；课程列表支持按学期与关键词搜索并附课程作业预览；作业、通知和签到共用 GUI 搜索与筛选，签到可限定教学班并区分已知、未知和进行中；课程概览离线读取课程作业、通知、签到及扫描提示；可显式刷新、只检查通知并按 GUI 同源桌面账本预览会被推送的消息（不改快照或账本、不投递）、查课程进度和统计，或确认后只清除指定账号的本机快照；签到统计可按教学班刷新，也可确认后按当前学期或含往期批量更新，或按需查询单条个人状态（均不执行签到）；逐层浏览资料并导出允许下载的文件；可读通知正文与关联作业，导出允许下载的附件和受信任域内的位图；可读作业题页、可见的已答/未答统计及与 GUI 共用的暂存/提交资格、导出附件，显式确认后暂存或正式提交；资料、附件、通知图片和课件小节均可用稳定 entryKey 精确选择；CLI 用隔离 Edge/Chrome 浏览器采集课件，由 GUI 共用内核校验完整页序，可只查标题与页数，或导出整份 PDF 或指定页图片；通知 iframe 与外域图片不导出；chaoxing space 与 GUI 复用同账号会话，读取学习空间首页菜单；space inbox 在线读取收件箱与红点（不标已读），space courses 只取实时课程清单（不扫作业），均不读写快照；chaoxing-browser 使用同一账号的内存会话 Cookie 打开与 GUI 相同的首页，确认实际落点后才发 ready；以 JSONL 提供站内导航、DOM/源码/截图、历史及按需启用的点击/脚本；其余站内 WebView 入口和真实登录态尚未逐项验收',
  ),
  const CliFeatureCoverage('student', '我的', 'account', 'supported', [
    'student',
    'avatar',
    'status',
    'accounts',
    'login',
    'auth-qr',
    'logout',
  ], 'avatar 查看、显式导出、更换或移除 GUI 共用的本地账号头像；student 区分一卡通号、教务序号和真实学号，--full 读取更多教务学籍，--profile-cards 读取 GUI 同源的教务身份头部、头像形态及卡片，--with-data-center 联网读取与 GUI 同口径的来源和冲突。敏感字段须同时指定 --show-sensitive --force，银行账号及班主任电话还须对应来源的一卡通号匹配；证件照片文本字段也仅在本人学籍核验和双重确认后返回，不验证照片是否可用，也不返回图片附件。AI 工具不请求数据中心合并，也不返回受控字段。login 口令登录支持同一 CAS 会话内的短信与扫码二次验证；login --saved 与 GUI 共用已有账号的认证切换，复用有效会话，失效才用保存的口令重登，失败或取消不切换；accounts list 与「账户」页共用账号卡状态、登录动作、姓名首字或通用头像，区分读取失败和空列表，不输出凭据或头像文件；accounts use 只改离线选择；accounts sync-name 与 GUI 共用本人教务学籍核验，只同步所选已保存账号的本机显示名，不切号、不回显姓名；auth-qr 共用 GUI 的 CAS／微信二维码与扫码状态，手机确认不建立应用登录态，独立企业微信入口两端均未开放'),
  const CliFeatureCoverage(
    'overview',
    '数据一览',
    'home-overview',
    'supported',
    [
      'overview',
      'today',
      'calendar',
      'electricity',
      'net-fee',
      'network',
      'grades',
      'weighted',
      'volunteer',
    ],
    'overview 汇总首页卡片（含 GUI 首页学习通待交作业、志愿累计、本学年与上一学年时长对照）并保留逐项状态；未登录时只读内置校历和当天事件，不发起网络请求，个人卡片标记 not_logged_in；电费与网费余额分别取数，互不阻断；电费、网费余额和校园网流量按各自 GUI 口径回退到有效同身份快照，并标明刷新错误；志愿日期无法判定时两学年字段为 null；作业默认读取 GUI 共用快照，仅 --refresh 调用共享扫描流程，失败时回退可展示的同账号快照并标注刷新错误；部分扫描仍返回已取得的作业与警告；--cached 下排名与志愿时长读取共用快照，缺失或过期时单卡 cache_miss；系统小组件同步属于平台交互',
  ),
  const CliFeatureCoverage(
    'settings',
    '设置',
    'settings',
    'partial',
    ['settings', 'campus'],
    'settings sections 离线按 GUI 分节顺序列出 CLI 入口及未开放的操作；整页和单节都列出置顶「我的」对应的命令，不读取个人数据，不代表控件逐项等价。'
    'settings show 返回与 GUI 同源的校区候选和「生效范围」：校区偏好对电费默认校区、学校地址置顶及地图条目置顶的影响；campusEffects.display 和 --human 提供同源说明。'
    'campus hint 在线只读校区提示和冲突状态，campus sync 只补空；两者提供与 GUI 同源的已保存校区来源及冲突副标题。'
    'settings calendar-display 离线读取指定账号的入学年、培养层次及实际分节过滤；与 GUI 共用学籍归属核验和过滤规则。'
    'settings schedule-display 与 GUI 共用本学期周末课程统计，仅使用所选账号的课表缓存，区分无缓存和零门课；weekendVisibility 说明关闭显示仅收起该周无课的对应列。'
    'settings home-widgets 列出设置页同源的三种小组件和八档尺寸；dashboard、electricity、grades 可只读本账号缓存。dashboard 支持按所选尺寸返回可见格与隐藏项数量，electricity 和 grades 按尺寸预览实际文案字段。Android 固定操作和已放置计数不从 CLI 推断。'
    'settings default-building 查询 GUI 同源的校区和楼房目录，按相同预选和校验规则保存，或仅清除本地偏好；楼房目录加载失败时保留校区候选和已存偏好，区别于目录成功返回为空。'
    'settings show 的 bottomNavOptionsBySlot 区分 GUI 中央导航条与左右圆钮的候选项，保留原有配置兼容性。'
    '主题存档缺失或无效时，GUI 和 CLI 按字段独立回落到跟随系统或校红，不改写存档；settings show 的 themeModeOptionDetails 和 themeAccentOptionDetails 返回 GUI 同源的中文候选项，模式含说明，原 ID 数组仍保留。'
    'settings alerts-status 区分全部关闭、尚未检查和已有检查记录，保留同账号的历史分项结果。'
    'settings notice-push-status 离线返回与 GUI 共用的开启、当前冷却和检查状态，保留历史账本值但不把过期冷却当成仍在暂停。'
    'settings show 的 alertOptions 离线返回 GUI 同源的电费判断方式及阈值档位、网费提前提醒档位和手动到期日选择范围；不会覆盖超出选择范围的已保存日期。'
    'settings show 还离线返回 GUI 同源的课前提醒提前量与学习通消息检查间隔候选项及显示标签。'
    'settings show 的 windowBarOptions 返回 GUI 同源的三键风格、说明和默认位置；CLI 只写偏好，不向正在运行的窗口发系统消息。'
    'settings window history 查询运行中 Windows GUI 的标题栏历史分支；可按同一规则前进、后退或选择节点，不返回内嵌网页地址。'
    'class-reminder-test-preview 离线返回 Android 测试提醒的示例内容与预定时序，不发送或探测权限；class-reminder-guidance 可选传入厂商名，离线读取 GUI 同源的后台保护说明及设置入口文案，不访问设备或打开系统设置。alerts-test-preview 返回 GUI 系统通知测试按钮使用的标题和正文，不发送通知。'
    'settings alerts-test-send / notice-push-test-send 通过运行中的 Windows GUI 发一条与设置页相同的测试通知，只确认系统接受，不保证显示，不修改账本或开关；区分无匹配宿主、明确拒绝与回执未知，回执未知不自动重试。'
    'settings alerts-check-send 复用运行中 Windows GUI 当前账号的“立即检查一次”，提供候选、尝试、系统接受数量和写账回执，不确认通知显示。'
    'settings notice-push-check-send 以同一方式复用 Windows 学习通正式检查；首轮只记账，后续检查按同一账本去重。'
    'homeworkDeadlineOptions 返回首页作业倒计时的阈值范围及阈值前后共用的格式候选。'
    'settings guid guide 离线读取 GUI 同源的平台标识用途、隐私提醒和清除确认，不读取任何标识。'
    'settings guid status 离线返回 GUI 同源的配置状态、脱敏提示和操作标签，不进入获取向导。'
    'settings ims-session refresh 续期失败时返回与 GUI 共用的探活标签和刷新结果文案，保留稳定错误码和探活枚举，不返回令牌或原始异常。'
    'backgroundOptions 和 homeAppearanceOptions 返回 GUI 同源的背景遮罩、模糊、区域卡片样式及滑杆档位、默认值和当前可调状态；不返回图片路径，也不限制已有 CLI 写法。'
    'homeLayoutOptions 和 homeAppearanceOptions 返回 GUI 同源的布局候选、侧栏四个位置和移动端形态、桌面宽度阈值，以及侧栏控件是否在设置页显示；不读取当前 GUI 窗口。libraryEducationAnswerModeOptions 返回入馆教育答题模式候选和说明。'
    'settings background 显式读取图片路径与 GUI 同源的文件状态，区分未设置、文件存在及已设置但无法找到文件；不解码图片，也不清除旧路径。'
    'settings reset KEY 可单独恢复背景遮罩、背景模糊、区域卡片间距、圆角或毛玻璃强度，不改其他设置。'
    'settings home-grid 可查看指定列数的显示布局、导入整份布局或恢复默认；edit --stdin 复用 GUI 移动/挤开/合并、抽出单格和沿缝拆分规则，并以 expectedSavedLayout 做并发保护；undo --stdin 可撤销且同样校验当前存档。'
    'CLI 可读写与 GUI 共用的外观模式、五档主题强调色、应用与历史开屏背景（含遮罩和背景模糊）、窗口三键与托盘关闭行为、主页布局（含首页宫格聚合布局的查看、按 GUI 规则重排预览、严格校验后导入与显式确认重置）及侧栏与区域卡片外观、底部导航、校区与地图风格（浅色/深色/跟随主题）、校历与课表显示、作业倒计时、入馆教育答题模式、公共查询默认教学楼、AI、上课提醒、通知预警和学习通推送偏好；平台 GUID 可查询掩码、经 stdin 设置或显式确认清除；可查看本地教务会话状态或在线探活并按需续期，不输出令牌；'
    'settings sections alerts 离线列出 GUI 预警选项和两端静态平台说明，不读取设备状态；'
    'alerts-status / notice-push-status 只读同账号本机桌面账本中的上次检查、预警分项状态或学习通推送结果，不改变账本；alerts-check 与 Windows GUI 共用在线取数和判定，默认只预览，--record 显式记录同账号账本但不投递系统通知；class-reminder-plan 与 Android GUI 共用排期算法，使用本机同账号课表及内置校历离线预览未来七天；系统通知调度及权限操作由 GUI 处理',
  ),
  const CliFeatureCoverage(
    'library-sync',
    '图书馆云同步',
    'settings',
    'partial',
    ['library-sync'],
    'local-status 离线返回与 GUI 同源的账号门槛、成功上传时间、本机比对与最后一次上传的回执文案；指定其他账号时分别标明所选账号和 GUI 当前账号的比对，不回显学号，也不核对当前云端。'
    'status、恢复预览及恢复回执返回与 GUI 共用的快照摘要，不输出订阅词原文。'
    'status 只读一次云端，同时返回槽位校验；与恢复预览一样区分没有可恢复快照和读取失败。'
    'auto-upload --if-changed 可供无 GUI 的脚本显式触发：使用同账号的已验证完整上传基线，本机无变化或无法核对时不建立远端会话；仍须开启自动同步并遵守冷却和每日配额。'
    '正式恢复须显式指定预览时的账号及 snapshotId；GUI 在确认期间切换账号则中止。'
    'enable --cached 和 clear --cached 可离线读取 GUI 同源的开启告知与清理确认；离线不知道云端订阅词条数，返回 null，清理不关闭自动同步。'
    'GUI 与 CLI 都可在退出登录后关闭本机自动上传，不访问图书馆或清除云端；CLI disable 传入 --account 时须与当前账号一致。'
    '正式清理须用 --account ID --force 显式指定已确认的账号；GUI 在确认期间切换账号则中止。'
    '手动与自动上传沿用内核的容量与读回校验分类，通过 error.details.reason 区分未写入和写后未确认。'
    'CLI 可离线查看本机开关、上传时间、最近一次上传回执与自动配额，并与 GUI 共用账号级比对：报告本机是否有别于上次读回验证的完整上传，不保证与当前云端一致。按同一告知清单明确开启或直接关闭自动同步；可查看云端快照、手动上传、预览并确认恢复或清理。恢复预览与 GUI 共用快照摘要、覆盖范围和留档说明；正式恢复共用版本核对和留档流程，确认须回传预览的 snapshotId，版本变化或留档失败均中止；auto-upload 可离线预览或显式执行一次，两端共用开启、冷却及每日配额判断。云端写入开始后超时返回 outcome_unknown，不再发送后续写请求；变更后防抖与回前台自动上传仍由 GUI 执行',
  ),
  CliFeatureCoverage(
    'platform-picker', '原生平台选择器', 'navigation', 'supported', const ['platforms'],
    'platforms --cached 离线列出${NativePlatform.values.map((p) => p.title).join('、')}。'
    '教务和综合管理菜单与 GUI 共用标签和顺序，数据中心直达概览。'
    '仅返回下一步命令参数，不自动取数。智慧江财网页子服务另行验收。',
  ),
  const CliFeatureCoverage(
    'window-chrome',
    '窗口、托盘与页面过渡',
    'desktop',
    'partial',
    ['settings'],
    'settings window history 还列出 GUI 显式开放的页面；history open PAGE_ID 可通过同一跳转入口打开尚未访问的页面。'
    'settings window toggle-maximize 共用标题栏最大化按钮的切换规则；返回 targetMaximized 和实测窗口状态，窗口隐藏或最小化时须先 show。'
    '新版宿主的 close 和 quit 回执确认 Windows 已接受关闭消息入队。原生明确拒绝时返回 unavailable，收不到回执时返回 outcome_unknown。'
    'settings window status 的 trayMenu 由 Windows 原生托盘提供，包含实际菜单顺序、名称、可用状态和默认项；show / hide 共用原生托盘动作。'
    '可通过同数据目录下运行中的 Windows GUI 查询窗口状态，最小化、最大化、还原、隐藏到托盘或重新显示；这五个动作的 executionConfirmed 表示回执中的原生状态已达到目标，不证明获取焦点。settings window close 遵循当前 GUI 的关闭偏好，quit --force 与托盘退出相同。settings window history 查询当前会话的应用路由历史，支持后退、前进及跳转到可恢复节点，不输出 WebView 地址。关闭或退出后可另查窗口或进程状态，导航回执只确认宿主接收；托盘菜单呈现与页面过渡仍属于 GUI 交互；窗口与托盘偏好见 settings，业务通知不属于此项',
  ),
]);
