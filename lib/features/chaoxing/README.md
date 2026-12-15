# 学习通（`lib/features/chaoxing/`）

用户 2026-09-19 立项，原话：

> 我发现了一个接入学习通内容的方法，原智慧江财网页里有一项叫"网络教学"，然后会跳到江财教学网，
> 然后可以从"本科生入口"/"学习空间"跳到学习通，这样我们就可以接入学习通的作业信息与通知消息了

## 当前实现（2026-11-11 重构）

用户确认全部功能保留，UI 与交互整体重做，暂存 / 正式提交继续必须先确认。详细范围与验收见 [重构分册](../../../docs/agents/58-学习通全面重构.md)。下文按日期记录的旧界面与接口探索用于留档，当前实现优先以本节和生产代码为准。

- 主页为「今天 / 作业 / 通知 / 课程」四分类；今天页以进行中签到和截止最近的作业优先，紧凑计数在行动项后。总览及已访问分类由同一 IndexedStack 保留搜索、筛选和滚动状态；指标快捷筛选按类别隔离。
章节页会解析每节官方`toOld`里的knowledgeId和章节页enc；有可靠标识的任务点显示“查看任务点”，通过统一认证内嵌WebView打开官方studentstudy/transfer只读页面，不在App内伪造任务点内容，也不自动提交或记录进度。
- 课程列表主行点击直接进入课程工作区；课程概览显式提供“章节与任务点 / 学习记录 / 课程资料 / 讨论区”快捷入口，减少仅靠顶部窄分类条发现功能的认知负担。“作业 N 条”是独立展开/收起控件，仅展开缓存行。章节 / 资料 / 学习记录仍仅主动打开对应分类才读取。
- 讨论区入口和分类保留，但现有 `getTopicList` 返回「你没有权限操作」，需独立 `Discuss.circle` 会话；由于缺少可验证的只读WebView请求隔离，本模块不嵌入带写操作的原讨论页面，也不把权限失败伪装成没有话题。
- 签到记录归属每门课程：课程概览的“签到记录”入口与课程内“签到”分类只显示本课本班；进入课程/切换签到仅过滤缓存，不自动请求。签到使用个人统计列表，一课1个GET同时读取全部记录与个人状态；“更新本课签到”直接刷新本课，不逐活动补查、不扫描其它课程。统计页userStatus为0/null/false/空串/字段缺失时按页面dealSignStatus显示“缺勤(未参与)”，计入缺勤；只有未知非空码或旧缓存无状态才显示状态未知。主页保留进行中提醒和计数快捷入口，历史记录从课程进入，不再提供全局签到子页。
- 作业详情的暂存 / 正式提交与答题计数固定在底部，可在长卷任意位置操作；dirty退出增加“暂存后退出”，仅平台明确成功才退出并显示回执，列表标明下次同步更新。写协议、结果未知不重试、失败答案保留不变。
- 作业题页中带HTTPS链接的附件、通知中的云盘文件附件可点入统一预览/下载页；PDF/图片可原位预览，其它文件保存后交给系统打开。只有用户主动点查看/下载才发请求；会话Cookie仅投递给可信学习通域，CDN重定向逐跳校验，最大50MB；保留 `forbidDownload` 并发件人禁止时禁用下载，不改变通知已读状态。某些旧页面只给附件名时如实展示、不猜文件地址。课程“资料”分类现在可逐层进入资料夹，并对站方标记`isdown=1`的文件提供下载按钮；走官方downloadData端点，下载后桌面保存到Downloads并可打开，Android交给系统分享/保存。跨mooc2→mooc1仅向受信任Chaoxing子域发域级登录态，跨到CDN逐跳校验且不带Cookie；仍受50MB上限约束，不调用资料移动/删除接口。
- `data/coordination/` 管会话单飞、扫描与快照操作串行；Provider 分为装配、Controller、详情与提交文件，原入口兼容导出同一实例。`presentation/widgets/` 管共享行、详情内容和编辑会话。
- 原 Mooc 数据源仍持有共享内存签名缓存，原 `ChaoxingStore` 负责快照，不增加请求频率或新的写接口。

## 已拍板的三项口径

| 维度 | 决定 | 理由 |
|---|---|---|
| 范围 | **课程 / 作业 / 通知 / 签到 + 课程详情** | 读取能力全部保留；不标已读、不签到、不改课程。作业暂存与正式提交是唯一例外，必须经过确认对话框。 |
| 入口 | **首页服务目录新增「学习通」磁贴 + 独立页** | 与其余服务同口径，不另开悬浮球/仪表盘卡 |
| 成本 | **扫全部课程（≈2 请求/课）+ 本地缓存** | 平台没有「全校作业」接口，只能逐课取；缓存让二次进入零请求 |

## 零密码链路（与图书馆那条**只差 refer 一处**）

| # | 跳/请求 | 得到什么 |
|---|---|---|
| 1 | `AuthRepository.getServiceRedirectUrl(ChaoxingEndpoints.casServiceUrl)` | 用 `app_data/auth.hive` 里已有的 `TGC\|<账号>` 换票 → `…/login_auth/cas/jxufe/index?ticket=ST-…` |
| 2 | 网关消费票据 → 200 一张「跳转中…」页 | 页内 `data` / `time` / `enc` 三个签名值（`parseGatewayBridgeParams` 解析，**标识符要回代到 `var` 声明**） |
| 3 | `GET /login_auth/cas/jxufe/login?data&time&enc` | `{"status":true}` —— **这一步下发 `.chaoxing.com` 域级 passport**：`UID/_uid/_d/vc3/uf/uname/fid/p_auth_token/xxtenc/cx_p_token/DSSTASH_LOG` |
| 4 | 跳 `https://i.chaoxing.com?data&time&enc` → 302 `/base?t=…` → 200 | 登录完成；**收件箱 token 就在这一页**（`chaoxingNoticeToken`） |

网关页的 `jumpToRefer(firstReferer, …)` 把 `init?refer=` 传进来的地址**原样回显**并跳过去
→ 落点客户端可控，这正是「同一条链、换 refer 就能拿学习通会话」的原因
（图书馆那条 refer 写 `/find/sso/login/jxufe/0?pageType=0`，这边写 `https://i.chaoxing.com`）。

⚠ **用户给的「智慧江财 → 网络教学 → 江财教学网」只是线索**：ehall（`ehall.jxufe.edu.cn`）
登录后**一个会话 cookie 都不下发**、9 个应用清单接口全 404，那条路走不通；真正可用的是上面这条
（不经过教学网页面，也不需要 fid —— `fid=1412` 只在将来要走
`passport2.chaoxing.com/login?fid=1412` 时才用得上，故留在 `ChaoxingEndpoints.fid` 备查）。

> **⚠ 2026-09-20 架构审查 ②：这段换证链的「逐跳循环」已上提到
> `lib/core/network/cas_walk.dart` 的 `walkCasRedirects`**（与阅读学分 / 畅想之星 / 图书馆 /
> 入馆教育共用一份）。本模块只保留**私有子协议**（都在 `afterResponse` 钩子里）：
> 落在网关域 → 重放桥接接口（`parseGatewayBridgeParams` + `status:true` 判定）→
> `CasHopGoto` **改跳**学习空间（下一跳地址是页面里算出来的，不是响应头给的）→
> 落在学习空间域 → 收工并建 `ChaoxingSession`；落到别的主机**直接抛错、不猜**。
> 跳数上限（`maxHops = 8`）与错误文案仍归本模块。行为由
> `test/chaoxing_data_test.dart` 的端到端换证链用例 + `test/cas_walk_test.dart` 守着。

## 数据来源与解析口径

| 数据 | 接口 | 要点 |
|---|---|---|
| 课程 | `GET mooc1.chaoxing.com/visit/courses` | 每门课**有两个**指向 `stucoursemiddle` 的 `<a>`（封面那个在前且为空）→ 解析**两趟**：先认 `a.courseName` 再回填 href |
| 作业入口 | `GET /visit/stucoursemiddle?courseid&clazzid&vc=1&cpi` | `enc`/`openc` **每课各不相同**，必须逐课抠；挑带 `openc` 的 `data` 属性，**不要** `status=` / `pageNum=` 变体 |
| 作业列表 | `GET /mooc-ans/work/getAllWork?<原样 query>` | **HTML**：`li > .titTxt > a.inspectTask[data]` + 三个 `span.pt5`（开始/截止/状态）+ `div.titOper`（已完成时 `90分`）。⚠ query 必须**原样拼进 URL**，走 `queryParameters` 会再编码 → 签名对不上 |
| 通知 | `GET notice.chaoxing.com/pc/notice/getNoticeList?s=<token>` | JSON，一次最近 20 条；发件人字段是 **`createrName`**（没有 `senderName`）、已读是 **`isread`**（小写 r） |
| 红点 | `GET i.chaoxing.com/base/getNoticeCount` | `msg` 是**布尔**不是条数（实测 20 条通知时也是 `false`）→ **不用于界面计数** |
| 签到记录与个人状态 | `GET mobilelearn.chaoxing.com/v2/apis/signStat/getActiveList` | `courseId/classId/puid/pageSize=9999`，`puid`从当前会话Cookie动态读取；JSON `data.list/total/pageNum`，一次返回本课记录及`userStatus`。校验完整性，未知码不当未签；活动`status`单独保存。**1 请求/课** |
| 我的签到状态 | `GET /widget/sign/pcStuSignController/preSign?activeId=&classId=&courseId=` | HTML；`<span class="greenColor">签到成功</span>` + `<em id="st">` 时刻；**1 请求/活动**，仅旧缓存或统计状态未知时用户显式查询兜底，不在刷新中自动遍历 |
| ⚠ 作废 | `POST /mooc-ans/api/workTestPendingNew` | 恒返回 `[]`（7 种变体全试过）→ 别拿它当「待做作业」筛选器 |
| ⚠ 未破解 | 通知翻页 | `lastGetId` / `lastPage` / `page` / `pageNum` 都返回同一页 → 只取第一页 |

