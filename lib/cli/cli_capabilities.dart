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
    'ai chat --live 可在 stderr 按 JSON 行输出共享对话的临时正文进度，最终结果不变。'
    '可新增、局部编辑、切换及明确确认后删除 GUI 共用的配置档；API Key 从标准输入接收且不回显。连接测试与实时模型候选复用 GUI 客户端，离线仅返回预设。可离线读取或确认后清除显式指定账号的 GUI 本机对话；也可显式续聊，发送可见历史并追加完整问答，不重发历史工具协议数据。多轮对话共用编排，只从 CLI 命令表发现只读工具，含教师/班级/课程/教室课表名称解析；教室查询必须唯一匹配校区和教室，个人工具按账号显隐。GUI 注册的领域工具均有 CLI 对应项；GUI 确认式设置变更与页面跳转按钮属于仅 GUI 交互，不暴露为 CLI AI 工具（覆盖守卫：test/cli_ai_tool_coverage_test.dart）',
  ),
  _home('fill-form', '填表助手', 'supported', [
    'fill-form',
  ], '与 GUI 共用 DOCX 字段识别、学年自动建议与导出；默认只读本地，显式 --refresh-volunteer 可按同一校历口径刷新志愿时长，失败时回退同账号同学年快照；支持手动覆盖、清空与导出新文件，系统文件选择和分享留给 GUI'),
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
  ], '周课表与 GUI 共用默认周、日期锚点、教学周上界、实时优先校历、假期、补课取源及调课投影；--template 查看整学期模板及单次调课提示，--all 显示已调走或停课占位；--cached 严格离线，并按课表周次回退。结构化输出含完整作息表及课次起止节次；另有当天课程、上课实况和按账号/学期读写的调课记录；reschedules clear 显式确认后只清指定账号和学期。网格布局和分页手势属于呈现'),
  _home('grades', '成绩', 'supported', ['grades', 'weighted', 'transcript'], '与 GUI 共用查询筛选、课程加权/GPA、推免加权、课程地位、贡献排序与临时重修模拟；加权排名支持读取共用离线快照，类型 1 返回人数、比例与分母来源；成绩单可显式投递到邮箱，并提供同一学信网验证入口'),
  _home('graduation', '毕业学分', 'supported', ['graduation'], '毕业报告、必修与实践完成门数、选修分项和在修进度可读；离线复用同账号教务要求表快照'),
  _home('ehall', '智慧江财', 'partial', [
    'ehall',
    'ehall-browser',
  ], '门户提供原始读取、DOM 快照、PNG 截图、历史导航和 GET 页面刷新；navigate 返回实际门户落点（不含查询参数或片段），不把认证回调或站外落点报成成功；可显式启用点击/脚本操作；各项门户服务仍无结构化契约'),
  _home('campus-address', '学校地址', 'supported', ['campus'], '地址、邮编和我的校区偏好可访问；campus sync 返回当前账号在学工系统的校区，并仅在空设置时写入，沿用 GUI 的手选优先规则'),
  _home('campus-map', '校区地图', 'supported', [
    'campus-map',
  ], '随包矢量数据及官网原图可访问；默认矢量校区与官网原图置顶顺序跟随 GUI 共用的「我的校区」偏好；绘制和缩放留给前端'),
  _home('volunteer', '志愿时长', 'supported', ['volunteer'], '本人活动（含 GUI 同源日期文案）、累计认定时长、分数、进度比例与达标档位可读；可原样下载认定登记表到指定路径，系统分享留给 GUI'),
  _home('second-class', '第二课堂', 'supported', ['second-class'], '本人成绩、学分预警和 GUI 同源的总进度与各板块进度可读；成绩单抬头默认省略，只有同时指定 --show-sensitive --force 且学号与所选账号一致才返回'),
  _home('competition', '学科竞赛', 'supported', [
    'competition',
  ], '本人申请、公示、比赛、奖项、团队成员均可查；显式确认后可上传证书并提交个人/团队申请或删除本人申请，写后核对；详情提供附件地址，不启动浏览器'),
  _home('recommendation', '推免成绩', 'supported', [
    'recommendation', 'rules',
  ], '离线读取推免加权、加分规则、自动带入材料与挂科记录；免登录搜索加分目录并生成草稿；可增删改手填记录、忽略或恢复材料、读取规则原文'),
  _home(
    'competition-award',
    '竞赛奖励',
    'supported',
    ['competition-award', 'rules'],
    '离线共用 GUI 的竞赛奖励报告、日期范围、材料自动带入与金额计算；可搜索目录并预填、登记前测算、增删改手填记录、忽略或恢复材料及维护经验系数；规则原文可按文档 ID 读取',
  ),
  _home('jh-read', '蛟湖阅读', 'partial', ['jh-read', 'library-edu'],
    '本人 SSP 考核记录可读，姓名、学号、学院和班级仅在 --show-sensitive 时输出；入馆教育成绩、章节进度、排行榜（含 GUI 同源榜首名次）和个人资料可读，可显式重建指定账号会话；summary 与 GUI 同口径返回本次成绩，单项读取失败不丢弃另一项；'
    'chapter 只读取首页列出的目标章地图和同账号本机线索进度，两端共用未解锁判定，CLI 返回上一章 ID；本地题库题数可离线读取；可显式确认后阅读并记进度，返回与 GUI 共用的正文图片地址，章节视图也返回线索图标地址；image 可用这些地址单张导出公开位图，不登录、不重新记录阅读、不覆盖文件；考试支持手动逐题答题、题库优先探底和自动重开；exam-pass 提供单章流程，exam-pass-all 按服务端顺序串行通过并在首个未通过章节停止；CLI 可按上一题回执使用可用道具重答；题库条目管理没有 GUI 可见入口，未作为 CLI 功能开放'),
  const CliFeatureCoverage(
    'read-credit',
    '阅读学分',
    'library-edu',
    'partial',
    ['read-credit', 'cxstar'],
    '平台总览、四类明细及 GUI 同源四部分实时进度可读；学分说明免登录、可离线读取；畅想之星支持统计、阅读记录、书架分类、热搜、分页书单/检索、逐书目录/续读位置/报告；两端共用个人会话重建和本机手工回退令牌管理，CLI 只从 stdin 接收令牌；可显式开启一次个人阅读会话并保存续读位置、导出单页加密 PDF 或用本机 PDFium 渲染 PNG，也可在前台交互终端查看同源目录、按页定位和来回翻页；'
    '首次到达各页时导出，重复翻页不覆盖文件，越界提示不退出；自动保存续读位，每 60 秒发阅读心跳并刷新 GUI 同源的今日已计分钟数；阅读会话可能记入平台时长，必须显式 --force，终端关闭或超时会停止心跳；GUI 内嵌阅读与 CLI PNG 导出共用加密页打开逻辑',
  ),
  _home(
    'data-center',
    '数据中心',
    'supported',
    ['data-center'],
    '个人概览、扩展模块、子页面及基础信息可读；关系卡与 GUI 共用排序、同班/舍友合并人数及同年级占比，名单可筛选；可重新建立指定账号的会话；班主任电话默认脱敏，基础信息与子页面敏感字段省略',
  ),
  _home('electricity', '宿舍电费', 'partial', [
    'electricity',
  ], '余额、宿舍目录、本机选房与确认后的线上绑定可用；screen 共用 GUI 电费详情页的自动查房规则，返回本机记忆、实际查询房间、余额与最近 20 条充值记录；buildings 省略校区时复用 GUI 的账号房间记忆及我的校区预选，building-rooms 复用整栋分层查询；check --recharge-room 经身份核验后只读查询校方充值绑定房间电量；records 独立分页读取本机记住房间或经身份核验的校方充值房间，失败不冒充无记录；首页在线余额共用 GUI 的读数差值规则，本机宿舍记忆和余额快照可离线读取；可查充值条件及 GUI 快选金额，用 recharge-preview 核对指定房间、金额和扣款方式而不扣款，并显式确认后从校园卡充值；省略身份凭据及原始支付回执，回执不明时须先核对记录'),
  _home(
    'network',
    '校园网',
    'partial',
    ['network', 'net-fee'],
    '本人概览、账户资料、流量、账单、充值记录、在线会话、近期/区间上网记录、绑定设备、资费、业务办理/报停/复通/套餐记录及可选套餐可读；profile 与 GUI 共用本人账号核验及证件号掩码，上网密码默认掩码，仅 --show-password --force 显示；报停、复通、套餐预约、会话下线、设备解绑、修改上网密码和个人资料更新与 GUI 共用内核，资料更新必须由标准输入明确提供四个非空字段；可读网费充值说明、预览金额，显式确认后可发起微信扫码订单或从本人校园卡直接扣款；微信订单可在同一次 CLI 调用内查单和补导二维码，不保存或接管其他进程的收银台会话；usage 返回与 GUI 同口径的本周期流量变化文案，离线 usage --cached 返回 GUI 同源快照及保存时间；取消预约未接入 GUI 或 CLI；不输出会话凭据和内部标识',
  ),
  const CliFeatureCoverage(
    'net-fee',
    '网费余额',
    'home-overview',
    'supported',
    ['net-fee'],
    '余额、与上次成功余额的变化量（balanceChange，元；无变化或缓存不可得时为 null）及充值记录复用 GUI 双源汇总；--cached 严格只读本地快照；另可读取充值答疑/须知，离线读取与 GUI 同源的常用金额、目标余额档位及支付方式，预览充值金额及给定余额时的预计到账余额；'
    'web-pay 离线生成 GUI 同源的校方备用充值网页地址，预填账号与金额，不启动浏览器、不下单；微信订单和校园卡扣款功能见校园网',
  ),
  _home('mail', '我的邮箱', 'supported', [
    'mail',
  ], '邮箱地址与学校下发的初始密码可读取；默认掩码，显式 --show-password 才返回明文'),
  _home('leave', '请假', 'supported', [
    'leave',
  ], '本人请假列表、详情与审批记录可读；GUI 共用草稿可查询、保存、清除和联网预览，并支持上传和导出材料；提交须显式选择班主任并确认，回执不明时先核对列表；通过审批后可导出签章 PDF 原件或共用渲染的 PNG（需本地 PDFium）；不覆盖已有文件，不提供撤回'),
  _home(
    'aa',
    'AA算账',
    'supported',
    ['aa'],
    '与 GUI 共用账本、成员净额和转账建议；成员和开销支持增删改，可用成员 ID 指定垫付人与分摊参与人；self、import-roommates、backfill 分别添加本人、导入舍友、补全成员资料',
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
    '与 GUI 共用加权、估分、分项占比、未填期末时的总评区间及及格差值；可反推目标分、对照课程的加权贡献、编辑课程和分项、管理截止事项及备忘录、导入课表、补齐培养方案学分、预览及同步学习通作业；默认离线，--refresh-curriculum 可按 GUI 缓存优先口径补取培养方案，不刷新成绩；系统通知排期和图表绘制留给 GUI',
  ),
  _home('tice', '体测成绩', 'supported', [
    'tice',
  ], '与 GUI 共用本人分项、估分覆盖、四学年总评和缺项折算；可管理未来测试学年估分，离线查两性别大学评分表与官方原文；已发布实测成绩需要联网'),
  _home(
    'materials',
    '材料库',
    'supported',
    ['materials'],
    '共用 GUI 的材料类型、列表分组、添加向导候选目录、计分、校验和账本；支持新增、局部编辑、删除及附件列出、导入和移除；AI 识图预填返回待核对草稿；可按输入顺序将本地图片合成 PDF，不覆盖已有输出',
  ),
  _home('calendar', '校历', 'supported', ['calendar'], '可查教学周、教务月历、完整官方安排、GUI 同口径的学年时间线与逐日角标/事件详情；学年时间线按培养层次筛选（未知则不过滤），学籍条件和角标偏好取当前账号本地缓存及 GUI 共用设置，不联网刷新学籍；缺失日期不猜；离线只有内置学期安排，不读取教务月历、学年时间线或逐日角标'),
  _home('rules', '规章制度', 'supported', ['rules'], '目录、检索、正文可读'),
  _home('campus-wiki', '江财校园百科', 'supported', [
    'wiki',
  ], '目录、标题和正文检索、正文 Markdown'),
  _home('site-nav', '网站导航', 'supported', ['sites'], '目录、筛选和全局收藏；不在 CLI 内打开网页'),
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
    '本学期与入学以来结果（含 GUI 同口径剩余学分）、被取消课程、可选课程、教学班、开课课表和扩容审核列表均可读；session、scopes、quota 提供 GUI 同源轮次时段、课程范围及应修学分进度；credit-gap 可独立或离线读取 GUI 同源缺口卡和未修必修明细，无需选课轮次，optional --with-credit-targets 另附逐门课归类；依据不全时不猜；submit-preview 与 drop-preview 只读核对目标，正式选课与退选仍须显式确认、写前核验与写后对账；扩容申请仍由教务网页处理',
  ),
  _home(
    'chaoxing',
    '学习通',
    'partial',
    ['chaoxing'],
    'chaoxing today 离线返回与 GUI 共用的今天工作台：进行中签到、待做与最近完成作业、未读通知及尚未匹配到作业的通知提醒，保留部分扫描与通知不可用标记；'
    '课程学习统计保留真实零值，并与 GUI 共用缺项列表；远端未返回任何可用统计时返回 unavailable；可能含姓名的 GUI 页头默认省略，显式 --show-sensitive --force 后才返回；'
    '章节进度区分未取得可解析章节与真实零进度，只统计本次取到的章节；与 GUI 共用待完成小节数及课件入口条件，不返回课件所需的内部凭据；'
    '通知详情区分发件人禁止下载与附件本身不支持下载；'
    '单条签到可按教学班精确定位并离线读取，返回与 GUI 同口径的状态、方式、时间、时长、是否进行及签到人数；联网未识别个人状态时标为 unconfirmed，不当作未签到；'
    '课程、作业、签到状态及通知读取 GUI 共用快照；课程列表支持按学期与关键词搜索并附课程作业预览；作业、通知和签到共用 GUI 搜索与筛选，签到可限定教学班并区分已知、未知和进行中；课程概览离线读取课程作业、通知、签到及扫描提示；可显式刷新、只检查通知并按 GUI 同源桌面账本预览会被推送的消息（不改快照或账本、不投递）、查课程进度和统计，或确认后只清除指定账号的本机快照；签到统计可按教学班刷新，也可确认后按当前学期或含往期批量更新，或按需查询单条个人状态（均不执行签到）；逐层浏览资料并导出允许下载的文件；可读通知正文与关联作业，导出允许下载的附件和受信任域内的位图；可读作业题页、导出附件，显式确认后暂存或正式提交；资料、附件、通知图片和课件小节均可用稳定 entryKey 精确选择；CLI 用隔离 Edge/Chrome 浏览器采集课件，由 GUI 共用内核校验完整页序，可只查标题与页数，或导出整份 PDF 或指定页图片；通知 iframe 与外域图片不导出；chaoxing space 与 GUI 复用同账号会话，读取学习空间首页菜单；space inbox 在线读取收件箱与红点（不标已读），space courses 只取实时课程清单（不扫作业），均不读写快照；其余站内 WebView 导航仍未适配',
  ),
  const CliFeatureCoverage('student', '我的', 'account', 'partial', [
    'student',
    'avatar',
    'status',
    'accounts',
    'login',
    'auth-qr',
    'logout',
  ], 'avatar 查看、显式导出、更换或移除 GUI 共用的本地账号头像；student --full 读取更多教务学籍，--with-data-center 联网读取与 GUI 同口径的来源和冲突。敏感字段须同时指定 --show-sensitive --force，银行账号及班主任电话还须对应来源的一卡通号匹配；学籍照片与路径不输出。AI 工具不请求数据中心合并，也不返回受控字段。login 口令登录支持同一 CAS 会话内的短信与扫码二次验证；login --saved 与 GUI 共用已有账号的认证切换，复用有效会话，失效才用保存的口令重登，失败或取消不切换；accounts use 只改离线选择；auth-qr 共用 GUI 的 CAS／微信二维码与扫码状态，手机确认不建立应用登录态，独立企业微信入口两端均未开放'),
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
    ['settings'],
    'CLI 可读写与 GUI 共用的外观模式、五档主题强调色、应用与历史开屏背景（含遮罩和背景模糊）、窗口三键与托盘关闭行为、主页布局（含首页宫格聚合布局的查看、按 GUI 规则重排预览、严格校验后导入与显式确认重置）及侧栏与区域卡片外观、底部导航、校区与地图风格（浅色/深色/跟随主题）、校历与课表显示、作业倒计时、入馆教育答题模式、公共查询默认教学楼、AI、上课提醒、通知预警和学习通推送偏好；平台 GUID 可查询掩码、经 stdin 设置或显式确认清除；可查看本地教务会话状态或在线探活并按需续期，不输出令牌；alerts-status / notice-push-status 只读同账号本机桌面账本中的上次检查、预警分项状态或学习通推送结果，不改变账本；alerts-check 与 Windows GUI 共用在线取数和判定，预览已开启的预警而不投递或写账；class-reminder-plan 与 Android GUI 共用排期算法，使用本机同账号课表及内置校历离线预览未来七天；系统通知调度及权限操作由 GUI 处理',
  ),
  const CliFeatureCoverage(
    'library-sync',
    '图书馆云同步',
    'settings',
    'partial',
    ['library-sync'],
    'CLI 可离线查看本机开关、上传时间、最近一次上传回执与自动配额，并与 GUI 共用账号级比对：报告本机是否有别于上次读回验证的完整上传，不保证与当前云端一致。按同一告知清单明确开启或直接关闭自动同步；可查看云端快照、手动上传、预览并确认恢复或清理。恢复与 GUI 共用版本核对和留档流程，确认时必须提供预览返回的 snapshotId，版本变化或留档失败均中止；auto-upload 可离线预览或显式执行一次，两端共用开启、冷却及每日配额判断。云端写入开始后超时返回 outcome_unknown，不再发送后续写请求；变更后防抖与回前台自动上传仍由 GUI 执行',
  ),
  const CliFeatureCoverage(
    'window-chrome',
    '窗口、托盘与页面过渡',
    'desktop',
    'gui-only',
    [],
    '仅标记交互呈现；窗口与托盘偏好见 settings，业务通知不属于此项',
  ),
]);