字段与实测样本见 `reverse_engineering/学习通接口.md`。

## 目录结构

```
domain/            纯领域：课程 / 作业 / 通知 / 快照 / 文案（无 Flutter、无 Hive、无网络）
data/              会话、端点表、Cookie 罐、HTTP 客户端、仓库（编排）、缓存、刷新闸门
data/anti_corruption/   四个解析器：课程清单 HTML、作业入口 query、作业页 HTML、通知 JSON、签到（清单 JSON + 详情页 HTML）
data/datasources/       四个远端数据源：换证（auth）/ 课程与作业（mooc）/ 通知（notice）/ 签到（sign）
data/providers/          Dio、数据源、仓库、控制器、角标、刷新闸门
presentation/           主页 + 作业 / 通知 / 课程 / 签到四个二级页 + 共享行/卡组件
```

- `ChaoxingEndpoints` 是**全部地址的唯一出处**（守卫生效点见下）。
- `ChaoxingRepository` 的换票接缝是 `typedef ChaoxingTicketFetcher = Future<Either<Failure,String>> Function(String casLoginUrl)`
  —— 故意**不传整个 `AuthRepository`**：单测可以直接喂假票据，不必真联网（`libsp` 那边传的是整个
  repository，于是只能靠真实网络验证）。

## 会话、缓存与刷新

- **Cookie 按域匹配**（`SessionCookieJar`）：passport 是 `Domain=.chaoxing.com` 的**域级** Cookie，
  必须同时发给 `i.chaoxing.com` / `mooc1.chaoxing.com` / `notice.chaoxing.com`；而换证中间那几跳
  （`unified-auth.chaoxing.com` 的 `JSESSIONID`/`firstReferer`/`route`）是 **host-only，绝不外泄**
  —— 混发会把会话搞坏（`libsp` 踩过同源问题）。同名时**更具体的域赢**（host-only > 域级）。
- **会话不落盘**：`ChaoxingStore`（Hive box `chaoxing_<账号>`，单 key `snapshot`）只存**业务快照**，
  Cookie 只在内存里活一次刷新。
- `refresh()` 的容错口径：作业**逐课并发（4 路）**，单课失败**沿用上一次的旧作业**并记进
  `failedCourseKeys`；通知失败**沿用旧通知**、只把 `noticesAvailable` 置 false；课程清单取不到
  → 整次抛错。**任何失败都不落盘** —— 只有「取全了」的快照才覆盖缓存（见下「风控」）。
- **1 分钟自动刷新闸门** `chaoxingMinRefreshInterval`（口径照抄畅想之星）：首次进入 / 从子页返回 /
  回前台受限；手动下拉、错误卡重试、清除后重取不受限。窗口起点 = **上一次真的取到新数据的时刻**
  （界面那行「更新于 HH:mm:ss」同源）。

## 学习空间内嵌浏览器

学习通主页的「打开学习空间」入口使用 chaoxingBrowserSessionCookiesProvider 从当前内存会话取得浏览器 Cookie，交给共享 webViewScreenBuilderProvider 打开 ChaoxingEndpoints.spaceBase。只转移 .chaoxing.com 下的 passport 白名单 Cookie（凭据只留内存、按 HttpOnly 写入，不记录值）；网关 host-only Cookie 与无关 Cookie不会外带。首个页面导航在 WebView 完成 Cookie 写入后才开始。

## ⚠ 风控（「刷新会刷新没」的根因，2026-09-19 实测）

请求过密时超星会回 **`202` + 4527 B 的验证码挑战页**（`<title>提示页面</title>` +
`【9010】操作异常，请输入图片中的验证码`）。它长得像一次成功响应、`validateStatus` 全放行，
但正文里**既没有课程锚点、也没有 `getAllWork` 作业入口、更没有「暂无内容」空态标记** ——
首版把这种页面一律当**空结果**，于是：

1. 那几门课的作业**静默消失**（用户看到的「作业刷新会刷新没」）；
2. `refresh()` 又把残缺快照无条件写进 Hive → **好缓存也被覆盖**，退出重进都回不来；
3. 若这批里含 `/visit/courses`，就是**课程也一起空**。

实测触发与恢复口径（同一会话、同一批课程详情页）：

| 情形 | 结果 |
|---|---|
| 全并发 8 个 / 16 个 | **0 次风控** |
| 全并发 24 个 | **24/24 全中** |
| 触发后每秒探测一次 | **60 秒仍不恢复**（60/60 全是挑战页） |
| **匀速 2 请求/秒**扫 35 门课 | **第 31 门（≈62 个请求）起整段变验证码页** ← 决定性 |
| 稳态 1 请求/秒 × 20 个 | 0 次（但只发 20 个请求，没到预算） |

→ 结论有两条，**第二条改变了架构**：

1. 触发量是**累计请求数（≈60 个/窗口）而不是速率** —— 一次全扫 = 35 × 2 = **70 个请求 > 预算，必然撞墙**（慢到 2 请求/秒也一样）。所以不能只靠限速，必须**分批轮转**：
   `ChaoxingRepository.maxCoursesPerScan = 20`（每轮 ≤ 40 个请求，留够余量），游标滚动，
   没轮到的课沿用缓存里的旧数据并如实记进 `pendingCourseKeys`，下一轮从游标接着扫
   → 两轮覆盖 35 门。
2. **撞墙也不能丢数据**：每门课「只有**扫成功**才允许替换（哪怕是替换成空）」，
   其余（窗口外 / 失败 / 被拦下）一律把旧作业原样搬过来 → 刷新永远不会让作业凭空消失。

配套四件：

1. **识别**：每个业务响应都过 `ChaoxingHttpClient.ensureUsable` → 挑战页抛
   `ChaoxingChallengedException`（与「会话失效」分开：换票没用），
   `worksOf` 抠不出作业入口 / `courses` 解析 0 门 / 作业页 0 条且无「暂无内容」
   一律抛 `ChaoxingPageException` —— **「真没数据」与「没拿到可信页面」必须二分**；
2. **限速**：`chaoxingMinRequestInterval = 260 ms`（全局一条队列，业务请求传 `throttle: true`；
   换证链不排队）。⚠ 实现必须是**原子预定下一格** —— 首版「读上次时刻 → 睡够 → 写时刻」
   在 4 条 lane 下会一起醒来一起发，实测退化成 4 请求/间隔（64 个请求 4.3 秒跑完，风控照样触发）；
3. **命中即收手 + 冷却**：作业扫描一旦撞上风控立刻停发剩余请求，进
   `challengeCooldown = 120 秒` 冷却（冷却期内**一个请求都不发**；`force: true` 才越得过
   —— 手动下拉 / 点刷新带 force，自动刷新不带）；
4. **界面如实说**：概览卡那行会显示「N 门课扫描失败」「另有 N 门课下一轮扫（学习通有请求配额，每轮扫 20 门）」
   「学习通限流，本轮沿用上次数据」——不让用户自己去猜「没作业」还是「没扫到」。

⚠ **为什么「下一轮」不是立即续扫**：两轮各 40 个请求若连着打（80 个/25 秒）会重新撞上
同一个累计预算（实测第 62 个请求就整段变验证码页）。所以轮转**跨时间**发生 ——
由 1 分钟自动刷新闸门（进入页面 / 从子页返回 / 回前台）自然推进：第一次进来补完 20 门，
下一次进来或下拉刷新补另外的。手动下拉不受闸门限制，随时可以催一轮。

## ⚠ 第二个真凶：并发双扫 + `previous` 为空（2026-09-20 用户报「我明明有一项线性代数的作业，为什么提示没有作业」）

风控那套落地后**仍会丢数据**。真机取证（VM Service 读实时状态 + 逐帧回溯 Hive）查到两条
**互相独立**的缺陷：

| # | 缺陷 | 真机证据 | 修法 |
|---|---|---|---|
| 1 | **两个 `refresh` 并发跑** | 缓存里两帧快照相差 **280 ms**（`works=13` / `works=29`，`pending=15` / `19`，都带 `throttled=true`）——各打一份 ≈40 请求，双双撞风控，**后写的那份盖掉前一份** | `ChaoxingController.refresh` **单飞**：已在飞的那次直接复用同一个 Future（`_inFlight`）。页面侧有三条触发路径（首帧 `post-frame` 自动刷新、`RouteAware.didPopNext`、`_openChild().then`），而 1 分钟闸门只在**取到新数据后**才记账 → 刚失败 / 刚进页面时根本拦不住，闸门只能建在控制器里 |
| 2 | **`previous` 是 `null`** | 首帧自动刷新在 `build()` 读完缓存**之前**触发 → `state.valueOrNull == null` → 仓库那套「只信扫成功、其余沿用 previous」的兜底**整条失效**。线性代数在课程表第 5 位、`pendingCourseKeys` 里就有它 → 缓存里明明存着那条作业，界面却什么都没有 | `final previous = state.valueOrNull ?? await repository.cached();` —— 内存里没有就**回落到磁盘缓存** |

顺带补齐界面口径：**「本轮未扫到」不许说成「没有作业」**（这正是用户那句话的另一半）。
唯一出处 = `chaoxingWorkScanStatus(snapshot, courseKey)`（`domain/chaoxing_text.dart`）；详情用 `chaoxingCourseScanNote` 读取同一状态的备注：

- 未扫到 → `本轮未扫到（学习通有请求配额，下次进入补扫）`
- 扫描失败 → `本轮扫描失败，显示的是上次数据`
- 往期跳过 → `非当下学期，未扫描（只扫当下学期）`
- 尚无取数完成时刻 → `尚未确认作业扫描结果`
- 正常扫过（**哪怕真的没作业**）→ **空串，不挂任何备注**

三个渲染点：`ChaoxingCourseRow` 的 `note`、`chaoxing_courses_screen.dart` 的副标题与展开正文
（空课正文只在「正常扫过」时才敢写「这门课没有作业记录」）、主页「待做作业」空态
（`另有 N 门课本轮未扫到，可能有遗漏`）。

## 只扫当下学期 + 通知兜底（用户 2026-09-20 选定 A+B）

**起因 = 用户提问**：「为啥要扫描一遍才知道有哪些作业，没有统一接口吗」。

先把话说清楚：**通知与课程本来就有统一接口，只有作业没有** ——

| 数据 | 统一接口 | 成本 |
|---|---|---|
| 通知 | `notice.chaoxing.com/pc/notice/getNoticeList?s=`（JSON） | **1 请求** |
| 课程 | `mooc1.chaoxing.com/visit/courses`（HTML，一次 34~35 门） | **1 请求** |
| 作业 | **没有** —— 逐课 `stucoursemiddle`（取签名 query）→ `getAllWork` | **2×N** |

为什么作业结构上就没有聚合（实测，详见 `reverse_engineering/学习通接口.md` §9.1）：
作业挂在「课程 + 班级(`classId`)」下，`getAllWork` 的 query 带**每课一份签名**
（`enc`/`openc` 各 32 hex，35/35 门各不相同），签名把「这台客户端有权看这门课」编了进去
→ 拿一串 courseId 拼批量请求在协议层就不成立。唯一长得像聚合的
`POST /mooc-ans/api/workTestPendingNew`（课程列表页 JS 自己用它点红点）**恒返回 `[]`**
（web UA / App UA / `mooc1-api` 域共 10 种变体全空，2026-09-20 复核）。
`task.chaoxing.com`（收件箱壳页配置里的 `taskHttps`）根路径 404、猜的 5 条路径全 404；
学习空间与泛雅引用的 23 个 JS bundle 里没有任何 work/task 接口字面量。

**所以真正的解法是缩小范围，而不是分批轮转**：

- **A｜只扫当下学期**（`domain/chaoxing_scan.dart`）：`currentTermCode` 由
  `currentSchoolTerm()` + `schoolTermCode()` 推出（口径与课表/校历同源），只扫
  学期码命中的课 **+ 学期前缀认不出的课**（实测 35 门里有 2 门无前缀，多为实训/通识，
  可能就是本学期的 —— 为省 4 个请求漏掉一门真在上的课不划算）。
  **真机实测 2026-09-20**：261 学期 10 门 + 无前缀 2 门 = **12/35 门 = 24 个请求、6059 ms、0 风控**
  （24 × 260ms 限速 ≈ 6.2s，反证限速器在算）→ **窗口装得下整个课程池，游标推回 0、每轮都是同一批全量**，
  用户点一次刷新就是完整的，不再有「两轮才凑齐」。
  两条**不筛**的退路（都在 `chaoxingScanPlan` 里，别在仓库层再判一次）：学期码为空、
  **一门课都不匹配当下学期码**（新学期课程还没建 → 照筛会让界面变成「一条作业都没有」）。
  被有意跳过的课进 `snapshot.skippedCourseKeys`，课程页如实写「非当下学期，未扫描（只扫当下学期）」——
  ⚠ **不能复用 `pendingCourseKeys` 的文案**：那档说的是「下次进入补扫」，而这些课**下一轮也不会扫**。
  窗口（20）只有在一学期选课 > 20 门时才起作用，那时才恢复轮转 + `pendingCourseKeys`。
- **B｜通知里兜一刀**（`chaoxingNoticeWorkHints`）：平台在老师发布作业时会自动发一条
  `作业:《课程名》作业标题`（实测标题里就带课程名与作业标题）→ 通知是统一接口，
  拿它把「没扫到但确实发布了」的作业显示出来（主页「通知里的作业提醒」卡片，点开是通知详情）。
  **去重口径 = 该课已有作业的标题是否出现在通知标题里**（实测作业列表那条
  `9月20日24:00前提交作业` 正是通知标题的后半段）→ 已扫到的不重复显示。
  ⚠ 只认 `作业:` / `作业：` 开头这一种形态：「作业结束提醒」是已结束，不是发布。

## 签到（2026-10-09 加 · 用户：「我希望还能接入学习通里的签到记录」）

签到**不在** mooc1 网页端（课程详情页与「统计」页都没有这个入口，实测），在**学习通 App 侧**
`mobilelearn.chaoxing.com`。三处口径：

1. **清单 = 1 请求/课**（`POST widget/pcpick/stu/activeList`）：拿到这门课的**全部签到**
   （进行中 + 已结束）、类型名（二维码 / 手势 / 位置签到…）、起止时间、**全班**签到人数。
   只保留 `activeType == 2`（选人 / 抢答 / 投票等别的活动不进列表）。
2. **「我的状态」清单接口不给**（实测 `userStatus` **恒为 null**，加 `stuid`/`uid`/`studentId`/
   `showUserStatus` 都不变；`/v2/apis/sign/*` 与 `/pptSign/*` 全 `500`）→ 只能**逐活动**打详情页
   （`GET …/pcStuSignController/preSign`，**1 请求/活动**）。所以：
   - 列表里未查过的条目显示 **「状态未知」**，**绝不说成「未签」**（`statusLoaded` 分档）；
   - 点开某条 → 弹窗里一键查（1 个请求），结果并进快照落盘；
   - 「全部签到」页有**手动**「补全全部状态」（逐活动）与「含往期课程一起更新」
     （连全部课程的清单也重扫）—— 都先弹确认，撞风控立刻收手、已拿到的照算。
3. **成本**（用户拍板「自动只扫本学期、允许手动全量」）：自动刷新与作业同一批课程，
   **每门课多 1 个请求**（本学期 12 门 → +12），「我的状态」不进自动扫描。

状态码字典（站方 `util2.js`，`activeType == 2` 分支）：
`0 未签 / 1 已签 / 2 代签 / 4 请假 / 5 缺勤 / 7 病假 / 8 事假 / 9 迟到 / 10 早退 / 11 签到已过期`；
详情页只给**文案**（类名是 `greenColor`/`redColor` 这种，别按类名判档）。
`ChaoxingSignStatus` 给三档归类：`isSigned`（已签 / 代签）、`isAbsent`（未签 / 缺勤 / 已过期）、
`isKnown`（查过了）。⚠ 详情页的 `activeStatus` 是**活动**状态（`2` = 已结束），不是我的。

落点：端点唯一出处 `data/chaoxing_endpoints.dart`（`signHost` / `signListPath` / `signPagePath` /
`signDetailPath`）· 模型 `domain/chaoxing_sign.dart` · 解析 `data/anti_corruption/chaoxing_sign_parser.dart` ·
数据源 `data/datasources/chaoxing_sign_remote_datasource.dart` · 仓库 `refreshSignDetail`（点开查）与
`refreshSignsFull`（手动全量）· 页面 `presentation/chaoxing_signs_screen.dart` +
`chaoxing_common.dart` 的 `ChaoxingSignRow` / `ChaoxingSignStatusChip` / `showChaoxingSignDetail`。
⚠ `ChaoxingHttpClient.post` 是**只读查询**用的（站方自己用 POST 查数据），**永不**调用签到提交
（`pptSign/stuSignajax`）。

## 页面

| 页面 | 内容 |
|---|---|
| `chaoxing_screen.dart`（主页） | **4 张 Fluent 指标卡**（待做 / 未读 / 签到 / 课程）+ 状态行 + **分类条**（概览 / 作业 / 通知 / 签到 / 课程）；概览 = 待做作业（前 5）· 最近完成（前 3）· 通知消息（前 4）· 签到记录（前 4，各带「查看全部」），分类页 = 该类深列表（前 10~12） |
| `chaoxing_works_screen.dart` | 全部作业 + 四档筛选（全部 / 待做 / 待批阅 / 已完成，带条数）；相邻同课只印一次课程名 |
| `chaoxing_notices_screen.dart` | 全部通知（**不做标记已读**） |
| `chaoxing_courses_screen.dart` | 全部课程 + 学期筛 + 展开看该课作业 |
| `chaoxing_work_detail_screen.dart`（**作业详情页**） | 状态与元信息 + **题目卡（打开页面自动取）** + 可编辑作答 + **暂存 / 正式提交区**（均需确认） + 结果与限制说明 |
| `chaoxing_notice_detail_screen.dart`（**通知详情页**） | 2026-10-17 **照原页面重做**：标签 + 标题 + 元信息卡（发件人 / 时间 / 所属课程 / **收件范围**）+ **正文（富文本块：段落 / 图片 / 内嵌页）** + **附件与关联**（作业类可跳我们的作业页）+ 不标已读说明。全部来自列表接口的 `rtf_content` / `attachment` / `toNames` 等字段，**零额外请求**（口径与实测见 `reverse_engineering/学习通接口.md` §12.5） |

**两个详情页的共同口径（2026-10-11 · 用户原话：「我希望点击作业/通知后不要显示浮窗，而是显示一个独立页面」）**：

- **唯一入口 = `openChaoxingWorkDetail` / `openChaoxingNoticeDetail`**（各自与页面同文件）——
  主页（概览 + 分类页）、「全部作业」页、「全部通知」页、课程页展开的作业行、通知页里的「相关作业」
  全走这两个函数，**页面里不许再自己 `Navigator.push` 或在别处拼一个详情**。
- **签到详情仍是弹窗**（`showChaoxingSignDetail`）：那一档的交互核心是「按一下查我的状态（1 请求）」
  的小动作，弹窗合适；用户这次只点了作业/通知两种。
- **从详情页返回不触发主页自动刷新**：详情只读已取到的快照，没有新数据可刷，而一次取数是 ~70 个请求
  ——这是 2026-09-20 就定下的口径（当时撤 `subscribeRoute` 的理由），换页之后依然成立。
- **弹窗→页面的三个连带变化**：① 详情不再受 `AlertDialog` 的 420 宽与 intrinsic 约束（§3.1），
  版面按 Fluent 阅读页做（`FluentPageBackground(800)`）；② 守卫不必再 `descendant(of: AlertDialog)`
  区分「行文本 vs 弹窗文本」—— 被覆盖的旧路由是 offstage，`find.text` 默认跳过；③ 关闭 = `pageBack()`
  （AppBar 自带返回键），不再是点「关闭」按钮。

## 界面：2026-10-11 起**整页 Fluent**（用户 `/fluent-design` 立项）

用户原话：「我希望重构学习通页的 UI，现在的这个功能**太难查看各类信息**了」。病因是版面而不是配色：
概览 6 个指标挤在两行小字方块里、5~6 个区块纵向堆成一条瀑布（每块只铺 3~5 条），
想看某一类得一路滚到底再从二级页里找。改法（用户拍板「方案 A」）：

1. **指标卡**：`FluentMetricCard` ×4（待做作业 / 未读通知 / 签到 / 课程）——
   宽面板 4 列、窄面板 2 列、很窄 1 列（断点走 `Breakpoints.wide` / `tight`）；
   「进行中 / 已确认未签」放进签到卡的 `footer`（两个 Key 与改造前同名）。
2. **分类条**：`FluentSelectorBar`（`lib/design/fluent/fluent_selector.dart`，**新增件**）
   —— WinUI `SelectorBar` 语法：文字项 + 选中项下方 2px 校红短横，**不是药丸**；
   **窄面板换行而不是横向滚动**（条目藏进滚动区 = 点不到，实测守卫就是这么红的）。
3. **概览 vs 分类**：概览 = 「要你动手 / 刚发生」的摘要（不放「我的课程」——课程不是待办项，
   指标卡已给总数）；分类页 = 该类的深列表。**筛选器仍只在二级页**（作业四档 / 课程按学期 /
   签到手动补全），主页不复制一套 —— 避免同一套逻辑两处实现。
4. **异常不再埋在灰字里**：限流 / N 门课没扫到 / 通知没取到 → 一条 `FluentInfoBar(warning)`。
5. **行件与卡片**（`chaoxing_common.dart`，主页与四个二级页共用）：`FluentCard` +
   `FluentTappableRow`（hover / pressed / 4px 圆角 / 触摸可用）+ `FluentTag`（状态标签，
   **4px 圆角**替代旧的 999 药丸 —— Fluent 只有 4 / 8 两档圆角，见 §13 硬约束）。
   语义色也顺手纠了一处：**待做 = accent（要你动手）**、待批阅 = 中性（等老师，不用你管）、
   已完成 = success、已过期 = critical。
6. **详情页也是 Fluent 页，签到详情仍是 Material 弹窗**（`showChaoxingSignDetail`）：作业/通知
   2026-10-11 已改成独立页（见上「两个详情页的共同口径」）；签到那一档保留弹窗，因为它是一个
   「按一下查我的状态（1 请求）」的小动作。首页/二级页的 `AppBar` 仍是裸 `AppBar`（二级页约定）。
7. **刷新入口不重复**：AppBar 与 `PaneBody.actions` 各一颗（§19 的 chrome 口径，与改造前一致），
   指标卡里**不再挂第三颗** —— 一颗页面一处，测试按 `tooltip: '刷新'` 找得到。

⚠ 采用页登记见 **`docs/agents/13`**（Fluent 基础层）新加的「学习通页」节；那条「不要把 Fluent
表面件反向铺到别的页面」的红线**因此从两页扩到三页**（毕业学分 / 培养方案 / 学习通）。

## 下游消费方（别的模块读哪些东西）

| 消费方 | 读什么 | 口径 |
|---|---|---|
| `lib/features/score_estimate/`（分数估计） | **作业快照缓存**（`ChaoxingStore.open(account).load()`，`data/ge_chaoxing_works.dart`） | 把某课的**已完成且有分数**的作业均分接进该课的「作业」分项（`domain/ge_chaoxing_sync.dart`）。⚠ **只读缓存、不发请求**（超星请求配额见上文风险控制节），且**只有该课已配「作业」分项（占比已知）才接**；新鲜度取 `snapshot.fetchedAt`，界面照实显示。详见 `docs/agents/04-…` 的「学习通作业成绩接入」段 |


**消息可点看详情（2026-09-19 · 用户原话「我希望消息可以点击看详情」；2026-10-11 改独立页）**：通知行
`ChaoxingNoticeRow` 的 `onTap` 非空时整行可点并出右箭头，点开 = `openChaoxingNoticeDetail`
（`presentation/chaoxing_notice_detail_screen.dart`，**唯一入口**，主页「通知消息」区块、
「通知里的作业提醒」卡与「全部通知」页共用 —— 此前主页的行点了没反应，只能先进「全部通知」）。
页面 = 置顶/未读标签 + 28/600 标题 + 元信息卡（`发件人` / `时间` / 查得到才印 `所属课程`）
+ **正文卡（逐段渲染）** + **这条通知提到的作业**（同课程 + 标题包含才画，点进作业详情页）。
课程名由 `chaoxingCourseNameOf(snapshot, courseId)`（`domain/chaoxing_text.dart`）从快照查 ——
**查不到就整行不画**，绝不回显裸 `courseId`。
⚠ 不提供「在学习通里打开」：`ChaoxingNotice.detailPath` 依赖会话 Cookie，外链只会落到登录页。

**正文分段（2026-10-16 · 用户原话「通知分段不明显，阅读困难，我希望增大段间距」）**：
超星收件箱正文用**单个 `\r`** 当段落分隔 —— 离线读真实快照
（`app_data/chaoxing_<账号>.hive`）的字节统计：`\r\n` **0** 个、`\n` **0** 个、单个 `\r` 有 3~6 个。
而 Flutter 只把 `\r` 当一次普通换行 → 段落之间「只隔一行」，整篇糊成一片。
口径 = `domain/chaoxing_text.dart` 的 **`chaoxingNoticeParagraphs(raw)`**：先把
`\r\n` / `\r` 归一成 `\n`，再**按行拆、每行 = 一段**（空行丢掉，不产生空段）；
详情页把每段画成**独立的 `Text`**、段间给固定 `FluentSpacing.lg`(16)，
外层包 `SelectionArea` 保住「整篇可选中复制」。
⚠ **别拿 `chaoxingCleanText` / `chaoxingNoticeSnippet` 画正文** —— 那两个是给列表摘要的
（故意把空白收拢成一行），正文用它们就真的糊成一行了。
守卫：`test/chaoxing_data_test.dart` 的分段纯域 6 断言（`\r` / `\r\n` / `\n` / 空行不产生空段 /
无换行 = 一段 / 与摘要口径的差别）+ `test/chaoxing_screen_test.dart` 的
「通知正文按段落渲染，段间有实间距」（三段各是独立 Text，且**几何实测**段间 ≥16，
靠一行换行凑出来的间距过不了这条）。

**作业也可点看详情（2026-09-19 三轮 · 用户原话「也做」→ 与通知同一套；2026-10-11 改独立页）**：作业行
`ChaoxingWorkRow` 同样 `onTap` 非空才可点并出右箭头，点开 = `openChaoxingWorkDetail(context, work,
{required now, courseName})`（**唯一入口**，主页「待做作业 / 最近完成」两个区块、「全部作业」页、
课程页展开的作业行、通知页的「相关作业」共用）。页面 = 状态标签 + 标题 + 关键信息卡（`状态`
→ `chaoxingWorkStatusText` 给成 `已完成 90 分`，**分数不单列**；`课程`；`开始时间` / `截止时间`
一律**绝对时刻** `chaoxingMomentText` → `2026-09-20 23:59`，列表里那套相对口语「今天 08:05」
在详情里没信息量；`剩余` **只在待做时画**）+ **提交作业区**（见下）。

## 作业「题目」：为什么看不到（2026-10-17 实测 · 结论：**端点找到了，但被门控**）

用户问过「为什么作业界面看不到具体的题目」。两条独立的原因，页面里都如实写了：

1. **我们抓的是作业列表接口**（`getAllWork`）——它只有名字 / 状态 / 起止 / 分数，**题干不在里面**；
   题干在另一个页面 `/mooc-ans/work/doHomeWorkNew`，而它的地址由**列表页内联 JS 现场拼**
   （`a.inspectTask` 的 href 是 `javascript:void(0);`，只有 `data`/`data2`/`data3`）。
2. **就算拼出那个地址，学习通也不给开**：实测全部回一张 907 B 的门控页
   （`<title>提交失败</title>` + `章节任务点未达标`）——章节里的视频 / 阅读任务点没做完，
   **它自己也不让看作业**。往期课程的作业列表在线已是 0 条（缓存里那些是历次扫描沿用的旧数据）。

- 已确认的**好消息**：这个端点**不需要 App 端签名 / 设备注册**（§11.4 第 3 条那套不用买）。
- 还差的**一步**：一份「能打开的作业」的 DOM（做完任务点，或指一份已完成作业）→ 之后才能写
  解析器 + 「查看题目」按钮（按需 1 请求/份，**不跟刷新跑**：一次全扫已经 24 个请求，
  逐份 +1 必然撞 ≈60/窗口 的配额）。
- 探针：`& $dart run tool\chaoxing_smoke.dart --work-probe [--work-course-id=<id>]`（**只读 GET**，
  产物落 `.scratch/`）。口径与实测台账全文见 `reverse_engineering/学习通接口.md` **§12**。
- 界面口径：作业详情页的 `这里为什么没有题目` 说明条（`FluentInfoBar`）**不许删** ——
  它是这次调研对用户的交代，守卫钉着文案。

## 作业「题目」：**打开详情页自动取**（2026-10-17 · ✅ 已实现）

作业详情页**一打开就自动取题目**（用户 2026-10-17：「我希望打开作业详情页自动获取题目」），
成本 **热缓存 2 个、冷启动最多 4 个请求/份**：`/work/isExpire` 判「能不能做」+ 拿
`standardEnc`，再取做题页；冷启动还要先取课程入口和作业列表模板，拿到做题页专用的
`enc` / `openc`（不能拿课程入口那一对替代）。
三种态都如实区分：

| 态 | 界面 |
|---|---|
| 正在取 | `正在到学习通取题目…`（热缓存 2 个请求；冷启动最多 4 个） |
| 学习通门控（`isExpire` 的 `status == 1`） | 照学习通原话：`章节任务点未完成 N%，不能做作业。（把该章节的视频/阅读任务点做完再来看。）` |
| 拿到了 | 题号 + 题型（认不出就不显示，不猜）+ 题干段落 + 选项 + **我的作答**（学习通回填的内容）+ 附件 + 右上角刷新 |

- **provider 里 `keepAlive()`**：**同一个进程内再看同一份作业不再请求**（否则反复进出详情页
  会重复请求，早晚撞风控）。要看学习通上的最新状态 → 点题目卡右上角的刷新（`ref.invalidate`）。
- **不进刷新链**：一次全扫 ~24 请求，逐份 +1 必撞 ≈60/窗口；看题目**也不会触发整页刷新**（守卫钉着）。
- **只读红线**：做题页里提交用的函数与隐藏签名**一个都不调用**；源码守卫扫
  `lib/features/chaoxing` 全目录，出现即红。
- **真机验证**：`& $dart run tool\chaoxing_smoke.dart --paper=<courseId>` 直接调生产类
  （`workGate` / `workPaper`），实测 `题目 1 题 · 题干 3 段（16/16/25 字）`✓；
  另一份 `open=false` → 原话「章节任务点未完成，不能做作业。」✓
- **两个坑**（守卫 + 注释钉着）：① `enc` 要用**列表页模板**里那份，不是作业入口 query 里那份
  （拿错 → 2332 B 拒页）；② query **原样拼字符串**，别走 dio 的 `queryParameters`（会再编码）。
- 全链路口径、两套前端 DOM（mooc2 `div.TiMu` / mooc1 `div.questionLi`）与逐条实测见
  `reverse_engineering/学习通接口.md` **§12.6**。

## 提交作业：**从「只做界面」→「移除」→「真接通」**（2026-10-17 三度转向 · 现状 = 真的能交）

时间线要留档，别再走回头路：

- **2026-10-11**：用户原话「我希望要允许提交作业（**先只做UI**）」→ 作业详情页加了一张**纯界面**
  提交卡（多行输入 + 「选择文件」+ 「提交作业」+ `仅界面预览` 标签，点了只出一条 `FluentInfoBar`，
  不接接口、不发任何请求）。
- **2026-10-17（上半场）**：用户看到实物后判定「**底部会有一个完全无用的提交作业卡片，去除**」
  → 提交卡**连状态 / 控制器 / 四个 Key 一起整体删除**，作业详情页退回**只读**。
- **2026-10-17（下半场 · 现在）**：用户「我现在提交一个作业，你注意抓包」→ 我用 `mitmdump` 真机抓包
  摸清 §12.9 那套口径，用户随后拍板「**全都做**」→ 暂存 + 正式提交**真接通**。下面是现在的实现。

### 现在怎么做（`domain/chaoxing_work_submit.dart` + 详情页底部）

> ⚠ **2026-10-17 二轮更正（用户报「暂存似乎就是提交了」→ 再抓一次真暂存，逐字段对照后确认）**：
> 首轮我按页面 JS 片段猜「暂存 = `/work/addStudentWorkNew` + `saveStatus=1`、提交 = `…NewWeb` +
> `saveStatus=0`」——**猜错了，那个错版会让「暂存」真的把作业交上去**。实测两条路**同一个端点**、
> `saveStatus` 也**都是 1**，唯一开关是 **`pyFlag`**：

| | 正式提交 | 暂存 |
|---|---|---|
| 端点 | `/mooc-ans/work/addStudentWorkNewWeb` | **同一个** |
| `saveStatus` | 1 | 1（**不是开关**） |
| **`pyFlag`** | **3**（只在 body；URL 里没有） | **1**（URL + body 都有） |
| 响应 | `{"msg":"success!","stuStatus":3}` | `{"msg":"保存成功！","status":true}` |
| `formType` / `ua` | `post` / `pc` | `post` / `pc` |
| `wMicroNodeId` | 空 | 空 |

页面 JS 旁证：暂存那条路明确写着 `$("#pyFlag").val("1")`；`ua` 来自 `clientType()`（返回 `pc` /
`app`，**不是 UA 串**），`formType` 来自 `getformType()`（= 表单 method `post`）。

- 请求体 = 做题页 `<form id="form1">` 的隐藏域（25 个，解析时已收进 `ChaoxingWorkPaper.formFields`）
  \+ `answerwqbid` + 每题 `answertype<qid>` / `answer<qid>`（答案 = `<p>…</p>` 富文本）。
  **唯一构建函数 = `buildChaoxingWorkSubmitRequest`**（别在别处手拼）。
- **`token` 就是 `enc_work`**（页面里没有 `#token`）—— 抓包才发现，猜不到。
- 成功判定：提交 = `success!`、**暂存 = `保存成功！`**（两种都认）；失败**把学习通原话显示出来**。
- **不自动重试**（会话失效也不重放）—— 回执不明时先核对平台状态，否则可能重复提交。
- 界面上每题一个 `TextField`（初值 = 学习通回填的答案），两个按钮**各带二次确认**；
  「提交」那档的确认文案必须写明**不可撤回**。成功后只重取**这一份卷子**，不整页刷新。
- **附件上传暂未接入**（`upload-ans/ueditorupload/attachment` 的细节已在 §12.9 留档，要接再挖）。

### 红线（2026-10-17 收窄后的唯一口径）

> 写操作**只允许上面两个端点**，且**必须**经过确认对话框；其余写接口（签到提交 / 删帖 / 点赞 /
> 红点 / 上传签名…）**一个都不许发**。

守卫（三道，改动这块必须一起改）：
1. **行为** —— `★★ 提交守卫：不确认就一个请求都不发`：点按钮弹框 → **取消 → `calls == 0`**；
   确认 → `calls == 1` 且 `draft == false`；「暂存」→ `draft == true`；失败态显示学习通原话。
2. **源码 · 端点唯一出处** —— `源码守卫（新红线）`：扫 `lib/features/chaoxing` 全目录的**代码**
   （注释豁免，`chaoxing_endpoints.dart` 里的「不调用」清单靠注释留证据），
   两个端点字面量只许出现在 `domain/chaoxing_work_submit.dart`。
3. **源码 · 先确认后请求** —— 同一条守卫还断言 `_doSubmit` 里 `_confirmSubmit(` 的位置
   **必须早于** `.submit(`，且界面层不许出现 `Dio` / `HttpClient` / `.post(` / 端点字面量。

入口 = `lib/features/home/presentation/home_service_catalog.dart` 的「学习通」条目
（`HomeServiceGroup.study`，强调色 `FeaturePalette.chaoxing = Color(0xFF0D47A1)`）。

入口 = `lib/features/home/presentation/home_service_catalog.dart` 的「学习通」条目
（`HomeServiceGroup.study`，强调色 `FeaturePalette.chaoxing = Color(0xFF0D47A1)`）。

## 课程页：章节与任务点可视化（2026-10-17 立 · 用户：「每个课程都有一个这个页面，我希望你针对这个页面做可视化」）

用户给的是 **mooc2 课程页壳**（`mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu?courseid=…&clazzid=…&cpi=…&enc=…&pageHeader=…`）——
实测它是个 **100 KB 的壳**：`pageHeader` 只决定 JS 高亮哪个 tab，**服务端返回的 HTML 完全一样**；
真正的各 tab 数据靠 XHR，地址就登记在页内的 `data-url` 里（10 个 tab 的清单见
`data/chaoxing_endpoints.dart` 的 `mooc2AnsHost` 注释）。

**本仓的做法**：把这些 tab 的数据在**一张页面**上合成可视化 ——
`presentation/chaoxing_course_detail_screen.dart`（入口：课程列表 →「课程页（章节与任务点）」）：

| 区块 | 来源 | 成本 |
|---|---|---|
| 任务点总进度环 + 每章进度条 + 每节「N 个待完成」 | `/mooc2-ans/mycourse/studentcourse`（HTML，服务端渲染） | **1 请求**（进页面自动取，`keepAlive`） |
| 这门课的作业（待做在前，可点进作业详情） | 已取到的快照 | 0 |
| 这门课的签到 / 通知 | 同上 | 0 |

- **解析口径**：章 = `div.fanyaChapterWhite`（⚠ `div.fanyaChapter` 是**整页包裹**，两个都选会把同一章算两遍 ——
  守卫抓到过）；章头 `已完成任务点: X/Y` + 进度条 `width:N%`；节 = `.catalog_level li`，节号 `.catalog_sbar`、
  待完成数取 `N个待完成任务点`（回落 `.catalog_points_yi`）。
- ⚠ **如实口径（写在页面上，别删）**：学习通这一页**一次只返回一章**（带不带 `searchKeyFlag=1` 都一样），
  所以界面说的是「本次拿到的那一章」；而「待完成任务点」正是**作业被门控的原因**
  （`/work/isExpire` 回「章节任务点未完成 N%」）→ 这一页同时是门控的解释。
- ⚠ 没接的：**学习记录** `stat2-ans.chaoxing.com/study-data/index` 实测 **403**（要别的东西）；
  考试 / 资料 / 错题 / 讨论 / 图谱那几个 tab 的地址已知但未展开（按需再接，各 1 请求）。

## 课程页：六个分类（2026-10-17 二轮 · 用户：「我只要你做作业、资料、学习记录、讨论、章节这几个模块」）

用户给的 mooc2 课程页壳（`mooc2-ans/mycourse/stu?…&pageHeader=…`）实测是 **100 KB 的壳**：
`pageHeader` 只决定 JS 高亮哪个 tab，**服务端 HTML 一样**；各 tab 内容靠 XHR/iframe 另取，
地址登记在壳的 `data-url` 里。本仓把它们合成**一页六块**
（`presentation/chaoxing_course_detail_screen.dart`，入口：课程列表 →「课程页（章节与任务点）」）：

| 分类 | 数据来源 | 成本 | 状态 |
|---|---|---|---|
| **概览** | 已在手的快照（作业 / 签到 / 通知数） | 0 | ✅ |
| **章节** | `/mooc2-ans/mycourse/studentcourse`（HTML） | 1 请求 | ✅ 进度环 + 章进度条 + 每节「N 个待完成」 |
| **作业** | 快照按课程过滤（待做在前，可点进作业详情） | 0 | ✅ |
| **资料** | `/mooc2-ans/coursedata/stu-datalist` + 官方`/coursedata/downloadData` | 按需 | ✅ 目录导航；许可文件可下载 |
| **学习记录** | 页面（拿 `pEnc/contextPath`）+ **四个统计XHR** | **1 + 4 请求**（首次可另取章节enc） | ✅ 真数据；全失败时报错，不用HTML占位伪装 |

### ⚠ 学习记录：HTML 里的数字**全是空占位**（用户 2026-10-17：「为什么学习记录里面基本都是空数据」）

这条要记牢，别再踩：**`/study-data/index` 的 HTML 里数字是空的** —— `span.strong` 恒为 `0`、
「低于班级 __% 的同学」中间缺数。真值由 `/stat2/js/student/studyData.js` **一张卡打一个 XHR** 后填。`statRequest.js` 将 `contextPath` 与卡路径直接拼接，并统一追加 `clazzid/courseid/cpi/ut/pEnc`。XHR必须使用HTML中`contextPath`拼接 `/study-data/*`，统一带`clazzid/courseid/cpi/ut/pEnc`，并用HTML响应`realUri`作为Referer。旧实现将Referer错拼为`/stat2/study-data/index`，导致job/weekPv/point/sign全403；由于错误回退解析HTML静态空占位，页面看似有卡片但没有真数据。现已修正：各统计卡分别校验HTTP结果，统计全失败抛错而不回退占位；部分成功只展示成功卡片，用户可重试。

| 卡 | 方法 | 路径 | 实测字段 |
|---|---|---|---|
| 章节任务点 | GET | `/study-data/job` | `job` / `publishJobNum` / `jobPer` / `jobRank` / `studentCount` / `jobFinishLowRate` |
| 在线学习 | GET | `/study-data/weekPv` | `counts[7]` + `dates[7]`（近 7 天访问数 → 卡片画小柱状图） |
| 课程积分 | POST | `/study-data/point` | `ponits`（原文拼写）/ `activeLimit` / `activityParticipationRate` |
| 签到 | POST | `/study-data/sign` | `attendanceCount` / `lateCount` / `earlyCount` / … |

所以「学习记录」是**一个页面请求 + 四个统计请求**（首次可能再取章节页拿 `stuenc`）。四个XHR必须使用HTML的实际地址作Referer；上一版错误将Referer拼为 `/stat2/study-data/index`，导致统计接口全部403，却把HTML空卡误显示为数据。当前单测覆盖正确contextPath/Referer；统计全失败时只报错、不回退伪数据。只读口径不变（两个POST是站方学生端自己的读接口；写操作不发）。

**真机验证**（`--study=<courseId>`，直接调生产类）：
```
学习记录：4 张卡 · 请求 5 个
  [章节任务点] 已完成任务点=0 个 / 发布任务点=2 个 / 完成率=0% / 当前排名=11 名 / 班级人数=99 人 / 低于班级=10.1%
  [在线学习]   本周访问=2 次 / 今日访问=2 次（近 7 天序列）
  [课程积分]   课程积分=0 分 / 积分上限=300 分 / 活动参与率=0%
  [签到]       出勤=6 次 / 迟到=0 次 / 早退=0 次
```
⚠ 那些 `0` **是真的 0**（这门课没活动），不是我们没取到 —— 界面脚注里也这么写。
⚠ 指标按**固定语义序**展示（做完 → 发布 → 完成率 → 排名 → 班级 → 对比…），
不跟 JSON 键序走（否则卡片顺序每次不一样）。

### 「全都显示」（2026-10-17 · 用户：「为什么会有『另有 N 项字段未展示』这种提示，我希望全都显示」）

原先我给指标做了**白名单**：只把认识的字段显示成人话，其余只报个数量 —— 用户否了。
现在口径是：

- **一个字段都不丢**：`job` 的 14 项、`sign` 的 11 项、`point` 的 4 项全部平铺；
- 中文标签表（`_studyMetricLabels`）只决定**叫什么名字**，不再是白名单；
- 表里没有的键 → **用原始键名显示** + 界面上标一个斜体「原始」，让人知道那是学习通的字段名；
- 布尔字段（`isSlowJob`）显示成 `是 / 否`；数组/对象跳过（它们走专用解析，如 `weekPv` 的
  `counts`/`dates`）；`"另有 N 项未展示"` 这种提示**已彻底删除**。
| **讨论** | `groupweb.chaoxing.com`（独立系统） | — | ⚠ **未打通**，页面里如实写原因 |

### 三条硬口径（改这块前先看）

1. **按分类取数**：只有切到某个分类时才 `watch` 它的 provider（`keepAlive` 保证同进程内不重复取），
   所以「打开课程页」不会一次发四个请求。
2. **学习记录的参数配方**（这就是当初误判「403 打不通」的真因）：壳的 JS 对所有 tab 都会追加
   `&t=<毫秒>&stuenc=<课程页 enc>`；少一个就回 **403 + 1302 B**（「您长时间没有操作…1003 请尝试
   重新进入课程」）。`stuenc` 取**章节页的 `#enc`**（那一页无需签名即可取，数据源顺手缓存到
   `_stuencByCourse`，不落盘）。实测带上就 **200 · 42 KB** 真数据。
3. **讨论为什么只有说明**：它的外壳页我们能取（109 KB，含话题工具条与空态「本班还没有话题」），
   但话题列表 `POST /course/topic/<bbsid>/getTopicList` 回
   `{"status":false,"msg":"你没有权限操作"}` —— 它还要 `Discuss.circle` 自己的会话/参数。
   **不猜不编**：这一块只写说明；「发帖 / 回复」是写操作，本模块一条写请求都不发。

### 解析器两个「父容器优先」的坑（守卫都钉着）

`package:html` 的**逗号选择器按文档序**返回第一个命中，父容器会先中：
① 资料：`ul.dataBody_td, li.dataBody_name_stu` → 每行算两遍（2 行变 4 行）；
② 学习记录：`.title h2, .title` → 卡名里带上右上角「详情」。
两处都已改成「先试更具体的，没有再退回父级」——与章节那个 `fanyaChapterWhite` vs `fanyaChapter` 同一课。

## 加载为什么慢（2026-10-17 实测 · 用户：「我感觉当前的学习通加载很慢，为什么我直接访问原网页就要快很多」）

**先测再答**（`tool/chaoxing_smoke.dart` 每步带 ⏱，一次全量刷新的实测账）：

| 阶段 | 耗时 | 请求数 |
|---|---|---|
| 换证链（CAS 换票 + 网关桥接 + 学习空间） | **1.48 s** | ~7 |
| 课程清单 `/visit/courses` | 0.26 s | 1 |
| **逐课作业（12 门 · 并发 4）** | **6.06 s** | **24** |
| 签到（清单 ×3 门 + 1 条详情） | 1.09 s | 4 |
| 通知（红点 + 列表） | 0.58 s | 2 |
| 快照派生 + 落盘 | 0.01 s | 0 |
| **合计** | **≈9.5 s** | **≈38** |

**结论：不是我们的网慢，是请求数多一个数量级** —— 你直接打开原网页只发 **1 个**请求
（作业页），我们一轮要发 **≈38 个**。根源是学习通**没有聚合接口**（§10 早就写过：
「作业是唯一没有统一接口的数据」）：**逐课**取作业，而且每门课**要 2 个请求** ——
先取课程详情页（55 KB）**只为抠 `enc`/`openc` 签名**，再用签名取作业列表（24 KB）。
再叠加每个业务请求前的 **260 ms 防风控节流**（`ChaoxingHttpClient.throttle`）与并发只有 4。

**已做的优化（2026-10-17）**：`worksOf` 加**签名缓存快路径** —— 课程签名进内存后，
下一轮**直接拿它打作业列表**，不再取课程详情页：

```
逐课作业：6067 ms → 3094 ms      （12 门；请求 24 → 12；省掉 12 × 55 KB）
结果一致：第一轮 7 条 vs 第二轮 7 条 ✓（不是省请求省掉了作业）
```
- 签名过期时**自动回落**完整路径（列表页解析不出 → 重取课程页再试一次），所以省请求不会变成丢作业；
- 签名**只在内存**、不落 Hive（与只读 / 隐私口径一致）；
- 验证方式：`& $dart run tool\chaoxing_smoke.dart --twice`（第二轮就是缓存命中那一轮，
  并断言两轮作业条数相同）。

**还没做、需要你拍板的**：
- **并发 4 → 6**：请求数不变，只压缩墙钟时间（第二轮 12 个请求 3.09 s → 预计 ~2.1 s）。
  略增风控暴露（时间窗更密），但我们的窗口只有 12 门课的量。
- **分阶段出数**：现在四个数字（待做 / 未读 / 签到 / 课程）要等**整轮**跑完才一起出现。
  改成「先出课程 + 通知 + 签到（~2 s），作业扫描在后台继续、到了再填」能显著改善体感 ——
  代价是「待做作业数」会晚一点才准（届时页面会写「作业扫描中 3/12」）。
- 节流 260 ms 降到 150 ms 能再省 ~1.3 s，但那是直接削防风控余量，**不建议**单独做。

## 测试

- `test/chaoxing_parser_test.dart`（24 例）：三个解析器 + **端点与换证链守卫**
  （CAS service 必须是网关那个百分号编码串、refer 必须是学习空间、桥接参数回代）。
- `test/chaoxing_sign_parser_test.dart`（**19 例**）：**签到纯域守卫** —— 只认 `activeType == 2`
  （选人与缺 id 的条目都要丢）、字段口径（`id`/类型名/起止/人数/`clazzid`）、`userStatus` 缺失 →
  **状态未知而不是未签**、服务端将来给码值也认、按开始时间倒序、`result == 1` 才算成功、
  两种坏数据容错；状态字典全表（码值与文案两套，含「未签到」不许被「签到」抢先命中）；
  详情页解析（真机页面形态 / 认不出 → 保持未知 / `setDate` 兜底 / 「未签到」文案档）；
  模型（`key`、JSON 往返、旧缓存缺字段、`isOpenAt`、`durationText` 三档）。
- `test/chaoxing_data_test.dart`（**46 例**）：Cookie 罐按域匹配、快照派生与文案（含 1 分钟闸门、
  `chaoxingCourseNameOf`、`chaoxingMomentText`）、**业务请求跳转口径 3 例**（真机 302 回归，见下）、
  **风控与「可信空」口径 13 例**（挑战页 202 / 200 两种识别、课程页与作业页的挑战页、
  抠不出作业入口、作业页 0 条无空标记、真·空课仍返回空、课程清单空 / 挑战页、限速器串行、
  **限速器并发**、换证链不排队）、**端到端 7 例**（假 HTTP 走完整换证链 + 真解析器：
  4 门课 / 3 条作业 / 4 条通知 / **16 条签到**（**每门课 1 个 `activeList` 请求**、
  POST form 带 `courseId`、状态全部「未查」） + 落缓存 + Cookie 归属；会话失效只重换一次票；换票失败抛带原因的异常；
  **风控截断 → 已扫到的照算 / 没扫到的沿用旧数据 + 冷却期一个请求不发**；**分批轮转**；
  **可信空压过旧数据**；**通知失败沿用旧通知**；**单课结构变化 → 逐课容错仍落盘**）、
  **控制器 3 例**（★ **并发 `refresh` 只跑一次全扫**（假仓库 `implements ChaoxingRepository`，
  第二次调用必须 `identical` 复用同一个 Future）；★ **首帧刷新（`build` 还卡在读缓存时）
  也必须把磁盘缓存当 `previous`**；★ 未扫到 / 失败 / 正常三档文案）。
- `test/chaoxing_screen_test.dart`（**28 例**）：**界面渲染守卫** —— 用假控制器（`ChaoxingController`
  子类，只覆盖 `build` 与四个动作，**不碰网络与 Hive**）喂固定快照：主页**概览**四区块 + 六枚指标 Key
  （2026-10-11 Fluent 改造后：**「我的课程」只在「课程」分类里**，守卫要先点分类条切过去）、
  空快照不崩且首次进入会取数（闸门只拦「有数据」的情形）、作业页四档筛选、通知页进详情页且不写已读、
  课程页展开看作业、刷新按钮真的调 `refresh`、**手动刷新带 `force` 而自动刷新不带**、
  **签到 6 例**（主页区块：进行中排最前 + 「状态未知」不许写成「未签」+ 三枚概览 Key；
  空态如实说「另有 N 门课的签到没取到」；点开弹窗「查询我的状态」→ 回调记账；已查过的不再给按钮；
  「全部签到」页按课分组 + 两个手动按钮都先确认（`allCourses` 两档）＋ 未取到的课标注）、
  **主页通知行进详情页**（2026-10-11 起是**独立页** `ChaoxingNoticeDetailScreen`；「所属课程」
  只有查得到才印）、通知行 **`onTap` 非空才出右箭头**、**作业详情页**（待做有「剩余」+ 开始时间缺失给 `—`
  / 已完成「已完成 90 分」且**无**「剩余」）、**主页两个作业区块的行直接可点**、作业行 **`onTap` 门控箭头**、
  ★ **提交作业只做界面 3 例**（点提交/选文件只出 `FluentInfoBar` 提示且 `refreshes` 纹丝不动；
  已完成/待批阅不给表单；**源码守卫**：作业详情页不许出现 `ChaoxingRepository` / `chaoxing_providers`
  / `Dio` / `HttpClient`）、
  ★ **未扫到的课如实说**（全部课程页写「本轮未扫到」而**不写**「这门课没有作业记录」；主页
  「待做作业」空态标注「另有 N 门课本轮未扫到，可能有遗漏」）。
  （签到那 6 例的时间用**相对 now** —— 页面读真实时钟 `DateTime.now()`，写死日期会随时间失效。）
  ⚠ 签到详情仍是弹窗 → 断言弹窗文案仍要用
  `find.descendant(of: find.byType(AlertDialog), matching: find.text(…))`（列表行与弹窗常同文案）。
  作业/通知详情已是**独立页**，不必再套 descendant：旧路由被盖住且 offstage，`find.text` 默认跳过；
  关闭用 `tester.pageBack()`（不再是点「关闭」按钮）。
  ⚠ 两个测试坑：①主页是长滚动页，默认 800×600 视口下第四个区块**根本不会 build** → 要放大视口，
  但 `tester.view.physicalSize` 是**物理像素**（测试 dpr = 3）→ 必须同时 `devicePixelRatio = 1.0`，
  否则 1000×2400 只有 333×800 逻辑像素；②作业页筛选 chip 的文字**带计数**（`已完成（1）`）
  → `find.text('已完成')` 找不到。
  ⚠ 2026-10-11 Fluent 改造新增三条：③ **主页默认落在「概览」分类** —— 断言语义属于别的分类
  （如「我的课程」）时要先 `tester.tap(find.text('课程'))` 再断言；④ **二级页用例只设
  `physicalSize` 没设 `devicePixelRatio`**（逻辑宽只有 ~333）→ 分类条 / 筛选条**必须能换行**
  才点得到（`FluentSelectorBar` 用 `Wrap` 而不是横向滚动，就是被这条逼出来的）；
  ⑤ **测试主题显式换 `InkRipple`**（`_guardTheme`）—— 测试环境里 M3 默认 splash 是
  `InkSparkle`，它异步加载 GPU 着色器 `shaders/ink_sparkle.frag`，用例顺序一变就可能落在
  已结束用例的 zone 里 → 下一条用例报 `Asset not found`（单独跑必过，与本模块无关）。
- `test/chaoxing_scan_test.dart`（**16 例**）：**「只扫当下学期」与「通知兜底」的纯域守卫** ——
  学期码口径（`261学期` → `261`、无 `学期` 二字 → 空串）、当下学期 + 无前缀都扫 / 往期课剔除、
  两组严格互补、学期码为空 → 不筛、**一门都不匹配 → 不筛**、`skipped` 的 JSON 往返与旧缓存缺键容错、
  三档扫描状态文案各不相同（**「非当下学期」不得含「下次」**）、
  作业通知识别（只认 `作业:` / `作业：`）、剥标题、标题包含去重、同课别的作业对不上时仍提示。
- fixture 全部脱敏（假号假名假 token），平铺在 `test/fixtures/chaoxing_*.html|json`
  （`chaoxing_courses_terms.html` = 学期筛选用：261 / 252 / 251 学期 + 2 门无前缀）。

### 真机冒烟（`tool/chaoxing_smoke.dart`，纯 Dart，不进 App）

```
& "$env:FLUTTER_ROOT\bin\cache\dart-sdk\bin\dart.exe" run tool\chaoxing_smoke.dart [--diag] [--all]
```

用本机 `app_data/auth.hive` 里的 TGC 把**真服务端**跑一遍：换票 → 网关桥接 → 会话 →
课程 → 逐课作业 → **签到（清单 × 3 门 + 1 条详情）** → 通知 → 快照派生，逐项 ✓/✗。`--diag` 会把第一门课的
课程详情页与作业列表原样落盘到 `.scratch/xxt_smoke_*.html`，并打出重定向链。
⚠ **逐课作业默认只扫「当下学期」**（= 生产口径，见上节 A；学期码取课程里最大的那个，
`--term=252` 可手动指定）；`--all` 才全扫 35 门 —— 那**会撞风控**（末尾几门被验证码页拦下），是诊断用，不是验收。
⚠ 前置：TGC **没过期**（App 关闭久了票会失效，CAS 会回登录页 —— 脚本会明确报出来并打出逐跳）。
实测 2026-09-20（只扫当下学期）：**12/35 门（261 学期 10 + 无前缀 2）、24 个请求、6059 ms、0 风控**、
通知 19 条、12 项全过；学期分布 `261学期=10 / 无前缀=2 / 252学期=12 / 251学期=11`。
实测 2026-10-09（含签到）：**15/15 全过** —— 3 门课拿到 **11 条签到**（全是「二维码签到」）、
抽 1 条详情 = `已签 · 2026-10-09 09:51`、清单条目的状态**全部「未查」**（`userStatus` 恒 null 的实测复核）。
⚠ **代价（用户已知情并选定）**：往期学期的作业不再取数 —— 老用户靠缓存里的旧数据继续显示，
**全新安装只会看到当下学期的作业**（界面写「只扫当下学期（12/35 门）」）。
实测 2026-09-19（改前，分批轮转）：35 门 / 通知 19 条；`--all` 时末尾 6 门被风控拦下
（这正是当初催生「分批轮转」的那组数据）。
⚠ **作业条数是流动值**（21:0x = 5 门 32 条 → 21:2x = 7 门 44 条），**别把具体条数写进断言**。

## 踩过的坑

1. **业务页会先给 302（真机实测，假 HTTP 测试抓不到）**：`/visit/stucoursemiddle` 直接请求
   返回 **302 + 0 字节**，跟到带会话 token 的下一跳才是真页面。首版客户端一律不跟跳转
   （换证链需要逐跳自己判定），于是**所有课都被判成「没有作业」**（35 门课 0 条，且因
   没有异常还显示「扫描完成」）。现在 `ChaoxingHttpClient.get(..., followRedirects: true)`
   只给**业务请求**开（课程 / 作业 / 通知），换证链保持默认不跟；
   **被踢回 `passport2.chaoxing.com` 的 302 一律原样返回**，交给 `ensureAlive` 走失效重换。
   守卫 = `test/chaoxing_data_test.dart`「业务请求的跳转口径」三例。
2. **`enc`/`openc` 每课不同 → 端到端假 HTTP 不能对所有课返回同一张详情页**：四门课的作业入口
   URL 会一模一样，「只有一门课有作业」这种真实情形根本表达不出来（首跑实测：期望 3 条、实得 0 条；
   逐课给了 `chaoxing_course_middle_lin.html` 之后才对）。
3. **`hasPassport` 认三件套 `UID` / `_uid` / `p_auth_token`**：实测网关那一步三个一起发；
   只认后两个时，fixture 或服务端换个写法就会被静默判成「没登录」（首跑实测 2 例失败）。
4. **Cookie 归属断言要卡在正确的时机**：`jrose` 等 host-only Cookie 是换证**最后一跳**才下发的，
   「发给 `i.chaoxing.com`」这条断言必须发生在那一跳**之后**的请求上（用
   `i.chaoxing.com/base/getNoticeCount` 那一次），否则永远为假。
5. **红点不是条数**（`msg` 布尔）；**通知只有第一页 20 条**。
6. **凭据纪律**：`p_auth_token` / `xxtenc` / `vc3` / `_uid` / `_d` / 收件箱 `s` token / 作业页
   `enc`/`openc` 全是凭据 —— 探针与日志只报长度与形态，任何值都不许进对话与日志；
   `SessionCookieJar.namesOf()` 也只报**名字**（守卫里有一例专门断言 `toString()` 不含值）。
7. **风控修完不等于数据不会丢**（2026-09-20 用户报「我明明有一项线性代数的作业，为什么提示没有作业」）：
   真凶是**并发双扫 + `previous` 为 null** 这一对（见上「第二个真凶」）。
   ⚠ **定位手法值得复用**：`flutter run` 的日志每次重启会被截断、`debugPrint` 什么都不剩 ——
   改从 **Hive 文件逐帧回溯**（同一 key 在 Hive 里是**追加**的：`raw.find(b'{"courses"')` 找到的
   是**最旧**那帧，要扫全部匹配并把每帧的 `fetchedAt` / 条数 / 关键字段打出来）**+ VM Service 读
   实时状态**（`ProviderScope.containerOf` 沿 `visitChildren` 找容器，再 `read(provider)`）两边对。
   两帧相差 280 ms、`works` 13 vs 29 —— 「并发」这个结论就是从那 280 ms 里读出来的。
   ⚠ VM Service `evaluate` 的两个坑：**闭包捕获的局部变量不会做空安全提升**（`ProviderContainer? f`
   被 `void walk(Element)` 捕获 → `f.read(...)` 报 `Method 'read' cannot be called on
   'ProviderContainer?'`，要先 `final c = found; if (c == null) …`）；返回值字符串在
   `valueAsString` 里**会被截断**（约 100 字符），长结果要拆成多次短查询或落盘再看。
