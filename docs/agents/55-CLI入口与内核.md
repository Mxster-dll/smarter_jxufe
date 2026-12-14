# §55 CLI 入口与内核（`sjxufe` 命令 · 2026-11-04 立）

> 用户口径（2026-11-04 原话）：「我希望将此项目的大部分功能都封装成 CLI 供给 agent 使用」；
> 追加两条架构裁定：**「cli 和 gui 不是两个应用，而是同一个应用的不同启动方式」**、
> **「UI 和 CLI 共同调用内核，并不需要都直接操作底层」**。本册就是这两条的实现与台账。

## 55.1 形态：一个应用、两个入口、一份内核

```
bin/sjxufe.dart        ← CLI 入口（纯 Dart VM）
lib/main.dart          ← GUI 入口（Flutter）
        ↕ 都只调这里
lib/kernel/                  ← 应用内核：领域能力接口 + Dio / Hive / 账号 / 会话组装
        ↕
lib/features/**/data/**      ← 数据层（repository / datasource / domain，绝大部分纯 Dart）
```

- **内核 = 唯一应用能力与装配处**：Dio 怎么建、box 叫什么、账号级隔离怎么做、会话失效怎么换票，
  只在 `lib/kernel/` 内实现。GUI provider 与 CLI 子命令应调用相同的领域应用能力；
  不能在命令或页面里另写缓存选择、业务查询或数据层装配。迁移按 55.6 逐域推进。
- **CLI 不认识 UI**：`bin/` 与 `lib/kernel/` 的 import 闭包里**不许**出现
  `package:flutter*`（以及 `hive_flutter` / `path_provider` / `url_launcher` 等
  靠 Flutter 插件才能跑的包）。守卫 = `test/cli_kernel_purity_test.dart`。
- **为什么 CLI 不走 Riverpod**：provider 图有 108 个文件 import `flutter_riverpod`，
  把整张图拉进纯 Dart 要改 30+ 处 import 且会波及全部 UI 测试；而 CLI 只需要
  「数据层 + 装配」，不需要 provider 的缓存/生命周期。故 CLI 走内核，
  GUI 走 provider + 内核（见 55.6 的迁移进度）。

## 55.2 命令表与 GUI 能力台账

`help --json` 和 `capabilities --json` 的 `data.commands` 使用同一命令表，包含
`capabilities` 与两条浏览器命令。通用 `help`、`version` 由入口直接处理，不出现在列表里。
`capabilities --json` 的 `data.features` 按 GUI 首页入口和其他界面列出覆盖状态，每个业务命令
归入至少一个能力条目。查询台账的 `capabilities` 自身只列在 `data.commands`。

`supportsCached` 记录命令级的默认离线策略。部分命令虽然默认不支持离线读取，仍有特定用法可以离线执行。`cachedExamples` 为这些命令提供可直接传给 CLI 的参数数组，例如 `["read-credit", "rules", "--cached"]`。`help 命令 --human` 同样列出示例。示例保留 `--cached`，其中云同步的开启、清理和自动上传只预览，不执行写入。实际可用性取决于完整参数、本机账号和缓存。

文字输出也能衔接下一步只读查询：

- `chaoxing detail COURSE_KEY --section progress --human` 在可打开的小节下显示与 JSON 相同的 `entryKey`，供 `chaoxing slides COURSE_KEY SECTION_KEY` 查询页数。不可打开的小节不显示标识。
- `course-selection optional` 的 `courses[].sectionsArgv` 给出逐门查询教学班的只读参数，`--human` 同时显示完整命令。已选课程或缺内部码时为 `null`。教务未给出范围列表时省略 `--scope`，由下一次查询重新解析默认范围。显式选择账号时请沿用同一 `--account`。加 `--with-credit-targets` 时，有匹配依据就逐门显示与 JSON `creditTarget.displayText` 相同的学分标签。列出课程不会自动查询教学班或提交选课。
- `network overview` 在确认校园网账号归属后，返回与 GUI 账号卡一致的 `userName`。`--human` 显示上网账号、账户状态、余额、套餐、计费方式、周期和用量。`network usage --human` 与首页共用流量单位、套餐、时长、变化提示和更新时间。`--cached` 明示本地缓存，仅展示快照中已有的流量及周期信息。
- `network services --human` 展示账号卡片、四个服务入口及只读查询提示。卡片读取失败时保留服务说明。`network sessions --human` 和 `network devices --human` 各自只读取一个列表，展示与 `device-screen` 相同的行和空态，默认省略设备地址。
- `network history` 复用首页近期上网记录的行文案和空态。`items[].display` 与 `--human` 默认省略设备地址。`allRecordsArgv` 可用于同账号查询全部记录。仅成功返回空数组时标记 `no_records`，请求失败或行结构损坏时返回 `network_failed`。
- `settings window history` 的 `navigationArgv` 逐条列出当前可用的前进后退、可恢复的其他历史节点和宿主开放的页面。读取时不会导航。调用方可在同一 GUI 会话和数据目录下另行执行其中一组参数。若窗口历史已改变，请重新查询。

`settings sections [SECTION_ID] --human` 按 `entries[].choices` 的顺序在各命令下列出参数值和显示名称。`chaoxingNotice` 分区另提供与 GUI 共用的 `intervalPicker` 和 `platformGuidance`，分列通用、Android 和桌面说明，不检查系统权限或排程。

`settings notice-push-status --cached` 中，`lastNewCount` 只反映本次检查。未检查、取数失败或计数无效时为 `null`，成功且无新通知时为 `0`。旧桌面账本在取数失败后遗留的历史计数也按未知处理。`--human` 另列检查频率，关闭或暂停时仍可查看同账号的历史结果。

`overview` 查询本机当前账号时，六张卡还提供 `desktopOpen`，包含首页 `serviceId`、桌面 `pageId` 和可另行执行的 `argv`。例如课程加权卡的 `open-service grade` 对应桌面 `grades`。查询本身不会跳转。请先核对同一数据目录下运行的 Windows GUI 当前账号，跳转命令不继承 `--account` 和 `--cached`，打开的页面可能联网。游客与指定其他账号时省略该字段。

`overview --date` 的今日课程和随卡校历按同一天查询。`cards.calendar.data` 中的 `queryDate`、`queriedTerm`、`teachingWeek` 和学期安排对应所选日期，`now` 和 `currentTerm` 仍指运行时刻及当下学期。其他卡片和打开默认课表的参数保持不变。

寒暑假切到新学期后，`calendar` 显示开学前（第 0 周），`today`、首页和小组件不套用上学期的周次，也不会按星期列出尚未开学的常规课。`today` 和首页课程卡在读到课表时用 `meta.refreshFailed` 区分主动离线与刷新失败，缓存有保存时间时附 `meta.fetchedAt`。人读输出标明课表来源。

`overview` 保留 `cards` 的九组数据，另用 `dashboard` 列出 GUI 六张卡的标题、`cardKeys`、目标页和只读 `argv`。调用方须沿用同一账号和数据目录，参数不含账号。游客没有详情参数；离线时保留 `--cached`，电费详情和志愿时长只报告 `online_required`。今日课程打开默认课表，`overview --date` 只改变卡片查询日期，不切换课表学期。作业卡的 `todoCount` 是已知待交数；为零时看 `confirmedEmpty` 和 `emptyMessage`，未扫全、限流或刷新失败回退缓存不能确认本学期无作业。无快照仍返回不可用。

`library-sync auto-upload --cached --human` 只预览本机资格，符合时显示剩余次数与确认参数，受限时说明开关、冷却或每日次数限制。正式执行被同一限制跳过时也说明原因。`enable --confirm-disclosure` 与 `disable` 的文字回执分别说明本次没有上传、没有清除云端数据。

`settings sections aiAssistant` 列出 GUI 工具轮次滑杆的每一档。`settings show --human` 显示已保存的 AI 轮次上限、七类预警开关和学习通检查间隔。`settings alerts-status --cached` 的 `enabledByType` 按 `statuses` 的键列出本机共用开关，`statuses` 仍只含指定账号的历史结果。文字版将已关闭项目的旧结果标为历史记录，即使其他预警仍开启。

`test/cli_homework_prefs_process_test.dart` 以隔离目录跨进程验收 AI 轮次边界与悬浮球、手动校区与来源、地图风格、直接写入的默认教学楼、七类预警开关、电费模式与双阈值、网费提前天数与手动到期日。清除手动到期日沿用空字符串；校区、地图风格、教学楼分别清除。此验证不查询在线楼房目录、不调用模型或发送通知。

**可写设置的跨进程回归**：把 `SJXUFE_TEST_EXE` 指向刚构建的 CLI，运行 `test/cli_settings_roundtrip_test.dart`（未指定时跳过）。测试将 `settings sections` 所列 `settings set` 键与 54 项读回映射双向核对。在全新目录内，每写入一个非默认值、每单独重置一个外观值（共 5 项）都重启 CLI，再用 `settings show --cached` 比对全部映射。图片只核对有无设置，不验证渲染。此项不覆盖运行中的 GUI、外部服务或其他子命令。

`chaoxing today --cached` 的 `shortcuts` 与 GUI 共用四项计数与跳转：待做、未读分别打开对应筛选，进行中、课程都打开课程列表；进行中另附 `filteredArgv` 直接筛选签到记录。所有 `argv` 均带 `--cached`，须沿用同一账号和数据目录。通知本轮不可用时未读计数为 `null`，文字版显示「—」并单独标注上次缓存，不把旧记录算成本轮未读。`--human` 只列原快照限量预览、扫描范围与入口，不额外请求详情。

以下三项只读能力不需要额外的写入确认：

- `ai history 2 --guest --cached --human` 读取游客历史中第二条可见消息的原文；可将 `--guest` 换为 `--account ID`。序号从 1 开始，不计内部工具消息。省略序号仍列出全部可见历史，越界返回 `unavailable`。
- `network records --range last-year` 只查询去年；JSON 的 `rangeOptions` 始终列出与 GUI 共用的近一年、今年、去年及日期边界，查无记录时也可切换范围。
- `library-sync upload --human` 在线读取云端订阅词数量，分别显示同步词和要保留的其他订阅词数量，不输出词条正文。不加 `--force` 不上传。

`test/cli_homework_prefs_process_test.dart` 用独立进程验证 `settings alerts-status --cached`。首次在可写空目录运行时返回本机默认预警开关，账号与历史字段为空。切换预警开关后，同一账号仍可读到此前的检查结果，另一账号的历史保持独立。预警偏好由本机共用，状态查询不改写桌面账本。

`jh-read` 与 `jh-read screen` 共用 GUI 的学工平台记录解析。有效空表、独立的 11 列「暂无数据／暂无记录」占位或按学号过滤后无本人记录才显示空态。列数异常、学号空白、嵌套表格或占位与记录混杂时，整份列表读取失败，不返回部分行。独立命令返回 `network_failed`（退出码 4）；整页只将 `ssp` 标记为 `error`，保留可用进度和学分说明。这些分支使用合成响应验证。

独立 `jh-read` 的 `emptyState` 与 `jh-read screen` 的 `ssp.data.emptyState` 使用同一标题和说明，仅在确认没有本人记录时返回。`read-credit rules` 是公开说明入口，身份确认参数只适用于单项明细。

`jh-read screen` 的 `settings.argv` 对应 GUI 页头的入馆教育设置，指向 `settings sections libraryEdu`。游客及离线模式也可查看答题模式的选项和设置命令。

两个浏览器命令的 JSON 目录与单命令帮助均提供 `actionPolicy`，列出须显式指定
`--allow-actions` 才能调用的 `gatedOperations`，以及这些操作可能改变平台数据的说明。
文字帮助也会提示这个前置条件。帮助与能力查询无需登录或启动浏览器。


| 命令 | 作用 | 联网 | 需要登录 |
|---|---|---|---|
| `public-options <selector> [--query TEXT]` | 列出 GUI 公共查询使用的校区、院系、专业、楼宇、教室及班级/教师/课程候选项；`--query` 使用 GUI 同一套名称或代码包含匹配，保留候选顺序且不扩大原查询范围。`classes` / `teachers` / `courses` 加 `--use-defaults` 时默认用已发布学期，并在 JSON 返回实际 `term`。`classes --account-defaults` 预填共同空闲页的班级候选范围，返回实际 `term` 和 `filters`；不跨校区寻找本班、不自动选班，可把选中的班级码和筛选参数传给 `free-time` | 是 | 是 |
| `public-options account-defaults [--term 2026,0]` | 从所选账号的学籍缓存与「我的校区」偏好解析公共查询页的预填筛选码；联网匹配教务候选，不刷新学籍，不自动应用至其他命令 | 是 | 是 |
| `classroom-aliases [list\|remember ALIAS --campus CODE --room CODE\|forget ALIAS\|undo TOKEN]` | 读写 GUI 共用的本地别名；登记按校区实时清单验证教室码；忘掉单个键；撤销只恢复该次登记改动的键；`--cached` 仅能读 | 仅登记 | 仅登记 |
| `ai [status|profiles|use PROFILE_ID|chat PROMPT...]` | 查看/切换 GUI 同一份 AI 配置档；`chat` 使用同一内核客户端与多轮工具循环。AI 工具 schema 挂在只读 `CliCommand` 上作为能力声明，从已注册命令表发现；执行统一经过 CLI dispatcher 的 `--cached`、超时和错误分类。教师/班级/课程/教室课表先用 GUI 同源 `public-options` 解析名称，仅唯一匹配时查询；教室查询须同时唯一匹配校区和教室；`find_free_time` 可查本人课表缓存、多个教师/班级或其混合，并复用同一 CLI 无课算法。个人工具要求本机存在已保存账号；写命令和无只读能力声明的 GUI-only 工具不会下发；Key、姓名/学号等敏感标识及命令原始错误不回显 | chat 时 | 否（个人数据工具需已保存本人账号） |
| `ai create --stdin` / `ai edit PROFILE_ID --stdin` / `ai delete PROFILE_ID --force` | 新增、局部编辑、删除与 GUI 共用的 AI 配置档；新增或编辑后切为当前档。JSON 从标准输入接收；不回显 API Key、完整端点和额外系统提示词。详见下文 | 否 | 否 |
| `ai models [PROFILE_ID] [--cached]` / `ai test [PROFILE_ID]` | 模型候选与连接测试复用 GUI 的模型接口；默认当前配置档，也可指定配置档而不切换。不回显远端原始错误 | 默认是；候选可离线 | 否 |
| `ai history --account ID [--cached]` | 只读指定已保存账号的 GUI 本机对话，按原顺序返回可见的用户和助手文字、时间及错误标记；不输出工具参数、原始工具结果或系统提示，也不把记录上传给模型 | 否 | 必须显式指定本机已保存账号 |
| `ai chat --live PROMPT...` | stderr 上逐行输出正文增量 `{"event":"ai.text","delta":"…"}`；工具调用或重试清空已有预览时输出 `{"event":"ai.reset"}`。不单独输出推理、工具参数/结果和上游错误。关闭流式或降级为非流式时，收到完整正文后才发送该次片段，不强制向供应商启用流式。可与 `--continue` 同用；最终成功或错误仍以 stdout 的 JSON 信封和退出码为准（`--human` 不变），未开启时不输出预览；`--verbose` 的普通诊断可混入 stderr | 是 | 否（续聊需显式指定已保存账号） |
| `ai chat --account ID --continue PROMPT...` | 显式把该账号对话的可见文字作为上下文发给当前已配置的模型；不重发历史工具调用、原始结果、本地错误或系统提示。完成后将本轮问答追加到 GUI 同一份本机记录，`historySaved` 标明是否保存成功；不加 `--continue` 仍不读写对话历史 | 是 | 必须显式指定已保存账号；历史文字可能含个人信息 |
| `ai clear-history --account ID --force` | 与 GUI 共用删除逻辑，只清除指定账号的本机对话记录，不影响其他账号、游客记录或 AI 配置。不联网；存储失败时返回 `unavailable` | 否；修改本机存储，不接受 `--cached` | 必须显式指定已保存账号并用 `--force` 确认；清除无法恢复 |
| `settings [show|set KEY VALUE]` / `settings guid [status|set --stdin|clear --force]` | 查看或修改 GUI 共用的外观模式、五档主题强调色（`campusRed` / `blue` / `purple` / `stoneBlue` / `graphite`）、窗口与托盘偏好、主页布局、底部导航、我的校区、校历角标/人群显示、课表周末/网格线显示、上课提醒、首页作业倒计时格式、公共查询默认教学楼、AI 偏好、通知预警与学习通推送偏好；平台 GUID 状态仅返回掩码，设置从 stdin 读取 JSON，清除需 `--force`；不输出密钥；系统通知由 GUI 调度 | 否 | 否 |
| `settings sections [SECTION_ID] [--cached]` | 离线按 GUI 原有顺序列出共用的设置分节 ID、中文标题及 CLI 用法；指定 ID 读取单节。每节含 `entries: [{kind, usage}]`（读、写或预览）和 `notInCli`（未开放的操作）。仅列目录，不执行命令、不登录，不代表设置控件逐项等价 | 否 | 否 |
| `settings alerts-status [--account ID] [--cached]` | 只读本机预警偏好和同账号桌面账本。`enabled` 表示至少一项开启，`intervalMinutes` 表示配置周期；`status` 和 `statusText` 与 GUI 共用，全部关闭为 `disabled`，否则按是否有检查记录返回 `not_checked` / `checked`（不保证取数或投递成功）。关闭不抹去上次检查时间、结果与七类历史状态；不读 Android 原生账本，不执行检查或发送通知 | 否 | 是 |
| `settings alerts-check [--account ID]` | 与 Windows GUI 共用七类预警的在线取数和判定；返回 `preview: true`、`checkStatus`、`checkedAt`、`statuses` 与 `candidates`（`id/title/body/route`）。全关闭时返回 `disabled`，不执行检查，时间和分项状态为空；`checked` 表示完成评估（不保证每项取数成功）。状态是模拟结果，不是投递或写账回执。关闭项不取数；不发送通知、不记录检查、不消耗去重，不更新成绩页及电费/流量快照；离线请用 `alerts-status` | 是 | 是 |
| `settings class-reminder-plan [--account ID] [--cached]` | 与 Android GUI 共用课前提醒计算：使用本人课表缓存、作息表、本地调课与内置校历生成未来七天的预览，返回触发时间、上课时间和通知内容。缺资料与已计算但无提醒分开返回；不读写系统排期、不发送通知 | 否 | 计算需要；无账号时返回 `no_account`（关闭时返回 `disabled`） |
| `settings notice-push-status [--account ID] [--cached]` | 只读 GUI 同源桌面学习通推送账本：上次检查、结果、新通知数及保存的冷却时间；新通知数不代表成功投递，没检查为 `null`，不返回通知 ID，不联网、不轮询、不发通知，不读 Android 原生账本 | 否 | 是 |
| `settings ims-session [status|refresh] [--account ID]` | 本地教务会话状态 / 在线探活并按需续期；仅已保存账号，不返回令牌 | 仅 refresh | 是 |
| `settings background` | 显式查看已保存的应用及历史开屏图片路径；`settings show` 另含遮罩、模糊和是否设图，不回传本机路径 | 否 | 否 |
| `capabilities --json` | 机器可读：协议、命令、首页入口与其他界面的覆盖状态；不打开数据目录 | 否 | 否 |
| `platforms [ims\|comprehensive\|data-center] [--cached]` | 离线列出 GUI 原生平台选择器及其菜单入口；返回的下一步命令参数只供调用者另行执行，不自动登录或取数 | 否 | 否 |
| `status` | 本地登录态/账号/缓存概览（`--probe` 才探活 CAS） | 否 | 否 |
| `accounts [list\|use\|rm]` | 本地多账号列表 / 切换当前账号。`use` 只改本地选择，不验证登录 | 否 | 否 |
| `avatar [show]` / `avatar export --output PATH` / `avatar set --file PATH` / `avatar clear --force` | 查看、导出、更换或移除 GUI 共用的本地账号头像；不读取学籍证件照，导出不覆盖已有文件 | 否 | 须本机已有目标账号 |
| `login` | 统一认证口令登录，按需在原会话使用短信或扫码完成 MFA，写回与 GUI 共用的登录态 | 是 | 否 |
| `login --saved --user ID [--mfa sms\|qr]` | 与 GUI「账户 → 登录」共用内核切换流程：先验证目标账号已有 CAS 会话，失效才用其已保存口令重登，需要 MFA 时使用所选方式，成功才切换。返回 `reusedSession`，不输出凭据，不覆盖账号显示名或头像 | 是 | 须本机已有目标账号 |
| `auth-qr <cas\|wechat> --qr-out PATH [--timeout SECONDS]` | 导出 CAS 或微信扫码二维码并观察授权状态；共用内核二维码仓库，不覆盖文件，不建立应用登录态，手机确认后仍须按 GUI/CLI 登录流程完成认证 | 是 | 否 |
| `logout [--purge]` | 退出（默认只清会话+TGC） | 否 | 是 |
| `grades [--term all\|year\|semester] [--academic-year YYYY] [--semester 1\|2\|stage2] [--programs major,minor,micro] [--raw] [--only-failed] [--sort COLUMN[:asc\|desc]] [--retake-json JSON] [--cached]` | 按 GUI 同口径筛选、排序，返回成绩明细、贡献值、推免加权与成绩页总览，可临时模拟重修 | 是 | 是 |
| `transcript types` / `transcript send --type ID --email ADDRESS` | 查询可申请的本科生成绩单类型；显式将签章 PDF 投递到指定邮箱（不是本地导出） | 是 | 否（需本机平台 GUID） |
| `weighted [--type 1..7] [--cached]` | 加权成绩与班级/专业/年级排名；类型 1 额外返回成绩页同口径人数、百分比及分母来源 | 默认是，离线模式否 | 是 |
| `schedule [--year N] [--term 0\|1] [--week N\|--template] [--all] [--cached]` | 默认当前学期当前教学周；历史学期或开学前默认整学期模板；`--template` 显式看模板，`--all` 含已调走/停课占位。周课表复用 GUI 的 `scheduleBoardColumns`，含实际日期、假期、补课取源与账号调课记录；在线优先实时校历 | 默认刷新；`--cached` 严格离线 | 是 |
| `schedule --with-editor [--week N\|--template] [--all] [--cached]` | JSON 每个课节附 `editor`，复用 GUI 点选预填：普通课节保留原课程号、教学班、星期、节次、教室与教师；已调走占位和移动后课节指向同一调课记录。模板预填当前教学周，未知用第 1 周。不触发保存；不加此开关不输出 `editor` | 沿用 `schedule`；`--cached` 严格离线 | 是 |
| `reschedules [list\|add\|edit ID\|delete ID] [--year N] [--term 0\|1\|2]` | 读取及维护 GUI 同源、按账号和学期隔离的本地调课/停课/补课记录；`add` / `edit` 用 `--record-json` 传完整记录；写入拒绝 `--cached`，业务校验由 GUI / CLI 共用应用用例执行 | 否 | 是 |
| `reschedules clear --account ID --year YEAR --term 0\|1\|2 --force` | 与 GUI 共用清空用例；仅清指定已保存账号的指定学期（含第二阶段），不联网、不修改教务课表；成功返回该学期和空记录列表。写入不接受 `--cached` | 否 | 是，必须显式指定 |
| `reschedules conflict-preview --record-json JSON [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 和 GUI 调课编辑器共用时段冲突判断与提示文案。只检查生效首周，不叠加校历；在叠加其他本地调课后排除该草稿 ID、已调走/停课的占位及相同非空课号，按课名与节次去重并最多提示三项。`checked` 以空数组表示已检查但未发现冲突；`schedule_unavailable`（缺课表缓存）或 `not_applicable`（停课）返回 `conflicts: null`。仅读已保存账号、所选学期的缓存与记录，不联网、不写入、不认领旧版无账号账本 | 否 | 是 |
| `reschedules extra-courses [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 与 GUI 补课编辑器共用原始课表候选：按原顺序、同名取首条，返回课程号、课程名、教学班和预填教师。不叠加本地调课或校历；仅读本机已保存账号和所选学期的课表缓存。缓存缺失时为 `schedule_unavailable`、`courses: null`，仍可用自定义课程。不联网、不保存补课记录 | 否 | 是 |
| `reschedules editor [ID \| [--week N] [--day monday..sunday --period N]] [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 只读返回 GUI 同源的调课表单预填。无 ID 时为新建单次补课，默认当前教学周（不能确认则第 1 周），可用 `--week` 指定正在查看的周；同时传星期和节次复现点击课表空白格的预填，不检查该格是否空闲。有 ID 时返回所选账号和学期里的记录及可编辑字段，找不到返回 `unavailable`。不联网、不认领旧账本、不保存。课程候选另见 `extra-courses` | 否 | 是 |
| `today [--date] [--no-effects] [--all] [--cached]` | 按查询日期选学期和教学周；在线实时校历优先、失败回退内置，支持假期不排课、补课换课和本地调课。JSON 与人读输出均列当日事件及无课原因；默认只显示实际上课的课次，`--all` 含停课和已调走占位。`overview` 的今日课程卡与 GUI 一致，保留停课但排除已调走；`overview --date` 只影响这张卡。个人课表未取得时，聚合卡仍返回校历事件和来源，并保留课表错误；`courses`、`count` 与 `noClassReason` 为 `null`，不表示无课。独立 `today` 保持原有错误信封和退出码 | 是 | 是 |
| `live-class [--cached]` | 上课实况窗：当前、下一节、全天课次、教学周与作息表、倒计时及上课进度；与 GUI 共用课次投影、实况状态机及内核装配 | 是 | 是 |
| `student [--refresh] [--cached] [--full] [--with-data-center] [--show-sensitive --force]` | 学籍；`--full` 另含 GUI「我的」页的拼音、曾用名、培养/生源等字段及联系方式；`--with-data-center` 联网读取共同的字段合并视图和冲突，不接受离线参数；证件、家庭联系人、家庭经济及高考字段仅双确认后返回；银行账号及班主任电话还须核实相应来源的一卡通号；照片内容与路径始终省略 | 视缓存及选项 | 是 |
| `terms` | 公共查询可选学年学期 | 是 | 是 |
| `timetable --kind …` | 教师/班级/教室/课程课表；`--kind` 支持帮助中的名称和原教务代码，不传默认 `klass`。格子包含 GUI 同源的大节序号 `periodIndex`、首行文字 `primaryText` 与拆分片段 `parts`。`--use-defaults` 默认用已发布学期；`--account-defaults` 同样默认用已发布学期，并可按 GUI 共用解析预填本班或教务校区，JSON 返回实际 `filters`。手动指定班级范围或教室校区时不混入账号预填；无匹配时不查更宽范围。班级培养层次默认本科 05，`--train-level CODE` 可覆盖，`--train-level=` 不限；候选见 `public-options train-levels` | 是 | 是 |
| `free-classroom rooms (--campus CODE 或 --use-defaults) [--query TEXT]` | 浏览校区教室目录；按 GUI 同口径搜索名称或类型，按楼房和楼层分组。返回教室码、名称、容量和类型，不查占用或学期；显式校区优先 | 是 | 是 |
| `free-classroom [--campus CODE] [--use-defaults] [--term CODE] [--week N] [--weekdays 1,3,5] [--periods 1-2,5,8-9]` | 按学期、教学周、星期和节次找空教室；校区级查询含无排课教室。时段结果的 `roomCode` 可传给 `--room` 接着查单间；没有唯一目录匹配则为 `null`。楼房查询的目录只补编号和容量，不加入其他教室；`roomDirectoryAvailable` 表示已取得非空目录。`--room CODE/NAME/ALIAS` 可列指定周及整学期固定空档。两种模式都与 GUI 共用报表判定：只有教务明确返回「没有记录」才把空报表视作无排课，无法识别的报表或报表请求失败不返回空闲。`--use-defaults` 默认用当前教学周，未指定学期时优先当前已发布学期，其次首个发布项；没有发布项就不查报表 | 是 | 是 |
| `free-time [--use-defaults]`（`--self`，或 `--classes CODE[,CODE]` 和/或 `--teachers CODE[,CODE]`） | 本人课表缓存/刷新，或一至六个班级和/或教师的空闲时段；班级支持 `--campus`、`--department`、`--major`；`--use-defaults` 使用当前教学周，公共查询未显式指定学期时使用 GUI 同口径已发布学期；`--self --cached` 不查教务发布列表。`occupancy` 的 `periods` 是每节占用对象数，同下标的 `ownersByPeriod` 是占用对象（`kind`、`name`、如有 `code`），与 GUI 网格共用计算；AI 工具只保留每节数量。`complete=false` 时只返回已知占用及 `unresolvedTargets`（`no_report` / `network_failed` / `auth_failed`），`free` 和 `freeCount` 均为 `null`；全部未取到时报错并将逐项状态放进 `error.details`。`meta.source` 标识实际来源 | 视模式 | 是 |
| `electricity [--records] [--cached]` | 宿舍剩余电量（+ 最近充值记录）；余额与首页共用 24 小时快照；在线按同一规则返回带符号的 `balanceChange` 与 `balanceChangeText`；无可比前值、不变或仅离线读取时为 `null`。记录查询失败或离线时，仍保留余额，`records` 和 `recordsTotal` 为 `null`，`recordsStatus` 区分错误与离线 | 视模式 | 是 |
| `electricity screen` | 复用电费详情页自动查询规则：先有本机记忆，无平台标识就查该房间；有平台标识则核对所选已保存账号后，余额和最近 20 条充值记录都查校方充值绑定房间。返回 `rememberedRoom`、实际 `roomId` 与 `roomSource`；校方绑定查失败不回退到另一房间，记录失败仍保留余额。`balanceCard` 与 GUI 共用标题、数值、单位、显示宿舍和充值按钮标签；标签不保证可充值，不增加请求。不改绑定，不提交充值，不写首页快照；无离线模式 | 是 | 是 |
| `electricity records [--recharge-room] [--page N] [--record-count N]` | 独立分页读取充值记录，不依赖余额也不发起扣款。默认查同账号本机记住房间；`--recharge-room` 则核对本人平台身份后查询校方充值绑定房间，适合核对付款回执。默认第 1 页、每页 20 条（1–100），无离线模式 | 是 | 是 |
| `electricity campuses / buildings [CAMPUS_ID] / floors BUILDING_ID / rooms FLOOR_ID` | 逐级读取宿舍目录，取得内部 ID 和房间编码。`buildings` 返回实际 `campusId`；不传时复用 GUI 的预选规则，优先该账号本机记住房间的校区，其次「我的校区」。没有可用默认值时返回 `unavailable`，需显式选校区 | 是 | 否 |
| `electricity building-rooms BUILDING_ID` | 复用 GUI 选房页的整栋查询，按校方楼层顺序返回 `floors[].rooms` 和 `roomCount`，保留楼层、房间 ID 与有值的房号。纯读取，不改变本机或校方绑定；某层请求失败时不把其余楼层当成完整目录 | 是 | 否 |
| `electricity binding [--cached] / check ROOM_ID` / `check --recharge-room` | 查看本机记忆；或联网查指定房间电量。`--recharge-room` 先核验平台身份与所选本机账号一致，再查校方充值绑定房间；只读，不写绑定或余额快照，不提交充值 | 仅 `check` | 是 |
| `electricity select / bind CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID` | 校验完整目录路径；`select` 只记在本机，`bind` 更改所选已保存账号的线上绑定，须加 `--force` | 是 | 是 |
| `electricity recharge-options` | 查询当前账号的校方绑定房间、充值金额限制、GUI 快选档位（`quickAmountsYuan`）及可用渠道，不提交扣款 | 是 | 是 |
| `electricity recharge-preview ROOM_ID --amount YUAN` | 复用正式扣款的预检，核对本人账号、校方绑定房间、房间充值下限及唯一受支持的校园卡渠道。返回核实的房间、拟扣款金额和方式，不创建订单、不扣款；正式支付仍须单独确认并重新核对 | 是 | 是 |
| `electricity campus-card ROOM_ID --amount YUAN --force` | 从本机已保存账号的校园卡直接充值校方绑定房间；房间、账号、金额下限和唯一校园卡渠道全部在线核验后单次提交，不自动重试。回执异常返回 `outcome_unknown`，先核对校园卡流水与充值记录 | 是 | 是 |
| `overview [--date YYYY-MM-DD] [--cached \| --refresh]` | 一次汇总首页今日课程、校历、电费、网费余额、校园网流量、成绩、作业、排名与志愿累计/本学年/上一学年时长；每张卡独立返回 `ok` / `error` / `unavailable`。未登录时只读内置校历和指定日事件（`meta.source=bundled`），个人卡片标记 `unavailable/not_logged_in`，不读取个人数据也不联网。志愿卡与 GUI 共用 AppKernel 的活动读取及校历学年统计，学年日期未知时两学年时长返回 null。网费余额卡不读取或嵌套宿舍电费；无余额或离线无快照时是 `unavailable`，使用 GUI 同源网费快照时 `meta.source=cache`，保留 `data.fetchedAt` 与已有 `data.refreshError`。校园网流量刷新失败时，只回退到同账号、同平台标识、24 小时内且仍在账期的快照，并返回原保存时间和 `meta.refreshError`；独立 `network usage` 在线失败仍返回错误；离线模式严格不联网，志愿与排名读取同账号 24 小时内的快照（志愿另校验学年，排名只读类型 1），缺失时各自返回 `unavailable` 和 `cache_miss`；`--refresh` 额外刷新学习通作业，不可与离线参数并用 | 视模式 | 仅个人卡片需要 |
| `net-fee [--cached]` | 网费余额、与上次成功余额的变化量（`balanceChange`，元；无变化或缓存不可得时为 null）与近期充值记录；GUI / CLI 共用双源汇总及 24 小时缓存；`--cached` 严格只读该账号和 GUID 对应快照 | 视模式 | 是 |
| `net-fee docs <faq\|notice> [--cached]` | 充值答疑或须知；复用 GUI 的校方原文解析和最近成功快照，返回出处与缓存状态 | 视模式 | 否 |
| `net-fee recharge-options [--cached]` | 离线读取网费页充值表单的常用金额、目标余额档位、默认金额和支付方式；这是内置选项，不代表实时渠道状态 | 否 | 否 |
| `net-fee recharge-preview USER (--amount YUAN [--balance YUAN] \| --target YUAN --balance YUAN) [--cached]` | 共用 GUI 的账号格式、金额校验、目标余额差额和充值后余额估算；显式提供余额时返回 `balanceBeforeYuan` 和 `estimatedBalanceAfterYuan`，不联网、不创建订单、不扣款 | 否 | 否 |
| `net-fee checkout USER --amount YUAN --qr-out PATH --force [--wait-seconds 1..600 \| --interactive]` | 微信扫码：显式确认后向校方提交一次，导出该笔订单的 JPG；可在同次调用中自动轮询，或交互查单和补导。不覆盖文件、不自动付款、不保存会话 | 是 | 否 |
| `net-fee web-pay USER --amount YUAN [--cached]` | 与 GUI 的备用入口共用账号、金额校验和校方网页地址（`paymentPageUrl` 含用户显式提供的上网账号及预填金额，不含会话凭据）。CLI 只生成链接，不联网、不启动浏览器、不提交订单；打开后由用户在网页操作。上一笔结果不明时先核对，不要重复下单 | 否 | 否 |
| `net-fee campus-card USER --amount YUAN --force [--with-reading]` | 校园卡直接扣款：须选择本机已保存的账号，且收款账号与校方实时计费账号均匹配；只提交一次，不自动重试，回执不明时先核对充值记录。显式加 `--with-reading` 可在校方确认扣款后读回同一账号的余额和充值记录；读取失败或超时仍保留已确认的扣款回执 | 是 | 是 |
| `network [overview\|usage\|bills\|payments\|sessions\|history\|records\|devices\|plans\|operations\|stop-logs\|reopen-logs\|package-logs\|package-options]` | 本人校园网概览、周期用量、年度账单、充值、在线会话、近期/区间上网记录、绑定设备、资费、业务办理/报停/复通/套餐记录及可选套餐；`records` 支持 `--from YYYY-MM-DD --to YYYY-MM-DD`（默认近一年）；`usage` 返回套餐名、已用时长、周期流量及与上次成功快照的变化文案，`--cached` 返回该账号当前周期的首页同源快照与保存时间，不联网。省略密码、证件号、MAC/IP、设备会话标识、终端/备注、内部 ID 与 csrfToken 等敏感信息 | 视模式 | 需本地保存账号及本人平台标识 |
| `network profile [--show-password --force]` | 从 GUI 同一内核方法读取本人上网账号、姓名、掩码证件号、套餐、计费周期和在线设备限额；不更新流量快照。上网密码默认掩码，同时指定两个参数才在结果中输出明文。不返回完整证件号、联系字段或会话凭据；账号不匹配时不返回资料 | 联网 | 需本地保存账号及本人平台标识 |
| `network reserve-package PLAN_NAME --force` | 从 `package-options` 取完整且唯一的套餐名。GUI / CLI 共用内核：同一会话核验账号、读可选项、只提交一次，以新增套餐变更记录确认。结果为 `outcome_unknown` 时先查 `package-logs`，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `network disconnect SESSION_KEY --force` / `network unbind DEVICE_KEY --force` | 从 `sessions` / `devices` 取 `key`；不接收裸会话 ID 或 MAC。GUI / CLI 共用内核：在同一已核验会话重新定位唯一目标，只发送一次，再从完整列表确认目标已消失。结果为 `outcome_unknown` 时先重新查询，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `network change-password --stdin --force` | 从管道或重定向读取一行 UTF-8 JSON，字段为 `oldPassword`、`newPassword`。不接受命令行密码，不回显密码、凭据或原始回执。与 GUI 共用核验和单次提交；明确受理时返回 `accepted`，不代表已独立验证新密码。若返回 `outcome_unknown`，先通过校园网认证页面核对，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| network update-profile --stdin --force | 从标准输入读取一行 JSON，必须显式提供 phone、email、address、company 四个非空字符串；命令行参数不接收个人资料值，输出不回显个人资料。当前不推断部分更新或清空语义；写入前核验本人账号与页面校验码，发送后结果不明返回 outcome_unknown，应先到校园网账号设置页核对 | 联网 | 需本地保存账号及本人平台标识 |
| `network stop now\|scheduled --force`、`network reopen now --force`、`network reopen scheduled --date YYYY-MM-DD --force` | 立即办理回查同一账号的状态确实改变才返回 `effective`；预约只在明确受理时返回 `accepted`，不代表已生效。复通预约日期须为明天或以后。结果为 `outcome_unknown` 时查看概览和办理记录，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `mail [--show-password]` | 本人邮箱地址与学校下发的初始密码；默认掩码，显式 `--show-password` 才返回明文 | 是 | 是 |
| `leave list` / `detail INSTANCE_ID` / `approvals INSTANCE_ID` / `proof INSTANCE_ID --output PATH` | 查询本人请假及审批；通过审批可导出校方签章 PDF 原件（默认）或 300 DPI PNG，不覆盖已有文件 | 只读联网 | 账号、平台 GUID；PNG 另需本地 PDFium |
| `leave list --human` / `items[].detailArgv` | 文本输出使用 GUI 卡片的标题、状态及副标题。合法空页显示「暂无请假记录」，JSON 同时提供 `emptyState.message`。每条 `detailArgv` 可直接读取该申请的详情，列出记录时不会自动查详情。如需沿用显式账号，将 `--account ID` 放在参数里的 `--` 之前 | 同 `leave list` | 同 `leave list` |
| `leave draft show` / `save --values FILE` / `clear --force` / `preview [--values FILE] [--prefill FILE]` | GUI 共用的按账号草稿；预览复用校方默认值和表单校验，不保存或提交，默认隐藏电话 | 本地读写；预览联网 | 账号；预览另需平台 GUID |
| `leave draft upload --file PATH --force` / `attachment --output PATH` / `leave submit --approver USERNAME --force [--values FILE] [--prefill FILE]` | 从文件上传材料到现有草稿；下载草稿材料（不覆盖）；显式指定本次校方候选并确认提交。提交成功才清草稿，结果不明先查列表，不得自动重试 | 联网 | 账号、平台 GUID |
| `data-center <overview [--show-sensitive]|peers|peer-list RELATION [--query TEXT]|peer-count|related-counts|extra|pages|page|basic-info|my-fields>` | GUI 数据中心的个人概览、关系数据、扩展模块与子页面；概览班主任电话默认脱敏，仅 overview 显式 `--show-sensitive` 才显示；基础信息/子页面敏感字段始终省略 | 是 | 是 |
| `data-center relogin [--account ID]` | 与 GUI「重新登录」共用会话续签，清除并换取指定账号的数据中心会话，不切换当前账号，不输出凭证 | 是 | 是；不接受离线标志 |
| `data-center relations` | GUI 关系卡的排序、同班／舍友合并人数、数据来源及同年级占比。每条 `items[].rosterArgv` 指向对应的 `peer-list`，沿用同一账号可另行读取名单并按 `--query` 筛选。查询关系卡不会输出名单条目 | 是 | 是；需联网 |
| `curriculum colleges` / `curriculum majors --year YYYY --college-code CODE` | 年级、学院与专业目录；两个子命令均支持 `--cached`、`--refresh` | 视缓存 | 是 |
| `curriculum [--year YYYY --college-code CODE --major-code CODE] [--cached] [--refresh] [--with-terms] [--with-practice] [--query TEXT] [--group category\|term\|flat] [--filter all\|compulsory\|elective\|core]` | 默认本专业，也可显式选择；含完整理论课程详情，`browse` 复用 GUI 搜索 / 快筛 / 分组；按学期分组自动读取学期侧表，可合并实践环节与重叠项数 | 视缓存 | 是 |
| `teaching-plan [--theory-only \| --practice-only]` | 本人主修教学进度计划表；默认同时返回理论课程与实践环节，筛选项互斥 | 是 | 是 |
| `practice-curriculum [--year YYYY --college-code CODE --major-code CODE] [--cached \| --refresh] [--query TEXT] [--group category\|term\|flat] [--filter all\|compulsory\|elective\|core]` | 默认本专业，也可显式选择；返回实践明细、类别学分与同 GUI 口径的 `browse`（必修筛选下保留，选修 / 主干筛选下筛空） | 视缓存 | 是 |
| `course-selection [result\|all\|cancelled\|session\|quota\|scopes\|departments\|grade-majors\|optional\|sections\|timetable\|expansion\|submit\|drop]` | 本学期 / 入学以来结果、被取消课程、选课轮次与额度、课程范围/院系/年级专业选项、可选课程及教学班；`optional` 支持 `--channel plan\|cross-grade`、`--scope`、`--department`、`--njzy`、`--keyword`、`--vacancy` 和客户端 `--category-key` / `--attribute`；加 `--with-credit-targets` 读取本人毕业学分报告，返回 `creditGap`、`creditTargetsReady` 及逐门 `creditTarget`，与 GUI 共用缺口和标签判定。依据不齐时仍返回课程列表，不贴标签，缺口数字为 `null`；不加参数不额外取报告。`sections` 用 `--internal-code` 读教学班；`timetable` 与 `expansion` 读取开课课表和扩容审核列表；`submit` / `drop` 均须 `--force` 显式确认，并由 GUI / CLI 共用用例做写前核验与写后对账；扩容申请仍须在教务网页操作 | 是 | 是 |
| `graduation [--cached]` | 毕业学分进度、差额与逐门课；必修、实践、选修卡复用 GUI 的完成门数与进度比例，包含实践方案标识和选修分项计入/溢出学分；缺数据的分项统计为 `null`，三路资料不齐时返回 `ready:false` 与 `missing`；离线复用同账号要求表快照 | 视模式 | 是 |
| `course-selection credit-gap [--cached]` | 单独读取选课页「毕业学分缺口」卡及明细，不进入选课轮次。复用 `optional --with-credit-targets` 的 `creditGap` 结构，含各项要求、课程池门数与学分、未修必修课及其学分合计。离线只读同账号的成绩和要求表快照及本地培养方案；依据不足时 `ready:false`、`remaining:null` | 视模式 | 是 |
| `rules [list\|search\|read]` | 校规库检索与读全文（**完全离线**，读随包 `assets/`） | 否 | 否 |
| `rules outline DOC_ID [--human]` | 返回 GUI 阅读器的跳转目录、版本、所属通知与附件关系。与完整 `rules read DOC_ID` 一样，通过 `originalActions` 返回打开和预览原件的参数，沿用显式的 `--assets-dir`。人读目录也显示对应 GUI「原件」按钮的打开命令。执行原件命令时才检查 PDF；无目录项时提示读全文 | 否 | 否 |
| `rules read DOC_ID --block-index N [--human]` | N 是该文档 `outline` 项的 `blockIndex`（从 0 起，不是目录序号）。只返回所选章节（止于下一章前）或单张分类表，JSON 的 `selection` 标明目标，`blocks` 保留合并单元格。不按同名标题猜测；非目录位置返回 `usage` | 否 | 否 |
| `wiki [list\|search\|read\|image]` | 校园百科目录、标题及正文搜索、搜索 JSON 的 `titleHits[].location` 和 `display` 复用 GUI 的标题位置（无可显示位置时为空字符串）、空态、下一步建议和缺页提示；原始 Markdown、GUI 同源正文块及出处、按页内序号定位随包图片；`image --preview --json` 离线返回单张 WebP 的 `mimeType` 和 `base64`（最多 4 MiB），不返回本机路径 | 否 | 否 |
| `sites [list\|favorite\|unfavorite]` | 网站目录、筛选和 GUI 共用的全局收藏 | 否 | 否 |
| `campus [list\|set ID\|clear\|sync]` | 校区地址、邮编和 GUI 共用的「我的校区」偏好。`sync` 查询本机当前账号在学工系统的校区（`centerCampus`），仅补齐空设置（`filledFromCenter`），不覆盖已有偏好；`list` 不联网 | 仅 `sync` | 仅 `sync` |
| `campus-map [list\|vector [CAMPUS_ID]\|official MAP_ID]` | 校区目录、随包经纬度矢量数据与 OSM 署名、官网原图的本地绝对路径。`list` 返回 `myCampus`、`defaultVectorCampus`，相关官网原图置顶并标记 `isMyCampus`；`vector` 不传 ID 时与 GUI 一样默认「我的校区」，未设置则用蛟桥园，显式 ID 优先。`labelCandidates` 是 GUI 排版候选（`name`、WGS84 `lon` / `lat`、`priority`，优先级降序、同级按资源顺序），不代表当前屏幕可见；原始 `label` 图层不变 | 否 | 否 |
| `volunteer [--account ID]` / `volunteer export --output PATH [--account ID]` | 本人志愿活动记录、累计认定时长、分数与各档位达标状态；`progressFraction` 与 `activityTimeText` 复用 GUI 口径（比例 0–1，日期未取得是空串）；原样下载学校认定登记表到指定路径，不覆盖已有文件 | 是 | 是 |
| `second-class [--account ID] [--show-sensitive --force]` | 本人第二课堂成绩单、学分预警；总进度及各板块 `progressFraction` 与 GUI 共用（0–1，无有效要求时为 null）。成绩单抬头默认省略，仅在双确认且学号匹配所选账号时返回 GUI 可见的姓名、学号、班级、专业及学院；学号不匹配返回 `unavailable` | 是 | 是 |
| `competition [applications\|application-detail ID\|application-award ID\|games\|awards GAME_ID\|publicity\|publicity-detail ID]` | 本人申请列表、详情与加分，全校公示列表/详情，比赛目录及可选奖项；只读 | 是 | 是 |
| `competition delete ID --year YEAR --name EXACT_NAME --force [--account ID]` | 显式确认删除本人申请；写前核对目标、写后核对列表；不自动重发 | 是 | 是 |
| `competition members (--name NAME\|--student-id ID) [--page N] [--account ID]` | 查询团队成员，可同时按姓名和学号筛选；返回内部成员 ID 和学号 | 是 | 是 |
| `competition apply --values FILE --force [--account ID]` | 提交本人个人或团队申请；与 GUI 共用奖项、成员与证书校验，写后核对本人申请 | 是 | 是 |
| `competition-award [--range PRESET 或 --from YYYY-MM-DD --to YYYY-MM-DD] [--team-total] [--account ID] [--cached]` | 离线读取 GUI 共用的竞赛奖励报告、材料自动带入、奖励标准、赛事目录和计入原因；默认团队奖金按人均展示 | 否 | 需本地保存账号 |
| `competition-award catalog [KEYWORD] [--cached]` | 搜索竞赛目录，返回原文 ID 和可用于预览或登记的预填 `draft` | 否 | 不需账号 |
| `competition-award record remove-preview ID` · `coefficient remove-preview NAME` | 离线预览与 GUI 同源的删除确认说明，分别适用于本人手填记录和已保存的赛事系数，预览不写账本 | 否 | 需本地保存账号 |
| `competition-award record preview --values FILE [--cached]` | 按与 GUI 登记表单相同的口径测算单条草稿，返回团队总额和个人金额 | 否 | 不需账号，不写账本 |
| `recommendation [--account ID] [--cached]` | 推免主干/非主干加权、附加分、材料自动带入、逐条计入原因及规则目录 | 否 | 需本地保存账号 |
| `recommendation catalog [KEYWORD] [--category CATEGORY] [--cached]` | 与 GUI 加分登记表单共用搜索，返回规则原文 ID 和可编辑的条目草稿；类别为 contest、patent、copyright、honor、research | 否 | 不需账号 |
| `recommendation record remove-preview ID [--cached]` | 离线预览本人手填加分项的删除确认说明，与 GUI 共用文案，预览不写账本 | 否 | 需本地保存账号 |
| `recommendation record` / `competition-award record`：`add --values FILE`、`edit ID --values FILE`、`remove ID` | 离线维护与 GUI 共用的手填记录；写入不接受 `--cached` / `--no-refresh` | 否 | 需本地保存账号 |
| `<competition-award\|recommendation> material <exclude\|restore> MATERIAL_ID [--account ID]` | 忽略或恢复该页从材料库自动带入的记录，不修改原材料 | 否 | 需本地保存账号；写入不接受 `--cached` |
| `competition-award coefficient set NAME FACTOR [--account ID]` / `competition-award coefficient remove NAME [--account ID]` | 设置或移除赛事经验系数 | 否 | 需本地保存账号；写入不接受 `--cached` |
| `jh-read [--account ID] [--show-sensitive --force] [--human]` | 单独读取本人学工平台加分记录，按完整学号过滤同名结果。JSON 保留原字段及 GUI 共用的 `bonusLabel`、`entryLearningLabel`、`borrowQualifiedLabel`；`--human` 区分「未录入」与「否」，无本人记录时显示 GUI 的空态说明。姓名、学号、学院和班级须双重确认；已生成详单时返回 `hasDetail: true`，不返回详单 ID | 是 | 是 |
| `read-credit [score|progress] [--account ID]` | 阅读学分平台总览、GUI 同源四部分实际进度；进度由 AppKernel 共用聚合。进度总卡的 `creditDescription`、`progressNote`、`cultureNote` 与 GUI 同源，`jh-read screen` 复用同一投影；人读输出不为文化活动判定四部分完成状态，平台认定完成但无计数时仍显示「平台 已完成」 | 是 | 需本地保存账号 |
| `read-credit detail KIND [--account ID] [--show-sensitive]` | 四类实时明细；行数据不含身份列，仅显式请求时单独返回 GUI 同源的页首身份卡 | 是 | 需本地保存账号 |
| `read-credit rules [--cached]` | GUI 同源的四部分学分说明、认定和更新提示 | 否 | 否 |
| `cxstar [overview` / `categories` / `hot-search` / `books CATEGORY_ID` / `search KEYWORD` / `catalog BOOK_ID` / `progress BOOK_ID` / `report BOOK_ID] [--account ID]` | 畅想之星统计、阅读记录、书架分类、热搜、书单与全库检索、逐书目录、续读位置和阅读报告；仅书单与检索支持 `--page N` | 是 | 需本地保存账号；书架与逐书查询只接受个人会话 |
| `cxstar page BOOK_ID PAGE --output PATH --force [--format pdf\|png] [--account ID]` | 显式开启一次阅读会话并导出平台加密 PDF 原件（结果包含打开口令），或用本机 PDFium 导出该页 PNG（不输出口令）。PNG 最长边 2400 像素，渲染不追加平台请求。可能计入阅读时长；不启动定时心跳、不自动保存续读位；不覆盖已有文件 | 是 | 需本地保存账号与个人会话 |
| `cxstar read BOOK_ID --output-dir DIR --force [--account ID]` | 仅前台交互终端可用；输入 `next` / `prev` / `goto PAGE` 翻页，`catalog` 在 stderr 展示同源目录及可用跳页命令，`quit` 退出。越界提示不结束会话；重复翻到本次已导出且文件仍在的页，只保存续读位，不重复下载或覆盖。首次到达各页保存加密 PDF，口令随机器结果返回。开始时和每次成功的 60 秒心跳后读取 GUI 同源的今日已计分钟数，实时显示走 stderr，退出 JSON 附最后一次成功的 `todayReadMinutes` 与 `readingStatsUpdatedAt`（UTC；未取到时均为 null）。统计或目录获取失败不阻断翻页。可能计入阅读时长；不覆盖已有文件；退出或超时停止心跳，需要长时间阅读可指定 `--timeout 600` | 是 | 需本地保存账号与个人会话、终端 stdin |
| `cxstar set-progress BOOK_ID PAGE --force [--account ID]` | 开启一次个人阅读会话并保存续读位置；不抓取正文、不发定时心跳 | 是 | 仅统一认证绑定的个人会话 |
| `cxstar session [status` / `set-token` / `clear-token]` | 查看本机是否配置手工回退令牌，或设置 / 清除；令牌仅从 stdin 接收（终端不回显），结果只返回是否配置；对本安装生效，不接受 `--account`；仅状态查询允许 `--cached` | 否 | 否 |
| `cxstar session renew [--account ID]` | 通过统一认证重建指定账号的个人会话；失败不删除原会话，不切换磁盘当前账号；若需要 MFA，先单独完成 `sjxufe login` | 是 | 需本地保存账号 |
| `library-edu [summary\|grades\|chapters\|ranking\|profile]` / `library-edu bank` | 新生入馆教育成绩、章节/线索进度、排行榜和个人资料；排行榜和 GUI 共用摘要与前 60 条，`topRank` 是榜首而非本人名次；`status` 区分 `ok` / `empty`，读取失败仍报错，`hiddenRowCount` 标明未展示条数，`--human` 可直接读榜；章节节点的 `imageSource` 是与 GUI 共用的节点图标完整地址；`bank` 返回 GUI 后门模式同源的本地题库题数，不联网、不暴露答案内容；默认遮蔽个人资料中的账号，仅 `--show-sensitive` 显示 | 除 bank 外是 | 在线视图需本地保存账号；bank 不需账号 |
| `library-edu profile [--show-sensitive] [--human]` | 与 GUI 共用个人资料页校验、缺字段文案和手机号绑定说明。只读取资料，无短信操作；可识别资料中的缺字段列入 `missingFields`，不能识别为资料页时返回 `network_failed`。默认遮蔽 `data` 与 `meta` 的账号；`--show-sensitive` 只对 JSON 生效，`--human` 始终遮蔽账号 | 是；不接受 --cached | 需本地保存账号 |
| `library-edu chapter CHAPTER_ID [--account ID]` | 只读取首页列出的指定章节地图，不逐章请求、不标记线索为已读、不打开考试。返回该账号本机的线索阅读标记；未解锁时返回占位和 `previousChapterId`（首章为 null） | 是；不接受 --cached | 需本地保存账号 |
| `library-edu relogin --force [--account ID]` | 复用 GUI 的入馆教育会话重建操作；只更新指定账号，不切换当前账号、不打印票据 | 是；不接受 --cached | 需本地保存账号；不启动交互式 MFA |
| `library-edu content NODE_ID --force` | 阅读线索正文并记录学习进度（包括 GUI 共用的本地已浏览标记）；`imageSources` 按阅读顺序给出与 GUI 共用的正文图片完整地址，`imageUrls` 保留相对路径；命令本身不下载图片 | 是 | 需确认；不是只读请求 |
| `library-edu image IMAGE_SOURCE --output PATH` | 导出 `content` 返回的一张正文图片或 `chapters` 返回的一张线索图标。只请求校方公开图片路径，不跟随跳转；只接收可识别的位图，单张至多 16 MiB；不覆盖输出文件 | 是；不接受 --cached | 不需账号或 Cookie；不重新打开正文，不改变学习进度 |
| `library-edu exam-pass CHAPTER_ID --force` | 后门模式下复用 GUI 线索逐条补全/复核、开考、题库优先探底并在明确失败时自动重开最多 10 轮；复用同一考试检查点 | 是；不接受 --cached | 需本地保存账号；仅后门模式；回执不明时停止 |
| `library-edu exam-pass-all --force` | 从服务端章节列表起按顺序运行单章流程，首个未通过、受锁或结果不明时停止；若已有可恢复检查点，从该章继续，不覆盖本账号其他考试检查点 | 是；不接受 --cached | 需本地保存账号；仅后门模式；每个单章仍使用相同检查点与不重放规则 |
| `library-edu exam-start CHAPTER_ID --force` / `exam-question CHAPTER_ID` / `exam-answer CHAPTER_ID --question ID --answer VALUE [--prop KEY] --force` / `exam-probe CHAPTER_ID --force` / `exam-finish CHAPTER_ID --force` / `exam-forget CHAPTER_ID --force` | 开考、续看当前题、手动逐题提交（`--prop` 仅可使用上一题回执给出的道具重答）、题库优先自动探底与交卷；探底遵守 GUI 共用答题模式：normal 模式明确失败后停止，backdoor 模式明确失败后最多自动重开 10 轮；结果不明时始终停止且不重放。忘记本地指针不撤销服务器状态 | 除 forget 外需要联网；不接受 --cached | 复用 GUI 的内核仓库、账号会话与答题模式偏好 |
| `library-sync [status\|local-status\|enable\|disable\|upload\|auto-upload\|restore\|clear]` | `local-status --cached` 离线查看开关、上传时间、自动配额与冷却，并比较所选账号本机数据和上次读回验证的完整上传；不核对当前云端。`auto-upload --cached` 离线预览单次自动上传资格；云端操作不回传订阅词原文 | 云端操作及确认开启需要；自动上传仅用当前账号，关闭或限流时不建立远端会话 | `enable --confirm-disclosure` 才保存全局开关，不立即上传；`disable` 只停自动上传。上传、恢复、清理需 `--force`；恢复还须传入预览的 `--snapshot-id ID`，版本变化或留档失败均中止。`auto-upload --force` 执行一轮共享自动上传流程，跳过时返回 `skippedReason`（`disabled` / `cooldown` / `daily_limit`）；改动监听、防抖定时、回前台触发仍由 GUI 执行 |

图书馆云同步首次云端写请求前超时是普通超时；发出写请求后超时返回 `outcome_unknown`。后者应先核对云端状态（恢复还需核对本机数据），不要直接重试。命令超时后不再发送新的云端写请求，但已发出的请求无法撤回。

`library-sync status`（也是省略子命令时的默认动作）只读取一次云端，保留槽位校验与订阅词计数，并返回与 GUI 恢复确认框及 CLI 恢复预览共用的 `snapshot` 摘要。读取成功但没有可恢复快照时为 `snapshot: null`，`emptyState.message` 与 GUI 共用。读取失败仍返回网络错误。`--human` 同时显示摘要（或无快照提示）与槽位校验结果。两种输出都不包含订阅词原文，不写入云端或本机同步数据。

`library-sync local-status --cached` 的 `lastUploadResult` 是 GUI / CLI 共用、安装级的最近一笔上传回执：`status` 为 `confirmed`（有已验证副本）或 `unconfirmed`（未能确认成功，不代表云端未被修改），带完成时间 `finishedAt`（epoch ms）及是否自动触发 `automatic`；确认成功时可带 `verifiedCopies` 和 `trim`。没有回执（包括旧版数据）或成功清除云端后为 `null`。回执不含订阅词或异常原文；它也不代表此刻本机与云端一致。

`library-sync auto-upload --cached` 在开关、冷却和配额都允许，但本机没有当前账号时，返回 `eligible: false`、`skippedReason: no_current_account` 和本机状态。

`library-sync clear --cached` 在没有保存账号时也可读清除说明与本机同步开关。条数为 `null`，执行清除仍须显式指定账号并确认。

同一命令的 `localChangesSinceVerifiedUpload` 与 GUI 的本机改动行共用内核：`different` / `unchanged` 表示本机同步范围内的数据不同于 / 等于本安装、同账号上次读回验证的完整上传；`unknown` 表示缺少可信基准或无法读取本机数据。比较完全离线，不核对当前云端，不输出数据内容或指纹；旧回执不能充当基准。上传被裁剪、未能确认或成功清理会使相关账号的原基准失效。GUI 的防抖监听仍独立负责自动上传，不是这项比对的信号来源。
| `aa [--account ID] [--cached]` / `aa members list|add|edit ID|delete ID|self|import-roommates|backfill` / `aa expenses list|add|edit ID|delete ID` | 本人 AA 账本、净额与转账建议；成员和开销本地增删改；self 读取本地本人资料并导入，import-roommates 导入舍友，backfill 补全现有成员标识；金额以整数分输出 | self 仅本地；import-roommates / backfill 联网 | 需本地保存账号；联网动作不支持 --cached |
| `materials [--account ID] [--cached]` / `materials types` / `materials activities TYPE_ID [KEYWORD]` / `materials attachments ID` / `materials add --record-json JSON` / `materials edit ID --record-json JSON` / `materials attach ID PATH...` / `materials detach ID INDEX` / `materials delete ID --force` | 共用 GUI 的类型目录、添加向导候选目录、账号账本、计分、校验和附件目录；`attachments` 显式返回附件路径、存在状态和字节数；删除前可运行 `materials delete-preview ID` 查看影响 | 写操作不接受 `--cached` / `--no-refresh` | 需本地保存账号（`types`、`activities` 除外） |
| `fill-form inspect|export` | 扫描 DOCX、按 GUI 默认学年或显式 `--year` 自动建议、支持手工覆盖并导出；可显式刷新志愿时长 | 按需 | 显式指定学年或账号时须有对应的已保存账号 |
| `zongce [--year-end YYYY] [--account ID] [--cached] [--refresh-volunteer] [--refresh-tice] [--refresh-curriculum]` / `zongce manual set --values JSON` | 五育分数、总评与等次；默认读取教务成绩与本人同学年志愿快照，手填志愿值优先；可显式刷新志愿时长、读取对应学年实测体测（只用于本次计算），或补取加权所需的实践环节；可按字段局部修改 GUI 共用的学年手动项 | 默认否，显式刷新时按需 | 需本地保存账号；`--cached` / `--no-refresh` 不能与刷新选项同用；手动项写入不支持刷新选项 |
| `zongce rules [SECTION_OR_RULE_ID] [--cached]` | 列出综测页规则索引，或按界面分节键 / 规则 ID 读取有序说明行和表格；与 GUI 共用规则数据 | 否 | 不需要账号 |
| `zongce tice save [--year-end YYYY] [--account ID]` | 读取本人对应学年的实测体测分数，仅回填共用账本的 `tScore` | 是 | 需本地保存账号及本人学籍缓存，不能与离线选项同用；已免测则跳过 |
| `zongce options [--cached]` | 与 GUI 共用的可选测评学年、默认学年、占比预设与容差、排名选项 | 否 | 不需要账号 |
| `score-estimate [--query TEXT \| --course-id ID] [--goal SCORE] [--account ID] [--cached \| --refresh-curriculum]` | 本人成绩估计、逐课成绩来源与加权汇总；默认按 GUI 初始目标 85 分反推期末所需分，`--goal` 可指定 0–100 的目标总评，并返回可行 / 需补平时分 / 不可达状态 | 默认否；显式允许时只补取缺失的培养方案相关缓存 | 需本地保存账号 |
| `score-estimate model` | 查看 GUI 同源的计分模型、分项计分方式和目标反推说明 | 否 | 无需账号 |
| `score-estimate course/part/deadline add/update/delete` | 本地课程、分项和截止事项增删改；截止事项另支持 `done` / `undone` | 否 | 需本地保存账号；写操作不接受 `--cached` / `--no-refresh` |
| `score-estimate deadline reminders [--course-id ID] [--cached]` | 离线预览 GUI 截止通知的计划、触发时间及通知 ID | 否 | 只读账本，不读取或登记系统通知 |
| `score-estimate import-schedule preview [--cached]` · `apply [--from-cache]` | 预览或追加导入本学期课表课程 | 默认是，可显式只读课表缓存 | GUI 与 CLI 共用导入规则；只有 apply 写分数估计账本 |
| `chaoxing [--account ID] [--cached]` / `chaoxing courses [--term TERM] [--query TEXT]` / `chaoxing refresh` / `chaoxing check-now` / `chaoxing detail COURSE_KEY --section progress\|study\|signs\|materials` | 学习通课程、作业、签到状态和通知的 GUI 共用快照；课程列表按 GUI 同源学期与关键词规则筛选，并附课程作业预览；显式刷新与 GUI 共用仓库及限流/风控/缓存保留流程；`check-now` 只取最新通知并返回结果，不改快照、推送账本或本地通知状态；按快照中的单课程键在线读取课程进度、学习统计、单课签到统计；进度中可打开的小节提供稳定 `entryKey`，不输出平台内部 ID | 此行的 refresh、check-now 及所列课程详情不支持 `--cached`（稳定返回 `cache_miss`）；快照及课程列表支持 | 需本地保存账号；详情与刷新遵守学习通限流与风控冷却 |
| `chaoxing today [--account ID] [--cached]` | 与 GUI 共用「今天」工作台投影：按同一顺序预览进行中签到、待做与最近完成作业、未读通知，以及尚未匹配到本地作业的通知提醒；预览有条数限制，总数不截断。保留快照时间、扫描失败/未扫标记；通知本轮不可用时，`unreadNoticeCount` 为 null，旧条数由 `cachedUnreadNoticeCount` 单独报告 | 默认及 `--cached` 均严格离线；无同账号快照则 `cache_miss` | 需本地保存账号 |
| `chaoxing space [--account ID]` | 复用打开 GUI 学习空间时的账号级会话，读取认证落地页的标题和菜单名称；只返回固定入口 URL，不返回菜单内部地址、签名、凭据或原始 HTML，不读写快照。不执行 WebView 脚本、不替代站内导航 | 是；`--cached` 返回 `cache_miss`，取不到可用菜单返回 `unavailable` | 需本地保存账号 |
| `chaoxing space inbox [--account ID]` | 只读学习空间收件箱当前可取页与首页红点，不标已读、不读写快照。`hasNew` 为布尔或 `null`（红点响应不可用），不是未读条数；`noticeCount` 是本次返回的条数，不是收件箱总数 | 是；离线返回 `cache_miss`；列表不可用返回 `unavailable` | 需本地保存账号 |
| `chaoxing space courses [--account ID]` | 复用 GUI 数据仓库实时读取课程清单与教学班标识，不扫描作业、不读写快照，也不输出站内认证地址；离线课程与作业预览仍用 `chaoxing courses --cached` | 是；离线返回 `cache_miss` | 需本地保存账号 |
| `chaoxing detail COURSE_KEY --section progress` | 与 GUI 共用章节进度，`hasData=false` 表示本次没有取得可解析的章节，不等于零进度；`chapterCount`、`pendingSectionCount` 等只统计本次取到的章节，不代表整门课。章、节名称提供 GUI 同源的 `display`；两端使用同一课件入口条件，必要信息不全时 `entryKey` 为 `null`，不暴露签名或内部身份字段 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing detail COURSE_KEY --section study [--show-sensitive --force]` | 与 GUI 共用课程学习统计；`cards` 只包含取到的记录（保留真实零值），`unavailableCards` 按页面顺序报告没取到的统计卡 ID 和标题；远端未返回任何可用统计时返回 `unavailable`，不输出上游错误正文；页头可能含姓名，默认省略，仅双确认后返回 `headerText`（平台未给则为 `null`）；不输出请求签名 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；遵守仓库限流和风控 |
| overview 的 homework 卡 | 与 GUI 首页作业卡共用账号级学习通快照，输出待交作业、课程、截止/逾期与扫描不完整状态；`works[].remainingText` 复用 GUI 倒计时规则，`warningCode` 区分限流、部分失败、待扫描、未更新；未完成的快照仍返回已取得的待交作业（`fetchedAt: null`）；既无完成时间又无可展示作业时返回 `cache_miss` | 默认仅读快照；仅 `overview --refresh` 调共享扫描，不强制跳过进程内冷却；失败时有可展示快照则返回 `meta.source=cache` 和 `meta.refreshError`，否则单卡返回错误 | 需本地保存账号 |
| `chaoxing detail COURSE_KEY --section overview [--cached]` | 与 GUI 共用课程概览：从当前账号快照列出该课程的作业和通知、指定教学班的签到，以及扫描失败、未完成和通知可用性提示。`meta.source=cache`，即使不传 `--cached` 也不触发网络请求或更新快照 | 否 | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing detail COURSE_KEY --section signs [--cached]` | 只查询指定教学班。`--cached` 与 GUI 打开课程签到页一样读取已有记录，`refreshStatus` 为 `not_requested`。省略时刷新该班统计，结果为 `ok`、`throttled` 或 `failed`，后两种保留旧数据并标记 `meta.source=cache`。两种模式都不执行签到 | `--cached` 否，默认是 | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing signs [COURSE_KEY] [--filter all\|unknown\|known\|ongoing] [--query TEXT] [--cached]` | 与 GUI 共用签到列表的关键词匹配和进行中优先的排序。可按教学班范围读取；返回筛选前与匹配条数、未知状态条数，以及失败、待扫描和跳过的课程键；单条 `key` 可供 `chaoxing sign` 后续补查 | 否；始终只读当前账号快照，不补查个人状态或执行签到 | 需本地保存账号；省略课程键时列出全部课程 |
| `chaoxing refresh-signs --force [--all]` | 复用 GUI「补全全部状态」的共享仓库，默认按当前学期范围逐课读签到统计，`--all` 含往期；只更新签到快照，不执行签到、不逐条补查。返回本次成功、失败与尚未尝试的课程键；遇安全验证立即停，保留已更新和旧数据 | 是；`--cached` 返回 `cache_miss`，离线查询用 `chaoxing signs` | 需本地保存账号及课程快照；`--force` 仅确认开始，不绕过安全验证或仓库冷却 |
| `chaoxing clear-cache --account ID --force` | 复用 GUI 的快照存储，仅删除指定账号本机的学习通快照；不联网、不改线上数据，也不删除账号或统一认证凭据。删除失败返回 `unavailable`，快照已不存在时可安全重复执行 | 否；会写本机存储，不接受 `--cached` | 必须显式指定已保存账号并以 `--force` 确认，不支持批量清除 |
| `chaoxing sign SIGN_KEY [--class-id ID] [--cached]` | 与 GUI 共用仓库，按需查询单条签到的个人状态并更新共享快照；查到已知状态标记 `ok`，未识别标记 `unconfirmed`，请求失败返回旧记录并标记 `failed`；不执行签到。保留原始 `sign` 字段，增补 `key`、`ongoing` 和与 GUI 弹窗同口径的 `display`（状态、课程、方式、起止/实签时间、时长、当前状态及人数）；弹窗不展示的可选行对应 `null` | 默认联网；`--cached` 仅读快照并标记 `not_requested` | 从签到列表复制 `key`；同键对应多个教学班时，须用 `--class-id` 提供该条的 `classId` |
| `chaoxing check-now [--push-preview] [--account ID]` | 与设置页“立即检查一次”共用学习通仓库，返回 `checked`、`noticeCount` 和安全投影后的通知；加 `--push-preview` 时，按同账号的本机桌面账本与 GUI 共用的首轮、去重、排序和合并规则，额外输出 `pushPreview`（`firstRun`、`newCount`、`overflowCount`、`messages`）。不更新快照或账本、不发送系统通知、不读取 Android 原生账本；`null` 取数结果返回 `network_failed`，不会伪装成空列表 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；预览是候选通知，不是投递回执 |
| `chaoxing slides COURSE_KEY SECTION_KEY [--output FILE [--page N]]` | 按当前课程进度的小节 `entryKey` 唯一定位课件，采集并校验完整页序。不带 `--output` 时只返回 `title` 和 `pageCount`，不下载图片、不写文件；传 `--output` 导出整份 PDF，另加 `--page N`（从 1 开始）则只下载指定页并返回 `page` 和 `pageCount`，超范围不写文件 | 需要联网；`--cached` 返回 `cache_miss` | `SECTION_KEY` 从 progress 的 `sections[].entryKey` 复制；需要可用 Edge/Chrome（可用 `SJXUFE_BROWSER_PATH` 指定）；输出目录须已存在且不覆盖已有文件；不输出 TGC、enc 或签名地址 |
| `chaoxing detail COURSE_KEY [FOLDER_NAME_OR_KEY ...] --section materials [--file NAME_OR_KEY --output FILE]` | 使用 GUI 共用仓库逐层读取资料目录；列表为可识别条目给出不含平台标识/签名的 `entryKey`；只下载平台允许的指定文件 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从对应 `rows` 复制 `entryKey`；列表重排不影响 key，条目消失则拒绝；已有输出路径不覆盖 |
| `chaoxing notice NOTICE_ID [--cached] [--show-sensitive]` | 与 GUI 共用通知快照、正文拆块、作业关联和详情显示规则；返回 `courseName`（快照中没有则为 `null`）、`senderDisplay` 和 `recipientText`；受信任来源的图片块含 `entryKey`，不输出媒体地址，也不更改已读状态 | 否；始终读快照 | `NOTICE_ID` 来自 `notices[].id`；收件范围默认只显示已读/未读汇总，姓名和班级仅在显式指定 `--show-sensitive` 时输出；`attachments[].senderForbidsDownload` 是 GUI 同源的平台禁下载标记，与 `downloadAllowed` 独立（例如附件只是作业入口） |
| `chaoxing notice NOTICE_ID attachment NAME_OR_KEY --output FILE` | 与 GUI 共用通知附件下载；附件列表为云盘文件给出不含内部资源标识/签名的 `entryKey`，只导出平台允许下载的文件 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从 `attachments` 复制 `entryKey`；需要已存在的输出目录，不覆盖已有路径，不接收任意 URL |
| `chaoxing notice NOTICE_ID media ENTRY_KEY --output FILE` | 通过学习通仓库导出通知正文里指定的位图；仅访问受信任的 HTTPS 域，逐跳校验，不打开 iframe 或包装页，不更改已读状态 | 是；`--cached` 返回 `cache_miss` | 从 `body[].entryKey` 选图片，不接收 URL，不覆盖已有路径，远端返回非位图则不落盘 |
| `chaoxing work WORK_KEY [--account ID]` | 与 GUI 共用仓库读取单份作业题干、选项、可见的本人作答、附件名称与章节门控；不返回签名或附件地址，不暂存或提交 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；`WORK_KEY` 来自快照 `works[].key`，作业及所属教学班必须唯一 |
| `chaoxing work WORK_KEY attachment NAME_OR_KEY --output FILE [--account ID]` | 与 GUI 共用作业附件下载；作业题页列表为每个可下载附件给出不含签名 URL 的 `entryKey`，用于显式选择同名附件；结果只含附件名称、输出路径、MIME 类型与字节数 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从 `attachments` 复制 `entryKey`；需要已存在的输出目录，不覆盖已有路径，不接收任意 URL |
| `chaoxing work WORK_KEY draft\|submit --values FILE --force [--account ID]` | 与 GUI 共用作业请求构造器与仓库。按最新题页读取提交字段；答案文件为 UTF-8 JSON 对象，键为全部题号，值为纯文本，留空显式写空字符串 | 是；`--cached` 返回 `cache_miss` | 两种写入均需 `--force`；正式提交不可撤回；无明确回执返回 `outcome_unknown`，先核对线上状态，不自动重试 |
| `tice [--year YYYY | overall] [--account ID]` | 本人学年实测及分项；`yearReport` 叠加已保存估分。`items[].standardBandIndex` 是本人性别、学年段下的 GUI 高亮档（从零起算，不含表头；与 `tice standard` 对应 `bands` 顺序相同，无匹配为 `null`）；`overall` 汇总 GUI 同口径四学年毕业总评、缺项折算和已保存估分 | 实测是；未来测试学年仅本地 | 需本地保存账号及本人学籍 |
| `tice estimate list/put/remove/remove-year` | 读取、写入或删除与 GUI 共用的估分，支持未来测试学年，耐力跑可按分:秒输入 | 否 | 需本地保存账号及本人学籍 |
| `tice standard --sex male|female [--kind KIND]` | 从 GUI 计分所用的标准表读七项或指定单项：权重、BMI 区间和非 BMI 项两个年级段的得分阈值 | 否 | 否 |
| `tice original [--section intro|weights|scoring|appendix]` | 教育部原文与表格，复用 GUI 的随包原文及分节规则；不传分节则返回全文 | 否 | 否 |
| `calendar [--no-fetch]` | 学年学期、教学周、月历与官方安排；在线返回 GUI 同口径的 `schoolYear`（学年起止、三学段两假期及当前查询学段大事点，按培养层次筛选，未知则不过滤），以及月历每个日期的 `dayMarks`（复用 `CalendarMarkIndex`，含角标、说明、过滤去重后的事件、教务原始标注与判定原因）。`arrangement.events` 仍保留官方原始事件。学籍仅读当前账号本地缓存；显示偏好与 GUI 共用 Hive 设置。离线只提供内置学期安排，不提供教务月历、时间线或逐日标记 | 是 | 否 |
| `ehall request [URL] [--max-body-bytes N]` | 复用 GUI 的统一认证登录态，读取智慧江财 HTML / JS / 同域 GET 响应 | 是 | 是 |
| `ehall-browser [--account ID] [--data-dir PATH] [--allow-actions]` | 启动隔离的无头 Edge/Chrome，通过 JSONL 检查和操作门户 DOM | 是 | 是 |

- `network bills --human` 显示所查年份、与 GUI 共用的四个快捷年份，以及指定年份的命令。没有账单时同时显示 GUI 同源的空态文案。

### 教室别名撤销

`classroom-aliases remember` 返回 `data.undoToken`（登记没有改变任何键时为 `null`）。在同一数据目录调用 `classroom-aliases undo TOKEN`，不联网、不需要账号；返回 `changed: true, status: "undone"` 表示已撤销，`changed: false, status: "conflict"` 表示至少一个受影响的键已不再匹配登记结果，整次不写入。凭据格式无效返回 `usage`。GUI 和 CLI 共用按键比较、回滚的领域规则，不恢复整表，也不回退无关改动。`forget ALIAS` 仍只删除一个键，不等同于撤销。凭据包含受影响的本地别名及教室快照，不应上传或跨数据目录使用。

### 入馆教育考试与学习进度

- `library-edu summary` 与 GUI 一样分别读取成绩和章节进度。单项失败时仍返回另一项，`unavailableSources` 列出没取到的 `grades` 或 `chapters`，对应数据字段省略；两项都失败时返回错误。`summary` 和 `grades` 中的 `currentGrade` 对应 GUI 的「本次成绩」（平台首条记录），没有成绩时为 `null`，不按分数重新排序。
- `library-edu ranking` 与 GUI 共用榜单响应判定：明确的空榜提示或含平台表头的空榜可正常读取；无法识别的页面、榜单有内容但没有可读行时返回 `network_failed`，GUI 显示可重试的错误，不报「暂无排行数据」。正常榜单仍使用原有排序和返回字段。
- `exam-pass CHAPTER_ID --force` 是 GUI「通过此章节」的 CLI 编排：仅后门模式可用；先补全并复核线索，再开考、题库优先自动探底，遇到明确失败最多自动重开 10 轮。若本地已有本章检查点则续跑，不覆盖其他章节的检查点。`exam-pass-all --force` 按服务端章节顺序串行运行上述流程，首个非 `passed` 结果即停止；若有本地检查点，从对应章节恢复。重跑时可能重新打开已通过章节的线索，但服务器已通过状态会阻止再次消耗其考试机会。仍保留每个开考/答题操作的写前检查点；回执不明即停且不重放。该命令会消耗答题机会并改变平台学习/考试记录，只有显式 `--force` 执行。
- `exam-start CHAPTER_ID --force` → `exam-question CHAPTER_ID` → `exam-answer CHAPTER_ID --question ID --answer VALUE --force` → `exam-finish CHAPTER_ID --force`。选择题传选项代号，多选使用逗号分隔；文本题传原文。也可对当前本地考试运行 `exam-probe CHAPTER_ID --force`：逐题优先使用 GUI 共用题库答案，未命中时以首个选项或固定文本试探，并把平台回执的正确答案写回共享题库；normal 模式失败即停，backdoor 模式遇到平台明确失败回执时最多重开 10 轮，成功后交卷。开考前仍需线索已放行；也可单独运行 `clue-sweep CHAPTER_ID --force`。CLI 本地每账号只保留一场；不要同时在 GUI 或网页打开同账号考试。
- `exam-status` 与开考访问同一入口，可能建立考试记录；现在也必须带 `--force`。若平台返回可答题会话，继续用 `exam-question`，勿再次开考。仅想了解章节是否满足可考条件，先查 `library-edu chapters`。
- 手动作答读取题目时，后门模式会提供与 GUI 同源的 `question.prefill`，其中 `text` 为本地题库文本，`optionCodes` 为当前题仍存在的选项代号。公共模式、未命中和选项已全部失效时为 `null`。预填只读，提交仍经 `exam-answer`。
- 若答错且平台下发可用道具，回执和后续 `exam-question` 会返回 `retry.questionId` 与 `retry.props[].key`。可用 `exam-question CHAPTER_ID --question ID` 再查看该题，并用 `exam-answer CHAPTER_ID --question ID --answer VALUE --prop KEY --force` 显式重答。答下一题或交卷即放弃上一题的重答机会；最后一题的道具可在交卷前使用。道具键仅适用于本账号、本场的最新对应回执，每次重答后的新回执会替换旧键。
- CLI 在派发前保存本地检查点。若未取得明确回执，返回 `outcome_unknown`、停住本场，不重放。先去平台核对；确认不再继续该记录后，才能用 `exam-forget CHAPTER_ID --force` 清除本地指针（不会撤销远端变更）。服务器考试记录 ID、选项和道具内部 ID、会话 Cookie 不进结果；可用 `exam-answer --prop KEY` 使用上一题回执提供的道具重答。题库条目管理没有 GUI 可见入口，未作为 CLI 功能开放。

### `ehall request` 的边界

- 默认请求 `http://ehall.jxufe.edu.cn/`；也可传位置 URL 或 `--url URL`，两种写法互斥。只接受智慧江财门户同域的 HTTP(S) URL（标准端口），只发 GET；门户登录/登出回调、CAS 主机和跨域重定向均不作为业务请求目标。
- GUI WebView、CLI HTTP 和下述 CLI 无头浏览器共用 `AppKernel` 的智慧江财认证流程。GUI 通过 `prepareEhallWebRequest` 准备内嵌请求，允许交互式 MFA；两条 CLI 路径不启动 MFA，需先通过 `sjxufe login` 完成验证。不读取 WebView 存储、不导出 TGC/CASTGC、不保存本次响应或请求级 Cookie。`ehall request` 不运行 JS、不操作 DOM；HTML/JS 仅作为原始响应文本返回。
- 默认响应正文截取上限 262144 字节，可用 `--max-body-bytes N` 调整；输出包含 `url`、`statusCode`、`contentType`、允许列表内的 `headers`、`body`、`bodyTruncated`。这是输出正文上限，不代表远端传输字节数上限。业务 4xx/5xx 原样保留在 `data.statusCode`，不转换成 CLI 失败。
- 响应正文可能包含个人信息或其他敏感业务数据；使用者需自行保护终端历史、重定向输出和 agent 上下文。工具不宣称对业务正文做脱敏。
- `--cached` 当前没有对应缓存，稳定返回 `cache_miss`，且不会发起认证或网络请求。

### 智慧江财与学习通浏览器：按文案点击

智慧江财与学习通浏览器的 `click-text` 均可按唯一文案点击主文档内的链接、按钮、`role="menuitem"` 菜单项或原生折叠标题（`<details>` 的第一个 `<summary>`）。仍须启动时显式启用 `--allow-actions`。点击与语义快照共用可见性、禁用及正文筛选规则：闭合内容、不可见和惰性元素不参与匹配，编辑区文字不计入标签，且只匹配完整标签，不接受快照截断后的文案。不同类型的控件也会互相判重；标签重复返回 `ambiguous`，唯一匹配但声明禁用返回 `not_found`，均不执行动作。不点击嵌入页；展开结果可再用 `snapshot` 读取。

### `ehall-browser` 的边界与 JSONL 协议

- 该命令会启动独立的无头 Edge/Chrome 实例和临时 profile；先通过内核复用账号凭据取得 CAS 会话，再在浏览器内完成门户登录跳转。TGC 不进入 stdout/stderr，也不写入应用持久化数据。可用 `SJXUFE_BROWSER_PATH` 指定浏览器可执行文件；未指定时按平台查找 Edge/Chrome。
- 进程启动后先输出 `{"ok":true,"event":"ready","data":{"browser":"headless","allowActions":false}}`，之后 stdin 每行接收一个 JSON 对象、stdout 每行返回一个 JSON envelope。操作为 `{"op":"navigate","url":"..."}`、`{"op":"source"}`、`{"op":"dom"}`、`{"op":"back"}`、`{"op":"forward"}`、`{"op":"screenshot","path":"...png"}`、`{"op":"eval","script":"..."}`、`{"op":"click","selector":"..."}`、`{"op":"close"}`。
- `back` / `forward` 使用浏览器原生历史，可跳转时返回 `data: true`，到达历史边界时返回 `data: false`。`screenshot` 将当前页面 PNG 写到指定路径，成功只返回绝对路径、格式和字节数，不把图片数据写进 stdout；目标已存在时返回 `output_exists` 且不覆盖。`close` 回答后结束会话；EOF 也会关闭会话。
- `navigate` 仅接受智慧江财门户同源的 HTTP(S) 标准端口 URL；门户自身的 CAS 跳转由浏览器处理。成功时返回实际门户落点，不含查询参数或片段；新文档只等待本次主文档加载，未落到门户或停在认证回调时不报成功。`source` 返回当前 document 的 `outerHTML`；`dom` 返回带节点数/深度限制的树快照，避免单次响应无限膨胀。
- **默认只允许导航和读取**。`eval` 与 `click` 可触发任意页面脚本或业务副作用，只有启动时显式加 `--allow-actions` 才开放；即便启用，错误、超时或关闭浏览器也不保证撤销已发生的页面副作用。不要把不可信脚本交给该会话。
- 任意页面正文、HTML 和 DOM 属性都可能含个人信息；stdout 是 agent 可见的数据通道，调用方应按敏感数据保护。浏览器 profile 在关闭时递归删除，不用于保存登录态。
- 命令需要本机可启动的 Edge/Chrome。自动发现路径不覆盖所有自定义安装位置；找不到时配置 `SJXUFE_BROWSER_PATH`。当前真实浏览器启动、WebView 登录态迁移及门户页面行为仍需在有浏览器和校园网/CAS 的环境验收。

首页入口的覆盖以 `sjxufe capabilities --json` 和代码中的 `cliFeatureCoverage` 为准；
不要在本文固定入口总数或各覆盖状态数量，以免新增命令后统计过期。`supported` 不表示复制界面绘制或平台交互；`partial` 附有欠缺说明。

核对业务覆盖时，以应用实际可读、可执行的行为为准。宿舍电费的微信支付仅作为不可用选项展示，GUI 和 CLI 都只发起校园卡扣款；选课的扩容页在原生 GUI 中也只读，正式申请要去教务网页。上述两项不算 CLI 独有缺口。智慧江财可通过 CLI 读取页面与 DOM，但嵌入的校方子服务没有逐项结构化契约；访问门户不等于验证了每项子服务。

验收记录与能力清单分别维护。例如「我的」即使已列出全部对应命令，仍需用真实账号核对学籍归属。查看当前版本的覆盖状态请用 `capabilities --json`。

- **窗口、托盘与页面过渡**。离线运行 `settings sections appearance --cached` 可发现窗口和历史命令。带 `requiresRunningWindowsGui: true` 的条目要在同一数据目录下有运行中的 Windows 应用才能执行。标题栏和 CLI 都优先使用当前网页的前进后退，网页不能继续时才使用应用历史。组件测试覆盖了两个方向和旧网页延迟销毁的情况。导航回执只确认宿主收到请求，页面切换结果仍需在实际窗口核对。
- **设置**。`settings sections publicQuery` 列出直接写入默认教学楼的参数。`settings sections cloudSync` 列出 `library-sync clear --cached [--account ID]`，这条预览命令不会清理云端数据。
- **校园网**。`net-fee campus-card --with-reading` 的合成测试覆盖了扣款成功后余额无效、缺少充值记录列表和记录损坏。CLI 保留 `paymentStatus: paid`，不会再次扣款。若回退到缓存，查看 `reading.source` 和 `reading.refreshError`。无可用结果时 `reading.recordsStatus` 为 `unconfirmed`，成功读到空列表才可判定当次查询没有记录。

`net-fee checkout --interactive` 从 stdin 逐行接收 `check`（查同一笔订单）、`qr [PATH]`（补导同一笔订单的二维码，省略路径则尝试最初指定的路径）、`quit`（结束）。确认已付款、stdin EOF 或超时也会结束。只创建一笔订单，补导不会覆盖已存在的文件。`--interactive` 和 `--wait-seconds` 互斥；总时限包括发起下单、操作和等待 stdin，较长时可显式增加 `--timeout`。提示和中间查单状态走 stderr，stdout 只输出最终结果（`--json` 下为一个 JSON 信封）。查单不可读标记 `unknown`，不代表未付款；已知订单在超时或 stdin 出错时随 `error.details` 返回。校方收银台会话只保留在当前进程中，不能恢复旧进程或接管 GUI 中已打开的订单。

公共查询的 `free-time` 返回 GUI 同口径的最长连续空档 `longestFreePeriods`（没有空档为 0、课表不全为 null）；空教室按时间查询返回每间的 `allFree` 及汇总 `allFreeCount`，按教室查则返回 `weeklyLongestFreePeriods`。
`volunteer` 的 `score` 和 `milestones[]` 与志愿时长页共用累计认定进度，不是综测学年志愿分；记录保留原有数字 `hours`，并提供页面原样展示的 `recognizedHours`。
项目 GUI 展示的借阅计数已由 `data-center overview` 和 `read-credit` 覆盖，未发现独立的原生借阅历史或续借页。

`data-center overview` 保留原始 `borrowCounts`，并通过 `borrowStatistics.rows` 返回 GUI 同源的本周、本月、本年。`count: null` 表示该周期缺项，`count: 0` 表示来源明确返回零，`displayCount` 对两者都显示为零。借阅来源失败时返回 `borrowStatistics.status: error` 和 `network_failed`，省略三行并保留其他概览数据。

GUI 阅读学分、`read-credit detail` 和 `cxstar screen` 的经典阅读学分区块共用明细归属核验。读取所有行及重复身份列，优先使用一卡通号，其次为读者学号、学号。所选身份列中的任一非空值明确属于其他账号时，整份明细均不提供。身份依据不足时保留 CLI 默认的脱敏结果，显式请求身份卡仍须全部匹配。CXStar 的独立阅读统计可照常返回。
`data-center peer-list RELATION [--query TEXT]` 读取 GUI 关系名单：`class` 和 `dorm` 合并两份名单并标注每行来源，其他关系只读一份。`listedCount` 是已取回的去重人数，`matchedCount` 是按姓名、学号或副标题本地筛选后的数量；`sources[].total` 是各来源报告的总数，不可相加当作合并总人数。`truncated: null` 表示无法确认名单是否完整。旧的 `peers DIMENSION` 仍只返回指定维度，返回结构不变。
`data-center relations` 按 GUI 关系卡的顺序返回人数。`countSource` 为 `merged-roster` 时是两份已取名单合并去重后的人数（`rosterTruncated: true` 时不是完整人数，`null` 表示无法确认名单是否完整）；名单失败则标为 `aggregate-fallback`，其他关系直接用聚合数 `aggregate`。`gradeRatio` 为 0 到 1 的比例；不适用或分母不可用时为 `null`。`unavailableSources` 标注未取得的整组聚合来源。既有 `related-counts` 的原始计数结构不变。
`data-center relogin` 复用 GUI 的操作：先清除当前所选账号的旧数据中心会话，再通过统一认证换取新会话；成功返回 `renewed: true`。若统一认证需要交互式验证，先运行 `sjxufe login --user <学号>`，再重试；CLI 不在换会话时启动 MFA 交互。结束后按需重新执行数据读取命令。

- `weighted` 的类型 1 在 `rankings.class/major/grade` 返回 `total`、`percent`（同 GUI 保留一位小数）、`totalSource`（`data-center` 或 `fallback`）。班级与专业沿用数据中心的关系计数，年级取同年级同学院人数；不可用时沿用成绩页的回退值。其他加权类型没有核实的分母，不返回该字段；`overview` 与 GUI 首页一致，只取名次。
- `weighted --cached` 只读 GUI/CLI 共用的同账号、同类型、24 小时内的成功结果，返回 `meta.source: cache` 与 `meta.fetchedAt`；无有效排名快照时返回 `cache_miss`。类型 1 的三项分母独立读取 24 小时内成功取得的正整数，缺项才标记 `fallback`；失败刷新不覆盖有效快照。不会保存上游 HTML、姓名或会话凭据。
- `transcript types` 除可申请的类型外，也返回和 GUI 一致的学信网成绩单验证地址 `verifyUrl`，不自动打开浏览器。
材料库已支持读取、增删改、附件导入/移除、AI 识图预填及图片拼 PDF。综测另支持按学年局部更新手动项；学习通支持显式刷新、单课程和单作业在线详情、逐层浏览课程资料、缓存通知详情和作业关联、导出平台允许的课程资料与通知/作业附件（含通过列表 entryKey 精确选择同名项）、导出通知正文里受信任来源的位图、查询课件页数及导出整份 PDF 或单页图，以及显式确认的作业暂存和正式提交。GUI 与 CLI 经同一内核完成课件认证、阅读入口组装、完整页序校验和有序下载，共用 PDF 生成逻辑；GUI 仍使用内嵌 WebView 采集，CLI 使用隔离 Edge/Chrome，两端保留各自既有阅读器入口路径。GUI 和 CLI 对通知 iframe 均只提示，CLI 不导出外域图片。首页各卡仍可单独调用；`overview` 另提供一次读取并逐项报告状态的聚合结果。

- `materials` 保留平铺的 `items`，另返回 GUI 同序的 `groups`（类型、标题、数量及组内有序的 `materialIds`），不重复输出材料条目。
- `materials add` 至少要在 JSON 中指定 `typeId`；可用类型和档位见 `materials types`。示例：`{"typeId":"eduPart","name":"示例活动","qty":2}`。`materials edit` 只修改给出的字段。允许的字段为 `typeId`、`name`、`dateIso`、`org`、`cat`、`note`、`level`、`opt`、`qty`、`manualScore`、`isTeam`、`teamSize`、`rank`；ID 和附件不接受 JSON 直写。日期可空，非空须为有效 `YYYY-MM-DD`。新增竞赛未显式指定类别时尝试匹配目录。
- `materials activities TYPE_ID [KEYWORD]` 离线读取 GUI 添加向导的二级候选，复用排序、分组和别名搜索。例如“大数据挑战赛”命中“中国高校计算机大赛”。候选返回 `title`、`group`、`other` 和 `draft`；后者含类型及适用的预填名称、档位、竞赛类别，补齐其他字段后可传给 `materials add --record-json`。无需账号；接受 `--cached`。
- `materials attach` 将本地文件复制到账本附件目录，失败时清理本次已复制文件，不改动源文件；`materials detach` 使用 `attachments` 列表中从 0 开始的索引。移除材料或附件时仅清理不再被账本引用的附件。常规列表不输出附件路径。
- `materials images-to-pdf IMAGE... --output PATH` 不需要账号、不联网；与 GUI 共用图片校验、方向校正、透明底铺白及一图一页的生成逻辑。按参数顺序合成，页面保留图片比例且适配 A4 范围；只创建新文件，返回绝对路径、页数、字节数。作为文件写入命令，不接受 `--cached` / `--no-refresh`。
- `materials scan IMAGE` 与 GUI 共用图片压缩、视觉模型请求和预填规则。使用设置中当前启用的 AI 配置，不需要校园账号；只把显式选中的图片发送到该 AI 端点，不接受 `--cached` / `--no-refresh`。返回 `draft`（可核对后交给 `materials add --record-json`）、模型自评和识别到的档位索引，不会自动保存或附加图片。

`zongce` 的 `contributingMaterialIds` 报告 GUI 同样高亮的德育材料和智育竞赛材料，可与 `materials` 的条目 ID 对照；不表示其他分项没有材料参与。`options` 中测评学年以结束年编码，占比预设可作为 `manual set --values` 的 `weights` 对象。

`zongce` 的 `data.volunteer` 优先使用手填值（`manual`）；否则默认只读同账号、同测评学年且 24 小时内的自动快照（`cache`，附 `fetchedAt`）。首页和综测由同一内核按校历生成主学年快照，不把首页的对照学年当成综测数据。`--refresh-volunteer` 只在未手填时联网（`live`）；刷新失败可使用仍有效的快照，并标注 `refresh: unavailable`。没有可按学年归集的数据返回 `unavailable` 和 `null`，不会将其记为零小时。`--cached` / `--no-refresh` 不得与刷新选项同用。

`zongce --refresh-tice` 通过 AppKernel 中 GUI 共用的学籍缓存解析本人学号，只查询综测学年开始年（`year-end - 1`）的秋季体测结果；返回 `data.tice.source` 为 `live`、`local` 或 `exempt`。实时值覆盖本次测算的体育基分，但不会保存到账本；无本人学籍缓存、查无有效分数或网络失败时保留本地手填值，并用 `refresh: unavailable` 标注。严格离线读取不联网，不能与该选项同用。

需要写入时显式调用 `zongce tice save`。成功返回 `status: saved` 和 `score`，离线综测随后读取同一分数。已标记免测或在查询期间勾选免测则返回 `status: exempt`，不改账本；没有有效成绩返回 `unavailable`，请求失败返回 `network`，均不改账本。该命令可能覆盖此前保存的非免测分数，GUI 仍保护当前页面会话中已手改的体测输入。

`zongce --refresh-curriculum` 按 GUI 的缓存优先口径补取综测学年加权所需的本专业实践环节，用于排除不计入加权的课程。它不刷新教务成绩、不取理论课程表；已有手填加权值时不会补取。未指定该选项时只用本地缓存。`zongce` 返回计入的德育及智育竞赛材料 ID；完整账本、材料类别和附件由 `materials` 读取或维护。

AI 配置档的 `--stdin` 只接受管道或重定向的一行 UTF-8 JSON；不要把密钥写进命令行。新建时默认采用 GUI 的首个供应商预设，也可传 `presetId`（如 `ollama` 或 `custom`；自定义需给 `baseUrl`）。编辑是局部更新，未传字段保持原值；显式传空 `apiKey` 清除已保存的密钥时须加 `--force`。删除须加 `--force`，删除当前配置后按 GUI 规则回落到第一套。三个写操作都不用网络，不接受 `--cached` / `--no-refresh`。

`ai profile PROFILE_ID --show-sensitive [--cached]` 离线读取单个已保存配置档的编辑字段。JSON 的 `endpoint` 保留 HTTP(S) 地址的路径，省略 URL 用户信息、查询参数和片段。`extraSystemPrompt` 保留存档中的换行和空白。输出排除已配置的 API Key，`--human` 只显示摘要。

- `ai models` 与 GUI 一样把实时模型放在前面、供应商预设补在后面并去重。`connected` 为 `true`（请求成功）、`false`（请求失败，回落预设）或 `null`（离线或缺地址/密钥，未发请求）。
- `ai test` 只请求该配置档的模型列表，不发送对话；连接成功即返回 `connected: true`，即使模型列表为空。缺配置返回 `unavailable`，连接失败返回 `network_failed`，离线参数返回 `cache_miss`。

窗口与托盘偏好使用 GUI 原有的本地存储。`settings show` 的 `windowBar` 包含风格、交换开关、推导出的三键实际位置和关闭行为；`settings set` 支持 `window_buttons_style windows|mac`、`window_swap_sides true|false`、`window_close_to_tray true|false`。Windows GUI 运行时可委托给 GUI 内核，见 §55.4 的运行中设置例外；GUI 未运行时只落盘，启动时加载。

主页外观与 GUI 共用原有存储及读取口径。`settings show --json` 保留 `homeLayout`，并在 `homeAppearance` 下返回侧栏位置、窄窗自动收起、区域卡片形态、间距、圆角、各自的阴影与毛玻璃开关，以及两块共用的毛玻璃强度。通过 `settings set` 写入，完整键名和值域见 `settings --help`。例如 `settings set home_card_style both`。设置可在 GUI 下次加载偏好时读回；不要求 GUI 同时运行。

### 首页宫格聚合布局

布局沿用 GUI 的独立本地 Hive box/key，不参与云同步。

- `settings home-grid show [--cols 1..6]` 返回 `savedLayout`（无自定义存档时为 `null`）和服务目录；仅指定列数时才返回 `displayLayout`，按 GUI 的 `forDisplay → reconcile → fitTo` 计算。
- `settings home-grid apply --stdin` 严格校验一行 v1 JSON。允许省略当前服务，但拒绝未知标题；非法输入不会覆盖存档。
- `settings home-grid reset --force` 删除自定义布局。离线模式拒绝写入；GUI 重新加载或重启后读取变更。


`reconcile` 会剔除当前 GUI 服务目录中已删除的旧入口，再把当前目录缺失的服务补到空位；这与导入校验不同，导入只接受当前已知标题。窄列预览按阅读序填充空位，因此未自定义位置的服务可能排在原有聚合卡前面。

校区地图风格复用 GUI 的 campusMapPrefs Hive box 与 style key。settings show 返回 campusMapStyle（light / dark；null 表示跟随主题）；settings set campus_map_style light|dark|follow-theme 可修改或清除该偏好。存储标识位于纯 Dart 模块，供 GUI store 与内核共同使用。

应用背景复用 GUI 原有的存储和默认值。`settings set background_app_image PATH` / `background_splash_image PATH` 只保存指向已存在文件的绝对路径，不复制或删除原文件；设为 `none` 清除引用。遮罩键 `background_overlay_alpha` 接受 0.65–1.0 或 `default`（浅色 0.85、深色 0.88）；`background_blur` 接受 0–30 的整数。`settings show` 和 AI 的设置摘要均不返回图片路径，只有显式的 `settings background` 会返回；历史开屏图仍可维护，但启动直接进主页，不使用该图。

`settings ims-session` 默认执行 `status`，支持 `--cached`，返回 `account`、`hasSession`、`phase`、`issuedAt`。`hasSession` 只表示本地有票，不代表服务器已验证；重启后 `issuedAt` 可以为空。`refresh` 不支持离线参数，和设置页共用先探活、按需换票的流程，额外返回 `probe`（`alive` / `expired` / `noSession` / `unknown`）及 `renewed`。续期失败时 `error.details.probe` 保留探活结论；不输出凭据、回跳地址或远端原始错误。`--account` 仅选定操作对象，不切换当前账号。

`grades` 默认查入学以来的有效成绩，主修、辅修和微专全选。指定学年用起始年份，例如 `grades --term semester --academic-year 2025 --semester 2 --programs minor --raw`。学年、学期、修读类型、原始/有效成绩和不及格筛选共用 GUI 的教务查询与缓存键。离线时只要显式传入学年、具体学期、修读类型、`--raw` 或 `--only-failed`，必须精确命中，否则返回 `cache_miss`；只传 `--term` 或使用默认参数仍保留历史兼容回退。JSON 的 `meta` 筛选值表示请求；离线的 `cacheExactMatch` 与 `cacheKey` 标注实际命中，回退结果不代表请求范围。

`grades --sort contribution:desc` 等排序与界面共用 `GradesReport`；不传排序时保持教务顺序，同值保持原顺序，按贡献排序时实践课恒在最后。`data.overview` 是成绩页的课程数、总学分、课程加权与 GPA；实践课仍在明细里，其 `contribution` 为 `null`。`meta.practiceExclusions` 标注使用本专业培养方案（`curriculum`）还是历史名单（`fallback`），离线不会为补培养方案而联网。`data.summary` 保留旧 CLI 算法供已有脚本使用，不能视为成绩页总览；行级 `failed` 使用统一的挂科判据。

`data.recommendation` 是按成绩页原成绩计算的推免加权与主干/非主干明细；没有课程地位表或没有可计入课程时为 `null`。行级 `courseImportance` 为 `core`、`general`、`unknown` 或 `null`（未匹配到培养方案条目）。`grades --cached --retake-json '{"DEMO-CORE":95}'` 按课程代码设置本次模拟分数，离线要求精确命中，未知课程代码返回 `usage`。模拟值仅反映在 `simulatedScore`、课程加权、GPA、贡献值和对应排序中，不写回、不改变教务原成绩、绩点、挂科口径或推免加权。省略该参数即按原成绩计算。

`grades` 联网刷新发现新增或撤回课程时，`changeNotice` 与 GUI 共用标题和摘要，`--human` 也显示提示。`changes.new` 和 `changes.removed` 仍提供原始名单。首次查询、成绩无变动和离线读缓存时，`changeNotice` 为 `null`。

选课命令读取教务「本学期选课结果」「入学以来正选结果」「被取消课程」及 GUI 已使用的轮次、额度、筛选项查询；JSON 业务数据仅输出解析后的学期、学分统计与课程字段，
取消课程含原因，不输出原始 HTML、表格格子、内部备注、学号或轮次内部标识。

`session` 的 `window.label`、`window.dailyLabel` 和 `scopeLabel` 对应 GUI 选课状态卡；无有效轮次时返回 `ok:false` 和 `unavailableReason:session_not_available`，不透传教务诊断。GUI 与 `session`、`scopes`、`optional` 共用同一份轮次范围配对规则：缺名回退到同位置的范围码；没有轮次范围时，范围选择回退到教务下拉。
`quota` 保留教务原字段，另返回和 GUI 共用的 `creditSummary`；`requiredCredits` 是应修学分，不是选课上限。`progress` 为 0–1 的比例，没有有效分母时为 `null`。`display` 和 `--human` 使用 GUI 同源的已选学分、门数、应修学分及费用文案。GUI 不显示额度摘要时 `creditSummary` 与 `display` 均为 `null`；明确的零学分仍显示为「已选 0 学分」。

历史结果优先使用选课轮次提供的学号，否则只回退到能确认归属的本人学籍缓存，取不到则返回 `unavailable`。
`timetable` 与 `expansion` 支持 `--channel plan|cross-grade`，返回 `total`（教务总数，可能为空）、当前返回 `count` 和结构化 `rows`；缺有效轮次或本人学号时返回 `unavailable`。两端共用允许显示的字段；CLI 保留原有数字字段，另在 `rows[].displayValues` 返回非空的学分、已选/可选/限选人数原文（例如「2（待审核）」）；无法转换的数字为 `null`，不猜数值，也不输出整行原始表格。
选课结果的 `remainingCredits` 复用 GUI 的剩余可选学分算法。除 `credit-gap` 外，选课子命令使用 `--cached` 会返回 `cache_miss`。
`sjxufe course-selection drop-preview --item-code CODE --course-name NAME` 与 GUI 退选确认弹窗共用只读核对：从最新结果唯一匹配退选码和课程名，返回课程详情、学期及 `writeAttempted:false`。`--human` 同样显示逐门核对文案「我已核对：要退选的是《课程名》」。预览不检查当前退选窗口，不接受 `--force`，也不等于获准退选。结果缺失或不完整返回 `network_failed`；目标找不到、重码或名称不符返回 `unavailable`。
`sjxufe course-selection drop --item-code CODE --course-name NAME --term LABEL --force` 可退选；确认参数取自 `result` 或 `drop-preview`。GUI 和 CLI 共用退选用例：写前重新读取结果，核对课程码唯一、课程名、学期和当前退选窗口；核对失败不发写请求。请求只发一次，即使回执丢失也会重新读取同学期结果对账。若无法验证或发现非目标课程被退，返回 `outcome_unknown`；发现非目标课程被退时附带 `verdict`、`droppedNames` 和 `extraDroppedNames`。
`sjxufe course-selection submit-preview --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false` 只读核对拟选课程、教学班、学期及当前窗口，返回 `course`、`section`、`options` 和 `writeAttempted:false`。接受与 `submit` 相同的范围和布尔选项，但不接受 `--force`，不调用教务预检或提交接口。预览不是提交许可，正式命令仍重新读取并核验。
`sjxufe course-selection submit --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false --force` 可提交选课；命令要求显式给教材选项和确认，其他布尔选项也须明确为 `true|false`。GUI 与 CLI 共用 `CourseSelectionApplication.submitChecked`：刷新并核对学期/轮次、课程与教学班，读取提交前结果并执行教务预检；任一核验失败都不发写请求。提交仅发送一次，再刷新结果并按课程代码及教学班精确对账；无法确认时返回 `outcome_unknown`，先用同账号运行 `course-selection result` 核对，不要直接重试。扩容审核列表可读，但申请仍须在教务网页操作。

- `competition` 读取本人申请、全校公示（可按学号/姓名/班级筛选）及比赛目录；`publicity-detail ID --type individual|team` 返回公示详情字段和附件地址。`application-detail ID` 和 `application-award ID` 先在本人申请列表的指定页唯一确认记录（沿用 `--page`、`--year`、`--name`），再按实际个人/团队类型读取详情或加分明细；未确认则返回 `unavailable`。`awards GAME_ID` 用比赛目录返回的 ID 查询可选奖项及分值。共用 GUI 的 `CompetitionRepository` 与 SSP 会话；无离线数据。
- `competition members` 至少需要 `--name` 或 `--student-id`，也可同时指定；`memberId` 是平台的内部成员 ID，`studentId` 才是学号。
- `competition apply` 接受 UTF-8 JSON（至多 64 KiB）：`gameId` 为比赛目录的整数 ID，`year`、`gameName` 为目录中的原样文本，`award` 为 `competition awards GAME_ID` 返回的奖项名称，`type` 为 `individual` 或 `team`；可用 `page` 指定比赛目录页（默认 1）。`attachments` 是 1–10 个 JPG/JPEG/PNG 图片路径（单张至多 3 MiB，相对路径从命令当前目录解析）。团队还须提供按排名排序的学号字符串数组 `memberStudentIds`，包含申请人本人；个人申请不填成员。
- 提交示例：`sjxufe competition apply --values application.json --force --json`。共用 GUI 的检查和写入用例：确认比赛、奖项和申请人身份后才上传、提交；只在本人申请列表唯一出现新增记录且其申报奖项匹配时返回 `submitted: true`。读回不逐一核验附件或成员。若返回 `outcome_unknown`，先查询本人申请，勿直接重试。
- `competition delete` 的 ID、年份、完整比赛名来自 `competition applications`；须加 `--force`，不接受 `--page`。GUI 与 CLI 共用删除用例，写前读取完整筛选列表核对目标（最多 20 页）；目标无法确认时不写。只发一次删除请求，刷新后只有记录 ID 集合恰好少了目标才返回 `deleted: true`。若收到 `outcome_unknown`，先用同账号查询本人申请，不要直接重试。
- `competition-award` 报告读取 `AppKernel.cachedCompetitionAward()`：GUI 与 CLI 共用同一份本地记录、材料桥接、规则解析和金额测算。日期范围必须同时给 `--from` / `--to` 且为有效 `YYYY-MM-DD`；默认按个人到手金额（团队奖金除以人数），`--team-total` 改为团队总额。结果包含标准/目录、记录及逐条计入情况、系数、未链接材料、忽略材料 ID、`missing` 与 `warnings`。随包奖励办法或目录缺失时仍返回已有报告，使用 `calculationReady` / `catalogAvailable` 与 `missing` 表明缺口，不把缺失数据伪装成零记录；命令不联网，`--cached` 可显式确认离线读取。
- `aa` 默认读取 GUI 同一账号的账本和结算结果；`members` / `expenses` 提供共享规则的本地增删改，`--cached` 仅可用于读取。`members self` 从本地账号/学籍缓存读取本人信息；`import-roommates` 与 `backfill` 复用 GUI 的成员目录用例，联网读取数据中心舍友/同班名单，`--cached` 下拒绝执行。成员姓名、开销金额、垫付人及参与人按 GUI 领域规则校验；已垫付开销的成员不能删除，删除参与成员会从相关开销移除并重新结算。未保存的账号不回退到其他账本。成员表单交互仍由 GUI 提供。
- `recommendation` 默认离线（也可显式传 `--cached`）；从已保存账号的成绩、培养方案缓存和加分账本读取，规则取随包资料。GUI 和 CLI 共用材料匹配、计分、报告可用性与挂科判定；依赖缺失时返回已有分项，用 `missing` 和 `null` 标明算不出的值。CLI 可读取挂科快照并区分“缓存确认无挂科”和“无可用缓存”；报告只输出附件数量，材料库有独立的附件管理命令。
- `recommendation catalog 专利 --category patent --cached` 只读随包规则，不读取账号账本。把匹配项的 `draft` 保存为 UTF-8 JSON，再运行 `sjxufe recommendation record add --values draft.json`。若该项列出多个档次，要先在草稿中填入一个有效的 `tierLabel`；只有一个档次时已自动预填。`ready: true` 且 `options: []` 表示目录有效但没有匹配项，`ready: false` 则表示目录不可用。
- 两个报告的 `record add/edit` 从 `--values FILE` 读取 UTF-8 JSON 对象。`edit` 完整替换一条手填记录：省略的可选字段恢复默认值，不保留旧值。`remove ID` 重复执行返回 `changed: false`。自动带入的材料记录不接受这些命令修改，须通过 `materials` 编辑原材料。
- 两个报告的“查看原文”可用 `rules read ID`，其中 ID 来自推免 `ruleDocument.id`，或竞赛奖励 `standard.document.id`、`catalog[].sourceDocId`；该操作读取与 GUI 阅读器相同的随包文档，不涉及门户。
  - 推免：必填 `optionId`（见报告规则目录）；可选 `tierLabel`、`rank`、`isTeam`、`teamSize`、`awardDate`、`note`。
  - 竞赛奖励：必填 `competitionName`、`klass`、`tierLabel`、`scope`；可选 `date`、`hasSpecialTier`、`adjustment`、`isTeam`、`teamSize`、`edition`、`note`。类别、范围和调整项用枚举 ID；日期字段都使用有效的 `YYYY-MM-DD`。
- 两个报告的 `material exclude/restore` 都只改当前账号、当前功能的忽略名单。用报告里的 `materialId`；忽略要求本账号有该材料，恢复允许清除原材料已删除的条目。返回 `materialId`、`excluded`、`changed`，重复操作不会重复写入。
- `competition-award catalog` 与 GUI 共用目录搜索与预填。把结果条目的 `draft` 写成 UTF-8 JSON，可直接传给 `record preview` 或 `record add`；目录原文用 `rules read SOURCE_DOC_ID --cached` 读取。预览只算当前草稿，不应用统计日期、已登记记录或经验系数；奖励办法缺失时返回 `ready: false`、`outcome: null`（Ⅳ类不奖励学生，仍是有效的零金额结果）。
- `competition-award coefficient set/remove` 共用 GUI 的赛事名称归一、系数校验与本地账本。输入支持 `0.6`、`60%`、`6折`；赛事名包含空格时请加引号。返回 `name`、`factor`（删除后为 `null`）、`changed`。材料和系数修改均不联网；写入失败返回 `unavailable`，不报成功。
- 竞赛奖励 `--range` 与手选日期互斥，支持 `current-term`（本学期，优先用随包校历）、`current-year`（本学年）、`recent-year`（近 365 天）、`all`（全部）。GUI 与 CLI 共用日期算法和离线快照。
- `tice` 以已保存账号和教务学籍归属确认本人学号，不接受任意学号，成绩响应也需匹配本人；
  没有可确认的学籍时先对同一账号运行 `sjxufe student --refresh`。`tice overall` 与 GUI
  共用四个测试学年的选择、分项权重归一、官方成绩/折算/估分覆盖及毕业总评算法，并读取 GUI
  保存的本人估分。`tice --year YYYY` 保留原来的 `years` 实测字段，另在 `yearReport` 返回
  指定学年同口径总分、七项有效成绩与对应实测值。实测无离线缓存；未来测试学年仅读取本地估分。
  用 `tice estimate list --cached` 离线查看估分，`put` 可用原始成绩或单项分数换算并保存，
  `remove` 删除一个项目、`remove-year` 删除整学年估分。评分表与原文不需要登录或联网。

`ai chat --live` 已发送正文片段时，取消、请求失败或达到工具轮次上限会用 `ai.reset` 清空仍显示的预览。收到终态错误后应丢弃临时正文，超时也按这个规则处理。取消或模型请求失败前已经结束的工具调用可从 `error.details.toolTraces` 读取，每条包含 `tool`、`label` 和 `ok`，无需开启 `--live-tools`。

学习通课程概览返回 `workScanStatus`、`workEmptyMessage`、`noticeSummary` 与 `noticeEmptyMessage`，可区分已确认空列表和取数失败。学习记录的 `hasData` 与 `emptyMessage` 区分已读取的统计卡与解析空态，卡片内的零值原样保留。作业题页的 `questionStatus` 取 `blocked`、`no_parseable_questions` 或 `available`，暂存与提交资格仍以 `submission` 为准。

`materials delete-preview` 的附件计数包含当前数据目录中其他材料账本的引用，也包括移除账号后保留的账本。`unverifiedAttachmentCount` 表示因账本忙、数据损坏或附件目录位于数据目录之外而暂时保留的附件。预览只读，确认删除和移除附件时会重新核对引用。

#### 操作入口与字段的验收记录

| GUI 入口 | CLI 对应字段或动作 | 已验证的行为 |
|---|---|---|
| 宿舍电费 · 绑房或扣款受理后重试充值记录 | `electricity bind` 或 `campus-card --with-room-reading` 的 `query.recordsRetry` | 合成回执验证重试只读记录，房间变化时停止。余额读取失败时，已受理的扣款仍保留回执和可用的记录重试。 |
| 入馆教育 · 章节地图中的线索 | `library-edu chapter` 的 `nodes[].openArgv`、`openRequiresForce` 和 `openRequiresSameAccount` | 合成章节验证 GUI 隐藏线索时省略动作参数。查看地图不记为已读，打开线索须另行确认。 |
| 图书馆云同步 · 设置卡上的操作 | `library-sync local-status --cached` 的 `actionCommands` 和人读提示 | 合成账号验证按 GUI 当前账号给出入口，改变本次本地比对账号不会改变入口归属。云端状态或恢复预览失败时提示读取本机概况。隔离 Windows 独立 CLI 验证访客初始状态不提供云端动作。 |
| 我的 · 已保存账号登录按钮 | `accounts list --cached --human` 的「登录后切换」 | 两个合成账号验证动作只提示给非当前账号，`--account` 不改变持久化选择。 |
| 校园网 · 余额卡上的充值按钮 | `net-fee --cached` 的 `rechargeAction`，可用时链接 `net-fee recharge-options --cached` | 同源判据在有网费账号时才提供入口，核对了空账号、只含空白的账号及有效账号。读取选项不创建订单。 |
| 选课 · 学分缺口明细 | `credit-gap` 和带 `--with-credit-gap` 的报表共用 `detailText`、`detailStatusText` | 合成报告验证未识别要求不会被显示为已修零学分，同时在修且挂过科的必修课保留两种状态。 |
| 蛟湖阅读 · 进度下方的学分说明 | `read-credit progress` 的 `rulesShortcut`，指向 `read-credit rules --cached` | 空进度夹具仍提供入口。规则命令已用隔离 Windows 独立 CLI 离线运行。 |
| Windows · 托盘右键菜单 | `settings window status` 的 `trayArgv` 和人读命令 | 合成 Windows 宿主按菜单顺序返回可用动作，过滤禁用项和未知项。读取后另行执行显示、隐藏或带 `--force` 的退出。仍需实际 Windows 窗口验收。 |
| AI 助手 · 配置编辑器的供应商预设 | `ai presets --cached --human` 的接口地址、默认模型及配置说明 | 隔离 Windows 独立 CLI 核对内置预设文本。此次不调用供应商。 |
| 培养方案 · 理论课、实践环节及开课学期 | `curriculum` / `practice-curriculum` 的 `browse.emptyState`，以及按学期分组时的 `termsNotice` | 区分源表无条目、筛选无命中、学期读取失败和成功读取但整列未排定。合成浏览结果和本机侧表核对；真实教务回包仍待验收。 |
| 数据中心 · 子页指标和明细 | `data-center page PAGE_KEY --human` | 合成页区分空模块、读取失败和敏感项过滤后的无可输出字段。明细保留同名列，每模块最多显示 50 条可读明细，余量单列。沿用 JSON 的敏感字段判据。 |
| 设置 · 游客查看预警及学习通推送偏好 | `settings alerts-status`、`settings notice-push-status` | 未选账号时返回设备级开关和频率，最近记录为 `null`，不读取账本。显式未知账号仍为 `not_logged_in`。桌面预警执行仍要求账号。 |
| 课表 · 学期课表为空 | `schedule` 的 `emptyMessage` 及人读提示 | 合成数据区分开学前尚未发布与开学后无课表。已有学期课表而所选周无课时，不返回学期空态。 |
| 请假 · 草稿日期范围 | `leave draft save --values FILE` | 合成草稿验证同日和正序日期可以存读。倒序日期返回 `usage`，保留原草稿。 |
| 学习通 · 缓存通知列表及课程概览 | `chaoxing notices --cached`、`chaoxing detail COURSE_KEY --section overview --cached` 的 `notices[].detailArgv` | 合成快照验证命令可离线打开正文。即使筛选后只剩一条，整份快照内重号的通知也不提供跳转。 |
| 综测 · 志愿时长档位 | `zongce` 的 `volunteerTiers` | 按 GUI 从低到高列出时长门槛与分值，复用计分函数的边界。合成账本验证部分达成、明确为零、接近门槛和时长未知。 |
| 成绩单 · 申请类型 | `transcript types` 的 `defaultCourseId` | 按教务返回顺序暴露 GUI 下拉框的默认选项；空列表时为 `null`。 |
| 请假与材料 · 表单扫描 | `fill-form inspect` / `preview` 的 `fieldCount`、`suggestedFieldCount` 和 `listTable.columns` | 合成 DOCX 验证自动建议数、人工清空建议及导出使用的 TSV 表头和列类型，预览不写文件。 |
| 空闲教室 · 默认楼查询失败 | `free-classroom --use-defaults` | 合成响应验证默认楼清单失败时与 GUI 一样退回全校区范围继续查报表；显式空楼筛选不再请求楼目录。 |
| 选课 · 可选课程检索 | 默认范围及未筛年级专业时的下拉项 | 合成响应验证范围或年级专业候选读取失败时保留 GUI 可执行的默认检索；显式依赖失败下拉的筛选仍返回错误。 |
| 竞赛奖励 · 目录筛选 | `competition-award catalog` 的 `matchCount`、`emptyState`、`klassLabel` 和 `klassDescription` | 合成目录验证匹配行的 GUI 分类说明、无匹配空态与目录不可用状态分开。 |
| 设置 · 首页外观 | `settings show --human` 的首页布局、侧栏位置和区域卡片文案 | 合成存档验证中文标签与 GUI 一致，JSON 中原枚举 ID 不变。 |
| 蛟湖阅读 · 总览会话操作 | `cxstar overview` 人读输出 | 输出与同一结构化 `sessionPanel` 对应的续期、令牌设置与可用清除入口；JSON 继续返回动作字段。 |
| 校区地图 · 校区切换、点楼、图层及地址复制 | `campus list`、`campus-map list` / `building-at` / `vector` / `official` / `style` | 审计核对原生页与命令入口。矢量结果提供建筑、道路、水体、绿地、运动场和标注。当前原生页没有名称搜索、楼层及房间入口。 |

独立 CLI 验收还覆盖了智慧江财和学习通的离线命令帮助，以及用独立进程保存并读回主题后，地图风格跟随所存主题。已登录门户入口、校方业务字段及真实权限继续按上文的逐项验收表核对。

## 55.3 输出契约（**agent 优先**）

课程资料列表中的 `openArgv` 打开可唯一定位的子目录，非根目录的 `parentArgv` 返回上一级。两者都保留课程和 `--live` 选择，沿用同一账号和数据目录，并在另行运行时读取目录。相同标识的重复行仍在列表中，省略歧义 `entryKey` 和 `openArgv`。

课程进度保留平台返回的章节和小节。只有能唯一定位并打开的小节才提供课件 `entryKey`。多个小节共用同一标识时，JSON 的 `entryKey` 为 `null`，文字版省略该入口。`chaoxing slides` 会重新按当前页数据校验先前取得的键。

`chaoxing today --cached` 的签到、通知和作业预览行在能唯一定位时附带 `detailArgv`。按数组原样传递参数，沿用同一账号和数据目录；如需补 `--account` 或 `--data-dir`，放在数组之前。签到按教学班区分，签到和通知详情命令均带 `--cached`。作业详情命令需另行执行并联网读取。运行「今天」仍只读本地快照。

`chaoxing notice ID --cached` 返回附件的 `workKey`，无附件时另提供 `relatedWorkKeys` 和 `relatedWorks`。作业卡优先按课程、教学班及平台作业 ID 匹配。旧缓存缺少作业 ID 时，优先使用规范化后的完整标题，再尝试唯一的包含匹配。考试卡保留原类型，不推断为作业。能唯一定位到同一账号缓存中的课程和作业时，对应附件或作业条目附带 `workArgv`。该参数数组可另行运行 `chaoxing work` 在线读取详情，读取通知本身不会请求作业详情或提交答案。

stdout **只放结果**；诊断一律进 stderr（`--verbose` 才出）。

成功：

```json
{"ok": true, "command": "grades", "version": "0.1.0",
 "data": { … }, "meta": {"account": "2202500001", "dataDir": "…", "durationMs": 812, "source": "network"}}
```

失败：

```json
{"ok": false, "command": "grades", "version": "0.1.0",
 "error": {"code": "auth_failed", "message": "…", "hint": "…", "details": {…}}}
```

**错误码表（稳定契约，改语义 = 破坏 agent）**：

| `error.code` | 退出码 | 含义 | agent 该怎么办 |
|---|---|---|---|
| `internal` | 1 | 未预期异常 | 加 `--verbose` 看堆栈 |
| `usage` | 2 | 参数/用法错 | 读 `hint` 改参数 |
| `not_logged_in` | 3 | 没账号/没登录态 | `sjxufe login --user <学号>` |
| `auth_failed` | 4 | 登录态失效 / 密码错 / 需 MFA | `sjxufe login`，**别重试同一条** |
| `network_failed` | 4 | 网络/超时/远端解析失败 | 可重试；或 `--cached` 看缓存 |
| `cache_miss` | 5 | `--cached` 但本地没有 | 去掉 `--cached` 联网取一次 |
| `unavailable` | 6 | 该功能/数据源在本机不可用 | 换条路 |
| `outcome_unknown` | 7 | 远端写请求可能已生效，未收到明确结果 | 先查对应记录；**不要自动重试** |

**默认输出形态**：stdout 是**终端** → 人读文本；被**管道/重定向**（agent 抓输出）→ JSON。
`--json` / `--human` 永远优先。

`--cached`（同义 `--no-refresh`）是严格离线：支持离线的命令只读本地资料，缺失返回
`cache_miss` 或该命令明确约定的部分结果；只支持网络的命令在打开内核前返回
`cache_miss`。收藏、校区等写子命令拒绝离线读取标记。兼容的 `calendar --no-fetch`
只读随包快照。

数据层异常的分类规则（`cli_app.dart` 的 `classifyCliError`）是**按消息关键字**做的
（仓库层把失败包成 `Failure`，层层包完只剩中文消息）：`凭证已失效` / `TGC` / `MFA`
→ `auth_failed`；`SocketException` / `DioException` / `超时` → `network_failed`。
新增关键字请同时改这里与本表。

## 55.4 数据目录与登录态：**默认与 GUI 共用**

- 目录 = `--data-dir` > `DATA_DIR` 构建参数 > 仓库根 `app_data/`（解析逻辑 =
  `core/storage/data_dir.dart`，与 GUI 的 `HiveInitializer` 同一个函数）；
- 账号 = `--account` > 本地「当前账号」（`account` box）；
- 登录态 = 同一份 `auth`（TGC / 缓存凭据）、`imsAuth`（JSESSIONID）、`account` box。
  **CLI 登录一次，GUI 直接免登录**，反过来也一样；
- 本地账号头像也共用：`avatar show --cached` 看有无头像，`avatar export --output PATH`
  显式导出且不覆盖，`avatar set --file PATH` 更换，`avatar clear --force` 移除。
  文件位于共享数据目录的 `avatars/`，输出不带头像路径或图片内容。
  升级后由新版 GUI 启动时复制旧版账号仍引用的头像，CLI 不猜旧路径。
  这与学籍证件照不同，后者不由 `avatar` 或 `student` 输出；
- `student --full` 包含教务学籍中的录取专业和培养对象；入学号、学籍卡编号、入党团时间及
  生源与招生分类须另加 `--show-sensitive --force`，不会进入 AI 工具结果。
- GUI 和 CLI 共用的学籍仓库拒绝读取明确属于其他账号的缓存，也不将归属不符的教务响应写入缓存。
  没有账号标记的旧记录可按原口径读取普通信息；显式输出敏感字段前必须核对学籍用户号，
  核对失败返回 `unavailable`，不输出记录。证件照片相关两行在 GUI 中是文本字段，并非可下载的图片附件。
- `student --with-data-center` 复用 GUI「我的」页的合并规则，学籍优先，不覆盖既有输出。
  `dataCenter.fields` 按字段名返回 `value`、`local`、`remote`、`source`、`state`；未取得或未核实的来源列在
  `unavailableSources`（`basicInfo` 或 `myFields`），不影响其他已取数据。基本信息表单必须返回匹配账号的一卡通号。
  默认省略敏感补充字段；双确认后，只有学工表的一卡通号匹配才输出银行账号，只有个人首页的一卡通号匹配才输出班主任电话。个人首页未返回卡号时仍可显示班主任姓名等非敏感行。照片内容和路径始终省略。AI 工具不请求该视图。
- ⚠ **共用数据目录不等于跨进程同步**：GUI 与 CLI 各有内核实例，不能把 Hive 当作
  跨进程协调机制。需要两边使用同一份实际账号数据时，建议先退出 GUI，再运行 CLI；
  `capabilities --json` 不打开内核，不受数据目录占用影响。
  **Windows 的运行中设置例外**：同一 Windows 用户、同一数据目录下，
  `settings set` 可将 `theme_mode`、`theme_accent`、`window_buttons_style`、
  `window_swap_sides`、`window_close_to_tray`、`bottom_nav_items`、
  `bottom_nav_left`、`bottom_nav_right` 交给运行中的 GUI 内核。GUI 仍是 Hive 唯一
  写入者，主题、标题栏和底部导航配置从同一份偏好更新；底栏是否显示仍由 GUI 决定。
  关闭行为另须 Windows runner 确认（关闭收托盘时，runner 返回 `false` 即匹配）。
  主页布局、侧栏位置和自动收起、区域卡片样式/间距/圆角、各自的阴影和毛玻璃、共用模糊强度也支持运行中设置。
  背景遮罩与模糊可用 `settings set background_overlay_alpha` / `settings set background_blur` 在线更新；不通过该通道传递图片路径。
  `settings reset KEY` 也可委托同一宿主恢复背景遮罩/模糊、主页卡片间距/圆角/模糊强度这五项；其余设置不可重置，不接受 `--cached`。
  课表的周六、周日与表格线显示，以及校历的角标风格、军训与培养层次过滤，也可通过同一宿主实时修改；不触发校园数据刷新。
  首页作业卡的倒计时天数阈值及阈值前后的显示格式也支持运行中修改；不改变任何作业记录或截止时间。
  校区地图风格可用 `settings set campus_map_style light|dark|follow-theme` 在线更新；跟随主题时设置摘要的 `campusMapStyle` 为 null。
  课前提醒开关与提前分钟数也可用 `settings set class_reminder_enabled true|false` 和 `settings set class_reminder_lead_minutes MINUTES` 在线更新；GUI 与 CLI 共用该偏好。
  `settings set my_campus CAMPUS_ID|none` 也可在线设置或清除「我的校区」；保存校区时来源为 `manual`，清除时校区与来源均为 null。
  委托成功时 `meta.desktopHost: true`；GUI 未运行时沿用 CLI 直写路径。
  委托后无有效回执或未获原生确认返回 `unavailable`，不会自动直写。此时偏好可能已保存；
  `settings show` 只能核对保存值，不能证明关闭行为已在原生侧应用。
  `settings show` 遇到数据被占用时可通过同一通道读内核的设置摘要（包括 `--cached`），
  不联网、不返回密钥或背景路径。通道不接受任意命令或其他偏好写入。
  `settings alerts-test-send` 和 `settings notice-push-test-send` 通过同一通道分别调用 Windows 设置页的预警与学习通测试通知；只发送固定文案，不登录、不读写账本或开关。
  `settings alerts-check-send` 则委托运行中的 Windows GUI 为当前账号执行「立即检查一次」，与 GUI 按钮共用运行时、账本及去重规则，不接受 `--account` 或 `--cached`；遇到认证更新可能需要在 GUI 完成 MFA。回执区分候选、尝试、Windows 接受和最终写账，不包含账号、通知内容或是否显示的推断。请求五秒内未认领即过期；认领后等待回执最多至发出后 65 秒，且不阻塞设置请求。已发出但未确认时返回 `outcome_unknown`（退出码 7），检查可能仍在运行，不自动重试。
  `settings notice-push-check-send` 同样委托 Windows GUI，以当前账号并按学习通推送开关执行正式检查。首轮只播种，之后与定时轮询共用去重账本；候选数是新通知条数，尝试和接受数是托盘调用次数（超出上限的通知合成一次调用）。等待取数或投递期间如有切换账号，停止后续投递和新写账。回执与超时约定同上；无 GUI 不回退成独立发送。
  `accepted: true, deliveryConfirmed: false` 表示托盘接受了请求，不保证显示。无匹配宿主、拒绝或失去确认均返回 `unavailable`（退出码 6）；不自动重试。
  Windows 桌面宿主用扩展长度路径监听请求目录；数据目录作用域、所有者锁、认领及超时规则不变。
  2026-12-08 用空数据目录和正常 GUI 入口复测：短、长两种本机应用数据路径均可查询窗口和显式退出（进程退出码 0）；
  两类测试通知均获 Windows 接受，未确认实际显示；两类正式检查均返回 `noAccount`，未尝试投递或写账。
  `settings window history` 查询运行中 Windows 窗口的应用路由历史：`entries` 返回标题、节点 ID、父节点 ID、是否可恢复及是否在当前祖先链上；`currentId`、`appForwardId` 分别标记当前节点和应用前进分支，`backTarget` / `forwardTarget` 为 `app`、`webview` 或 null。应用和 WebView 各保留原有历史，不返回 WebView 地址或标题。
  `--human` 用 `*` 标出当前位置，用 `← #序号` 指向父节点，另标出当前路径、不可恢复的节点以及应用前进目标。网页优先时只提示前进到内嵌网页。序号只供阅读，`go` 仍使用方括号内的节点 ID。
  `settings window history back|forward` 与标题栏共用 WebView 优先、应用历史兜底的导航；`settings window history go ID` 选中应用历史节点，ID 仅在该次运行的历史中有效，不可用的目标返回 `navigation_unavailable`。导航回执只确认已请求（`executionConfirmed: false`），不证明页面已切换；未确认时返回 `outcome_unknown`，不自动重试。不落盘，不接受 `--cached`。
  `settings window history` 的 `pages` 列出 GUI 跳转注册表中显式开放的独立页面（稳定 ID 与标题），不依赖是否访问过。`settings window history open PAGE_ID` 复用同一 GUI 跳转并记入标题栏历史，只接受已开放的 ID，不接收 URL、路径或页面参数。成功回执带 `pageId`，仍不确认页面已完成转场。
  `settings window history open-service SERVICE_ID` 接受首页服务的精确 `serviceId`（例如 `ai page 成绩` 或 `pageHints` 返回的 `grade`），按 GUI 同源目录转换为桌面 `pageId`（`grades`）。必须由用户另行调用，AI 工具本身不会发起导航。智慧江财未开放桌面直达；其他页面仍须由运行中的 Windows GUI 接受，成功时返回两个 ID，`executionConfirmed` 仍为 `false`。
  `pages` 同时发现完整设置（`settings`）与单节设置：如 `settings window history open settingsSchedule` 只打开课表设置，与课表页齿轮共用设置页。分节页面 ID 为 `settings` 加首字母大写的分节 ID（见 `settings sections`）；直达不改变偏好，也不代表 Windows 支持该节的其他平台操作。
  `settings sections [SECTION_ID] --cached` 在每个分节的 `desktopOpen` 中列出 GUI 注册时使用的 `pageId`、可直接传给 CLI 的 `argv` 和 `requiresRunningWindowsGui: true`。`--human` 同时显示完整命令。查目录不会打开页面，实际可用页面由运行中的 GUI 返回的 `pages` 决定。
  2026-12-08 从 `59dbd5f8` 独立构建 Windows 调试入口，以空账号数据实测：CLI 可发现并依次打开 `settingsSchedule`、`settingsCalendar`；Flutter 当前路由转场结束后各只挂载指定一节，标题栏历史与目录标题一致。未注册的分节 ID 被拒绝，历史不变；显式退出后进程退出码为 0。仅验收导航，不验证偏好变更或系统动作。
  2026-12-08 从 `115cbb4a` 独立构建正常 Windows 调试入口，使用空账号数据：经应用注册入口打开设置和材料库后，独立 CLI 后退、前进、指定节点跳转均切换到预期页面。探针在 Flutter 当前路由确认目标组件已挂载、转场已完成，并核对历史节点 ID；不是从回执推断页面切换。此次仅验应用路由，未验真实会话的 WebView 导航。
  同日从 `96cb4d32` 独立构建正常 Windows 调试入口，用空账号数据验证：初始历史为空但 `pages` 已列出设置和材料库；合法格式的未注册 ID 返回 `navigation_unavailable`，历史不变。独立 CLI 依次执行 `open settings`、`open materials`，探针只观察并确认目标组件挂载、转场完成及历史父节点正确，随后显式退出，进程退出码为 0。仍不涵盖真实账号和内嵌网页。
  `fc501f7d` 把直达入口扩展到与首页宫格及侧栏共用的页面构造器。该提交的独立 Windows 调试版使用空账号数据实测：`pages` 共 37 项，保留旧 `grades`、`dataCenter`，不列 `ehall`、`overview`、`home`；`open ehall` 返回 `navigation_unavailable` 且历史不变。`open campusWiki`、`open siteNav`、`open fillForm` 均确认目标组件已挂载、转场完成、历史父节点正确，最后显式退出码为 0。这是应用页面导航验收，不计入结构化业务覆盖，也不验证真实账号数据。
  2026-12-13 用当前工作树构建 Windows 调试版，在空账号和独立数据目录复验。原构建目录和 EXE 带继承的低完整性标记，GUI 以低完整性运行时无法写入 Hive，宿主通道未启动；同目录的 CLI 直写成功。以相同二进制的独立验证副本重新运行，保留构建目录原有权限，确认 GUI 可启动且宿主通道可用。
  独立 CLI 取得 3 个托盘菜单项，确认窗口最小化、最大化、还原、隐藏和显示，并逐次重新读取状态。`history` 列出 56 个可导航页面，打开课表设置后历史节点已更新。通过宿主切换主题并读回，默认关闭收托盘，显式退出后进程码为 0。此次未检查 Explorer 菜单外观、页面转场或系统通知呈现。
  同一隔离 Windows 调试版进一步验证 `history open settingsSchedule`、`open settingsCalendar`、`back`、`forward`。Flutter Inspector 确认前台组件按课表、校历、课表、校历顺序切换，CLI 独立读回的节点及父子关系一致，显式退出码为 0。验收范围是前台组件与应用历史，动画控制器数值未采集。
  Windows 上经内核装配打开已有锁的 Hive box 时，先检查占用（不改锁文件）；
  `status --json` 等命令为此返回 `unavailable`（退出码 6），不在错误信封里暴露本机路径。
  这是打开前的检查，不提供跨进程并发保证；仍直接打开 Hive 的旧数据路径不在此检查范围内。
  要完全隔离：`sjxufe --data-dir /tmp/sjxufe_probe login …`（那份目录里没有 GUI 的登录态）。

## 55.5 加一个命令（三步）

1. **内核加/扩领域应用能力**（`lib/kernel/`）：对外收口稳定领域操作；实现内部调用
   repository，并在 `AppKernel` 里集中装配。Dio 用 `imsDio(account:)`、账号级 box
   用 `accountBox('<base>', account:)`、仓库用 `_repo('<name>@$acct', …)` 缓存。
2. **写命令**（`lib/cli/commands/<域>_commands.dart`）：`extends CliCommand`，只做参数
   校验与稳定 JSON 投影，通过内核应用能力调用业务，把领域对象
   翻成**稳定 JSON**（键别随手改），失败抛 `CliException` / `CliUsageException`。
3. **登记**：`lib/cli/cli_app.dart` 的 `defaultCliCommands()` 加一行；`test/cli_test.dart`
   的 help 断言里加上命令名；更新 `lib/cli/cli_capabilities.dart` 的业务覆盖说明，
   首页入口的覆盖可由 `test/home_tile_alignment_test.dart` 双向核验。

## 55.6 已上收内核的装配（迁移进度）

| 域 | GUI provider | 状态 |
|---|---|---|
| 畅想之星书架 | `cxstarBookshelfProvider`、`cxstarHotSearchProvider` | GUI 和 CLI 经 `AppKernel.cxstarBookshelf()` 共用绑定个人会话的书架用例；分类字典、热词及分页书单不用各端传递令牌和机构号。默认分类和显式分类核对共用选择规则，关键词检索查全库；界面切换查询后丢弃旧查询的迟到结果。 |
| 成绩 / 成绩单 | `grades_repository_provider.dart`、`transcript_providers.dart` | ✅ 成绩仓库、成绩单类型查询及投递均由 GUI / CLI 共用 `AppKernel`；发送前复核邮箱与当前可申请类型 |
| 加权/排名 | `weighted_grade_repository_provider.dart` | ✅ 已上收 |
| 学籍 | `student_info_repository_provider.dart` | ✅ 已上收 |
| 培养方案 | `curriculum_repository_provider.dart` | ✅ 已上收（生成物 hash 偏旧，见文件内注） |
| 毕业学分 | `graduation_requirements_repository_provider.dart`、`credit_progress_provider.dart` | 已共享仓库和报告计算；在线成功后保存同账号要求表结构化快照，CLI 离线可读，缺失或损坏按缺该项处理 |
| CAS / IMS / SSP | 按账号认证、教务全局会话、综合管理平台各域 provider | 已共享按账号认证仓库、IMS 会话、SSP 仓库、MFA 数据源和独立扫码仓库的装配。口令登录支持短信和扫码二次验证；独立 CAS／微信扫码只观察手机扫码结果，两端均未接入后续账号会话。 |
| 课表 | `schedule_repository_provider.dart`、`dashboard_providers.dart`、`schedule_screen.dart` | CLI、首页今日课程与主课表刷新共用 `ScheduleApplication` 的账号级缓存键优先级和刷新失败回退；GUI / CLI 共用调课记录校验与读写用例，CLI 支持按账号/学期隔离的 list/add/edit/delete；主课表将已加载的学籍号作为首选身份。课表导出尚未接入 |
| 电费余额 | `dashboardElectricityProvider` | ✅ GUI 首页与 CLI 共用电量刷新用例、校验/差值规则和同一 24 小时、账号/房间隔离快照；`meta.fetchedAt` 返回读数时间。`overview` 刷新失败但有有效快照时，卡片仍可读（`status: ok`），并返回 `meta.source: cache` 和 `meta.refreshError`；无有效快照时仍是错误。独立 `electricity` 在线失败仍返回错误；`--cached` 严格离线读取 |
| 教务校历 / 节次 | `school_calendar_providers.dart`、`live_class_providers.dart`、`wxcal_providers.dart` | 教务校历仓库与小程序实时/离线安排均由 AppKernel 装配；GUI provider 只保留 GUID 变更失效与生命周期适配；CLI calendar 默认取相同实时优先仓库，`--no-fetch` 严格用快照 |
| 教务公共查询 | `public_query_providers.dart` | GUI provider 与 CLI 共用 `PublicQueryService` / `PublicQueryOptionsService`、IMS 会话及课表解析；CLI 的 `public-options` 覆盖 GUI 使用的 10 类候选项，`account-defaults` 与公共查询页复用年级、学院、专业和跨校区班级匹配；只在不限校区列表找到班级时校区返回 null；输出 `term/grade/campus/college/major/class`，不输出原始学籍。空闲教室和共同空闲输出结构化结果并复用领域算法。`classroom-aliases` 与 GUI 共用 `classroomAliases` / `table`、名称归一、两键登记和实体快照；表是本机全局偏好，不按账号拆分。`free-classroom --room` 支持码、GUI 同源名称和已登记别名，但最终要求实时清单确认教室身份 |
| 综合服务 | 志愿、第二课堂、蛟湖阅读、竞赛各自 provider | SSP 域已共享仓库与会话；首页志愿统计 GUI provider 与 CLI overview 共用 `AppKernel.dashboardVolunteerHours()`；阅读学分平台、畅想之星、入馆教育和数据中心借阅聚合由 AppKernel 统一装配；入馆教育两端共用本地已浏览节点存储和会话重建；阅读学分两端共用实时进度与静态规则；畅想之星两端共用个人会话、数据源及续读位置保存逻辑，均可在前台阅读时发送心跳，两端共用加密页打开逻辑：GUI 内嵌显示，CLI 可按页导出 PNG；竞赛开放本人申请和比赛目录 |
| AA 算账 | `aaStoreProvider`、`aaApplicationProvider`、`aaDirectoryApplicationProvider` | GUI 与 CLI 共用账号级账本、结算、成员/开销校验及成员目录用例；self 只读本地资料，import-roommates / backfill 经 AppKernel 延迟装配数据中心名单；页面只保留交互与状态呈现 |
| 推免成绩 | `recommendationStoreProvider`、`recommendationWeightedResultProvider`、`bonusCatalogProvider` | 共用账号级账本、规则解析、加权和 `RecommendationReport`；CLI 报告来自缓存和随包资料，手填记录通过同一账本维护。`failedGrades` 读取 GUI 同源、按账号隔离的成绩缓存并复用挂科判定；`status=available` 且 `records=[]` 才表示已确认无挂科，`status=unavailable` / `records=null` 表示没有可用缓存，不能推断为无挂科 |
| 体测 | `ticeRemoteDataSourceProvider` | 同一份查询实例和学籍映射；GUI/CLI 共用四学年选择、总评和分项估分覆盖，也共用计分标准与官方原文分节；CLI 仅查询本人实测，可维护本地估分 |
| 选课 | `courseSelectionRepositoryProvider`、`CourseSelectionApplication` | 仓库与用例由 `AppKernel` 按账号装配；GUI provider 与 CLI 共用会话、学号解析、额度、选项、结果、可选课程、教学班、列表查询、选课/退选的写前核验及写后对账；CLI 不输出学号或轮次内部标识；扩容申请仍由教务网页处理 |
| 校园网 | `wxcourseDioProvider`、`networkServiceDataSourceProvider`、`networkUsageCardStateProvider`、账单和网络服务 providers | 共用 Dio、自助服务会话、平台标识存储及用量快照；报停、复通、套餐预约、会话下线、设备解绑、修改上网密码和个人资料更新共用内核的本人账号核验与单次提交。个人资料更新要求调用方明确提供四个非空字段，避免把遗漏值猜成空值；缺页面校验码时不发请求。省略密码、证件号、MAC/IP、设备会话标识、备注、内部 ID 与 csrfToken 等敏感字段。充值答疑、须知、金额预览、微信下单/取码/查单及校园卡扣款共用内核；回执不明返回 `outcome_unknown`，取码失败时返回已知订单号，不要重下单。取消预约未接入 GUI 或 CLI |
| 网费余额 | `netFeeSummaryProvider` | ✅ GUI / CLI 共用 `AppKernel` 的双源余额与充值记录汇总、门户回退及账号/GUID 隔离快照；`balanceCard` 返回 GUI 同源的来源、余额变化、更新时间和回退提示，`net-fee --cached` 只读快照、不触发远端请求，也不误报刷新失败 |
| 我的邮箱 | `myMailProvider` | ✅ 已改为 `AppKernel.myMailbox()`；GUI 与 CLI 共用校园网 Dio、账号和本人平台标识，CLI 默认掩码密码 |
| 数据中心 | `data_center_providers.dart` | ✅ Dio、按账号会话和仓库由 `AppKernel.dataCenterRepository()` 集中装配；CLI 读取个人视图，并复用 GUI「重新登录」的会话更换路径 |
| 请假 | `leave_providers.dart`、`leave_application_providers.dart` | 请假流程 gateway、Dio、来源校验拦截器与签名数据源由 `AppKernel` 集中装配；GUI / CLI 共用按账号草稿存储、校方默认值、材料上传/读取及申请提交。证明导出共用 `AppKernel.leaveOfficialProof()` / `AppKernel.buildLeaveProofExport()`。两端都不提供撤回。 |
| 校区、站点、随包资料 | 我的校区和网站收藏 provider、地图与百科仓库 | CLI 通过内核偏好能力读取/写入我的校区，不再了解 Hive 键与存储适配器；站点共用收藏存储；地图与百科 CLI 读文件，GUI 通过 Flutter 资产读取 |
| 学习通 | `chaoxing_dependencies.dart` | 快照存储、HTTP 客户端、CAS 取票与学习通仓库由 `AppKernel` 按账号统一装配；GUI provider 与 CLI 共用仓库；CLI 支持显式刷新与单课程详情，遵守仓库限流及风控策略 |
| 填表助手 | `fillFormDataProvider` | provider 只负责 Riverpod 生命周期、缓存刷新依赖和 GUI 可选数据注入；字段扫描、自动填值和 DOCX 导出统一走 `AppKernel` |

迁移一个域时**别改 provider 名**（`test/cas_login_redirect_test.dart` 用源码文本钉着
`scheduleRepositoryProvider` 这个名字），只改函数体。

### 填表助手的 CLI 契约

- `sjxufe fill-form inspect --file PATH` 扫描 DOCX 字段，并按 GUI 同源默认学年（可用 `--year YYYY` 覆盖）
  通过 `AppKernel.fillFormData()` 从已解析账号的本地缓存生成建议值。无账号仍能给出填表日期等公共建议，姓名等个人字段留空。
  `--refresh-volunteer` 仍须显式指定 `--year`。
- `inspect` 与 `export` 均可在指定学年时加 `--refresh-volunteer`，走 GUI 共用的志愿仓库与校历学年口径；
  不得与 `--cached` / `--no-refresh` 同用。若刷新失败或活动日期不可判定，使用仍有效的同账号同学年快照；
  没有快照则志愿字段留空，其他建议照常生成。JSON 的 `meta.volunteer` 标明 `live` / `cache` / `unavailable`、
  缓存原始时间，以及未能刷新的状态。
- `sjxufe fill-form export --file PATH --output PATH` 从干净模板生成新文件；
  `--values JSON_PATH` 可用字段 id 到文本的 JSON 对象覆盖自动建议值。空字符串表示清除该字段，
  未知字段 id、坏 JSON、非字符串值都返回 `usage`。
- 导出永远不覆盖源模板或已有输出文件；输出文件创建失败也不会把已有文件截断。
- 手工字段值既可由 JSON 文件传入，也可通过 --values-stdin 从管道读取一行 UTF-8 JSON；
  stdin 与文件参数不可同时使用，坏 JSON 和未知字段 id 不会回显输入内容。
- stdout 遵守统一 JSON envelope，字段诊断不混入结果。该入口的填表业务标为 `supported`；
  文件选择器、编辑控件、系统分享和桌面下载目录策略属于 GUI 呈现与系统集成。

### 分数估计的 CLI 读写契约

- `score-estimate` 默认不联网，`--cached` / `--no-refresh` 和 AI 工具同样离线。`--refresh-curriculum` 可显式沿用 GUI 的缓存优先取数，补齐本专业理论课程表（匹配学分）与实践环节表（排除不计入加权的教务成绩）；不强制重拉已有表，不刷新教务成绩，也不改动估分账本。不得与离线选项同时指定。学籍未缓存、匹配不到专业或表取不到时，继续用录入学分或历史排除名单兜底。
- `score-estimate --course-id ID --cached` 只显示指定课程，仍按整个账本计算加权。`courseImpact` 返回含本课的平均、不含本课的平均和差值；没有可比较的其他课程时后两项为 null。本课未计入时返回 `actualGrade` / `noCredits` / `noFinal`，与 GUI 详情页共用判定。`homeworkSync` 与单课学习通同步预览相同，读取详情不会自动更新账本。
- 每门课的 `recordedCredits` 是录入值，`planCredits` 是本专业培养方案匹配值（未匹配为 null），`score.credits` 和 `score.creditsSource` 是加权口径。`score.estimatedTotal` 和 `finalContribution` 是本地估分明细，即使 `score.value` 优先显示教务成绩时也保留；`dailyEarnedPoints` 与 `dailyMaxPoints` 对应 GUI 平时成绩节标题。

- `composition` 与 GUI 占比图共用计算，按顺序返回类型、分项 ID、0~1 的占比、待配置标记和标签。`score.displayValue` 对应 GUI 列表显示值，暂未计入加权时显示平时折算而不改变 `score.value`；分项的 `earnedRatio` 是得分率。未填期末时返回 `score.estimatedTotalRange`、`score.finalContributionRange`（两者都是 `{min,max}`）；已填期末时返回 `score.pointsToPass`，及格或以上为 0。

- `score-estimate import-schedule preview --cached` 只读课表缓存和账本，返回候选课程及已存在数量；`apply --from-cache` 只读课表缓存但明确写本地账本。两者不加各自选项时沿用课表的在线刷新与缓存降级。GUI 与 CLI 同由 AppKernel 装配导入服务；确认后重读账本、仅追加预览中的未重复课程。

- `score-estimate course add --name NAME` 创建课程；`course update COURSE_ID` 编辑，`course delete COURSE_ID` 删除整门课程及其分项和截止事项。用 `--clear-final-score` 清除期末分。
- `part add COURSE_ID --name NAME` 和 `deadline add COURSE_ID --title TITLE --due-at ISO-8601` 创建子项；`update`、`delete` 以及截止事项的 `done` / `undone` 需要依次提供课程和子项 ID。详细选项见 `sjxufe score-estimate --help`。
- CLI 的 `deadline add/update/done/undone` 与截止事项删除均返回 `systemRemindersUpdated: false`。Android GUI 在相关页面加载和数据变更时从账本重建并对账系统通知。外部 CLI 写入不会即时触发页面刷新或排期。Windows GUI 当前使用空通知服务，估分截止提醒无系统排期。
- `score-estimate deadline reminders [--course-id ID] [--cached]` 与 GUI 共用提醒计划，返回通知 id、课程 id、截止事项 id、标题、正文及触发时间。先计算全账本的编号、排序和上限，再按课程过滤。`scheduled: false` 表示本次调用没有执行系统排期，不代表系统当前排期状态。
- 课程查询的 `deadlines` 沿用 GUI 排序，待办按实际截止时间升序排列，已完成或已过期事项排在后面。每条保留规则锚点 `dueAt` 和上次完成时间 `doneAt`，另返回 `effectiveDueAt`（实际截止）、`doneThisPeriod` 和 `status`，重复事项跨期会重新计算完成状态。
- `part presets --cached` 不需账号，列出 GUI 共用的分项预设及稳定 ID。`part add COURSE_ID --preset ID` 使用预设，显式字段覆盖默认值；`custom` 仍需 `--name`。负计数默认从有效目标值起步；作业预设写学习通来源标记，不发请求。`part bump COURSE_ID PART_ID --delta=-1` 在账本写队列内按最新计数增减，直接分数项返回 `unavailable`。
- `score-estimate memo show|set-text|clear-text|add-images|image-path|remove-image` 读写 GUI 共用的本地备忘录；图片命令返回本地路径，不把图片内容放入 stdout。
- `score-estimate sync-credits preview [--cached]` 预览本专业培养方案学分差异；`sync-credits apply [--from-cache]` 写入仍与预览时课程身份及旧学分匹配的课程，避免覆盖预览期间的修改。
- `score-estimate sync-chaoxing preview --course-id ID [--cached]` 只读本地学习通快照与账本，返回 `homeworkSync`：已批作业数、均分、取数时刻、候选分项及占比和接入状态（`noSnapshot` / `noScoredHomework` / `noEligiblePart` / `requiresConsent` / `wouldUpdate` / `unchanged`）。
- `score-estimate sync-chaoxing --course-id ID [--force --part-id ID]` 仅同步指定课。显式转换须给出预览中的分项 ID；目标已变更返回 `unavailable`，不会写入。GUI 自动同步和「接入」与 CLI 使用同一个内核应用用例，不会无权重创建分项，也不发送学习通请求。原 `sync-chaoxing [--force]` 批量入口保持兼容，读取一次快照并在账本写队列里一次应用。
- 写操作通过 AppKernel 或其装配的共用应用服务更新 GUI 共用的账号账本。无效参数返回 `usage`，本账号下不存在的课程或子项返回 `unavailable`。CLI 只修改数据，不调度系统通知；其它 `partial` 能力与 GUI 交互缺口仍未全部适配，具体以 `lib/cli/cli_capabilities.dart` 为准。

## 55.7 为了「纯 Dart」做过的改造（踩坑台账）

开工前静态可达性分析（BFS `bin/` 入口的 import 闭包）出 **26 条耦合边**，逐条改掉：

1. **`hive_flutter` → `hive`（16 个文件）**：`hive_flutter` 只为 `Hive.initFlutter`
   而存在，数据层只用到 `Hive.openBox` / `Box`，换 `package:hive/hive.dart` 行为完全一致。
   **只有 `core/storage/hive_initializer.dart` 还能用 `hive_flutter`**（它负责 Flutter 侧落地目录）。
   ⚠ 移动端**不许**给 `initFlutter` 传自定义目录（会在 `/` 下建 `//app_data` → 真机黑屏，
   见 `hive_initializer.dart` 里的长注释）。
2. **`debugPrint` → `appLog`（6 个文件）**：`debugPrint` 来自 `flutter/foundation`。
   新出口 = `lib/core/logging/app_log.dart`（纯 Dart）：GUI 在 `main()` 里把
   `appLogHandler` 接到 `debugPrint`（行为逐字不变），CLI 不接 → 直接写 stderr。
   **数据层新代码不许再 `import 'package:flutter/foundation.dart'`。**
3. **`@visibleForTesting` → `package:meta/meta.dart`**：`meta` 由传递依赖提升为直接依赖
   （pubspec 已登记理由）。
4. **MFA 兜底签名去掉 `BuildContext`**（`MfaReloginService.setFallback`）：
   `BuildContext` 只存在于 Flutter，而 `auth_repository`（数据层）要调它。
   现在签名是 `(account, password, mfaState)`，**取上下文的责任在组装根**：
   `lib/main.dart` 的 `_installMfaFallback()` 自己读 `navigatorKey.currentContext`，
   拿不到就抛 `AuthException`（行为与改造前一致）。
5. **Hive 适配器注册抽成 `core/storage/hive_adapters.dart` 且幂等**：
   `Hive.registerAdapter` 对同一 typeId 重复注册会抛 `already registered`，
   而 GUI（`HiveInitializer`）与内核（`AppKernel.open`）可能各调一次。

## 55.8 运行与验证

2026-12-11，使用隔离数据目录实测 Windows 独立 CLI：`today` 和 `overview` 收到不存在的日期时均返回 `usage`（2），在创建数据目录前退出；`overview --date 2024-02-29 --cached` 返回所选闰日。一个进程通过 `settings set public_query_default_building` 保存合成校区与教学楼代码，另一个进程通过 `settings show --cached` 读回相同的两个代码。

同日，从空的隔离数据目录启动 Windows 独立 CLI，通过 `settings set` 写入 12 项 `alerts_*` 偏好，新进程用 `settings show --cached` 读回。不合法的日期、`NaN` 阈值和 0 天均被拒绝，原值保留。执行 `settings set alerts_net_fee_manual_expire_on none` 后，新进程读到 `data.alerts.netFeeManualExpireOn` 为空字符串。本次预警验收仅覆盖本地偏好的校验与持久化。

同一轮中，`ai status --cached` 读回 `floatingBall=false`、`maxToolRounds=12`。将「我的校区」设为 `mailu` 后，`campus list` 的 `campuses[0].id` 和 `campus-map list` 的 `defaultVectorCampus` 均为 `mailu`。配置深色后，`campus-map style --system-brightness light` 返回 `effectiveStyle=dark`。

AI 工具验收覆盖两端注册的 19 项工具。除名称外，守卫还逐项检查 GUI 的具名参数及其类型。合成用例核对课表按日期和课程取课节、校历按月筛跨月事件、校规按标题和章节取正文、估分与综测明细、材料类型和年份、毕业学分分项、志愿记录条数，以及培养方案的组合筛选和限量。志愿时长和培养方案学分的总数均按完整数据计算。无课时间使用实际选中的学期判定默认教学周，显式查询支持第 1 至 30 周。

PDFium 条件用例分两次实跑：提供本机 GUI 构建使用的 PDFium 时，三项渲染与错误处理用例通过；指定不存在的库时，两项“请求前返回不可用”用例通过。两组均使用合成数据。

`read-credit progress` 和 `jh-read screen` 的四个学分类分项返回 `completionStatus`。按实际判定优先、平台判定兜底，取值为 `complete`、`incomplete` 或 `unknown`。两种判定均不可用时，`--human` 显示「完成状态：未取得」。`completed` 仍对应 GUI 圆环。`read-credit score` 也返回与 GUI 总览同源的 `creditStatusLabel`。

2026-12-13，从已有账号的默认数据目录做只读 CLI 探测。智慧江财和学习通分别返回 `auth_failed` / `mfa_required`，选课轮次返回 `auth_failed`。校园网账号、图书馆云端状态和强制刷新学籍返回 `network_failed`。普通学籍卡查询从本机缓存成功读取 10 张卡片。探测仅记录退出状态、来源和数量，认证后的门户入口盘点与 GUI 数据对照仍待完成。

同日以当前工作树重新构建独立 Windows CLI，在隔离数据目录实测 `capabilities --json`、`platforms`、阅读学分规则及两个门户浏览命令的 JSON 帮助。用一个 EXE 进程保存深色主题，另一个进程读回；无效日期返回 `usage`（2）。此次覆盖独立二进制的离线入口、参数错误和持久化。

2026-12-14，从已有账号的默认数据目录以 `--cached --json` 核对离线入口。`student --profile-cards` 返回学籍卡片字段，`chaoxing today` 返回快捷入口与作业扫描覆盖字段，`schedule` 返回按日课表。`library-sync local-status` 成功读取本机状态，当时桌面会话不可用，四项 GUI 动作可用性均为 `null`。`electricity` 和 `read-credit progress` 均返回 `cache_miss`（退出码 5）。本次只核对 CLI 退出状态和字段结构，真实门户、服务端取数及 GUI 同账号对照仍待验收。

同日，用户在 GUI 完成统一认证后，CLI 使用相同默认数据目录做真实会话只读验收：`status --json --probe` 确认 TGC 存活；`ehall request --json` 返回 HTTP 200 的门户 HTML，识别为门户首页而非 CAS 登录页；`chaoxing space --json` 从在线会话读取 9 项菜单；`course-selection session --json` 成功读取会话信息，但业务状态为 `session_not_available`（当前没有可用选课轮次）。四条命令均退出码 0；选课轮次不可用不代表认证失败。CLI 实测时 GUI 已关闭，以避免 Hive 数据锁冲突。本次不覆盖门户子服务、写操作或全量 GUI/CLI 功能对照。

随后继续使用同一已登录数据目录只读执行 `read-credit progress --json`，退出码 0，取得总状态和四部分进度字段。实测仅核对命令成功和字段结构，不记录具体个人学分；未执行阅读、提交或其他会改变平台状态的操作。

同一会话中，`student --profile-cards --with-data-center` 读取本机学籍缓存并取得两类数据中心补充来源，`data-center screen`、`grades`、`schedule` 及 `course-selection session` 均以 `network` 为来源并退出 0。`chaoxing-browser` 成功打开学习空间，`history-state` 与 `close` 均返回成功。`ehall-browser` 能启动浏览器并初始化 CDP，但门户导航被浏览器阻断，CLI 返回 `network_failed`（退出码 4）。同会话的 `ehall request` 成功返回 HTTP 200，门户浏览器的入口盘点仍待验收。浏览器契约、帮助及纯 Dart 边界共 120 项定向回归通过。

校园服务只读实测中，`electricity screen` 和 `library-sync status` 均退出 0。`network overview` 建立会话后取得 HTTP 200，账号页仍未提供共用解析器可提取并核验归属的账号对象，CLI 返回 `network_failed`（退出码 4）。校园网、电费与云同步共 68 项定向测试通过。校园网实际账号取数仍待验收。

2026-12-14，修复 Chromium 将校园门户 HTTP 入口自动升级后无法连接的问题。Edge 和 Chrome 均使用 Core 已保存的统一认证会话到达 `/new/index.html`，`portal-entries`、`snapshot`、`history-state` 和 `close` 返回成功。页面源码包含已知入口文案，延时复查时页面仍无可见导航项，门户子服务落点待验收。另以相同默认数据目录成功运行 `chaoxing-browser` 的 `snapshot`，以及 `chaoxing space`、`chaoxing space courses`、`chaoxing space inbox`、`jh-read screen`、`library-edu screen`、`cxstar screen` 和 `library-sync status`，七条命令均退出 0。

同日以 GUI 登录后留下的默认数据目录串行运行项目 CLI，`status`、`grades --cached`、`chaoxing space courses`、`chaoxing space inbox` 和 `library-edu screen` 均成功。门户浏览器到达 `/new/index.html` 后点击网站登录控件，复用 Core 准备的统一认证会话进入学生桌面。`1c53c478` 让 `portal-entries` 识别门户自定义侧栏和桌面标签，实测列出「我的收藏」「可用应用」「可用卡片」「学生桌面」「待办任务」「我发起的」「周期服务」「未读消息」。`click-text` 对自定义入口改用浏览器原生鼠标事件后，真实门户的「可用应用」面板展开，`snapshot` 在点击后仍可读取页面。各子服务落点与业务字段仍待对照。另实测 `course-selection session` 返回 `session_not_available`，`network overview` 返回 `unavailable`。

`course-selection grade-majors --scope CODE` 按当前选课轮次校验课程范围。GUI 隐藏年级专业控件的范围返回空选项，不请求下拉接口。只有跨学期范围 `zxknj` 接受 `--department`，且该院系须在教务返回的目录中。合成回归核对了合法院系、非法组合和请求次数。

`ai chat --human` 返回正文，并逐项显示本轮完成的工具操作及成败。它与 JSON 的 `toolTraces` 使用同一份结果，不输出工具实参或内部回包。已用合成供应商响应验证一成功、一失败的工具调用。

```powershell
# 开发期（需要 Dart SDK；跑在纯 Dart VM 上）
$dart run bin\sjxufe.dart status
$dart run bin\sjxufe.dart grades --cached
$dart run bin\sjxufe.dart calendar --no-fetch --human

# 给 agent 的稳定形态：编译成独立 exe（不依赖 Dart SDK，受限沙箱里也能跑）
$dart build cli --target=bin/sjxufe.dart
# 产物：build/cli/windows_x64/bundle/bin/sjxufe.exe

# 守卫
$dart $snap test test\cli_test.dart test\cli_kernel_purity_test.dart --concurrency=1
```

⚠ **`dart run` 在受限沙箱里会失败**（`CreateFile failed 5` / `ProcessException`）：
dart 的 native-assets hook 要起子进程、还要走命名管道，被沙箱拦掉。
这不是本项目的 bug —— 受限环境请改用**编译好的 exe**（`dart build cli` 的产物），
它是个普通进程，不受该限制。

请假证明仅在显式指定 `--format png` 时加载 PDFium。将 `PDFIUM_PATH` 指向可信、与程序架构相符的动态库；未设置时，独立 CLI 在 Windows 查找同目录的 `pdfium.dll`，在 Linux 查找可执行文件旁的 `lib/libpdfium.so`。找不到可用库时，在请求学校前返回 `unavailable`，不会自动下载。默认 PDF 导出不依赖 PDFium。

请假 `--prefill FILE` 是本次操作使用的 UTF-8 JSON 对象，可覆盖 `sex`、`className`、`dormitory`、`phone`、`parentPhone`；这些字段不会写入草稿。附件必须满足校方格式和大小要求，超限需在 CLI 外压缩。上传只接受显式指定的本地文件，不接受校方内部材料引用。若提交返回 `outcome_unknown`，先用 `sjxufe leave list` 核对，不要自动重试。成功结果的 `draftCleared` 表示是否同时清除了本地草稿，不影响已经收到的提交回执。

畅想之星逐书查询不会开启阅读会话、拉取正文或上报页码。`catalog` 的 `entries` 保留完整目录树，`display.rows` 返回与 GUI 同源的章及直接小节、页码文案与条目可跳标记，`display.emptyNote` 和 `--human` 共用合法空目录提示；目录查询不取阅读页数，实际跳转仍受前台阅读器的页数范围约束。`progress` 的 `page: null` 表示平台未给续读位置，请求失败返回 `network_failed`；`report` 的阅读时长以分钟计，`finished` 采用与 GUI 相同的报告口径。

`cxstar books [CATEGORY_ID] --shelf-group clc|subject|college [--page N]` 省略 ID 时按 GUI 切换体系后的首根规则查询；传入 ID 时，只接受该组中可唯一核对的根分类（对应「全部」）或直属子分类。返回实际使用的 `categoryId`、组的 `key` 和 `label`，以及 `selection` 中的根分类、子分类和 GUI 同源结果栏标题。指定组不存在时返回 `unavailable` 和 `error.details.availableGroups`；分类不匹配、重复、层级过深或为全库 ID 时，也返回 `unavailable`，不再请求书单。不加 `--shelf-group` 的按 ID 直查和全库关键词检索保持原有行为。

`cxstar overview` 和 `cxstar screen` 的阅读记录中，`canOpenReader` 只表示书号通过 GUI 同源校验；`canRequestReport` 还要求当前总览属于个人会话。后者不代表已有报告，也不会触发查询。使用 `--human` 可直接读统计、逐书状态、报告、书单及续读位置；公用会话在统计前说明全校汇总口径。`overview --with-reports` 与 `screen` 区分暂无报告和报告读取失败，单查 `progress` 不开启阅读会话。连续阅读退出时另列文件、计时和保存状态，未确认保存时不要据此自动重发。

`cxstar books` 和 `cxstar search` 的 `resultTitle` 沿用 GUI 结果栏文案：显示核对后的分类名、全部图书或检索词，以及平台返回的总数。保留 `selection.title` 以兼容已有调用。按非零分类 ID 直接查询且未核对分类时，`resultTitle` 为 `null`，不会额外加载分类字典。

书架分类接口明确返回空分类时，默认书单仍可回退到全库；缺少分类组或分类树格式异常时，GUI 和 CLI 共用数据源报告读取失败，默认书单不会误查全库。显式指定分类的书单不依赖分类接口。

`set-progress` 是显式在线写入，需 `--force`。只使用选定账号绑定的个人会话，不回退到未绑定的手工令牌或校园网公用号。一次命令会开启一次阅读会话取得总页数；这一步可能已记入平台阅读记录，即使最终因页码越界而未写入。有效页码从 1 起，收到明确回执才返回 `{bookId, page, saved: true}`；如果发出写请求后回执不明确，返回 `outcome_unknown`，应先用 `progress` 核对，不要盲目重试。命令不会下载正文或持续发送心跳。

GUI 阅读器只用个人会话，在线渲染服务端返回的受保护单页 PDF，并定时发送阅读会话心跳。CLI 的 `page BOOK_ID PAGE --output PATH --force` 可导出单页；`read BOOK_ID --output-dir DIR --force` 在前台交互终端中支持连续翻页、逐页导出、自动保存续读位与 60 秒心跳，`set-progress` 可单独上报续读位置。开启会话或取页可能计入个人阅读时长，因此三项都要求 `--force`；交互阅读仅接收终端 stdin，不覆盖已有文件，退出或超时会停止心跳。内嵌 PDF 渲染仍由 GUI 提供。

交互阅读中的 `catalog` 保留完整目录层级。当前会话可跳转的条目显示 `goto N`，超出本次可读范围的条目显示页码。

### Windows 关闭与退出回执验证

2026-12-13 用隔离数据目录和本轮源码构建 Windows 调试宿主。独立 CLI 的 `settings window close` 返回 `accepted: true`，另一次 `status` 确认窗口已收进托盘。随后执行 `settings window quit --force`，宿主结束前未写回执，CLI 返回 `outcome_unknown`，由独立进程观察到宿主以退出码 0 结束。原生拒绝分支由合成回执覆盖。

2026-12-14 从 `06346251` 与保留的工作区改动重新构建 Windows 调试宿主，使用空账号数据目录和独立的本机 IPC 目录复测。三个请求均收到 `accepted: true`、`executionConfirmed: false`。开启关闭到托盘时，`close` 后的独立 `status` 确认窗口隐藏，进程仍在，菜单可显示主窗口；随后 `quit --force` 和另一个实例关闭托盘行为后执行的 `close`，均独立观察到进程以退出码 0 结束。回执确认原生请求已入队，实际结束由进程状态验证。

### Android 模拟器小组件与测试通知对照

2026-12-13 在隔离的 API 36 模拟器安装了以 `72b67da7` 和当时工作树构建的调试 APK。验收所用的三张设置卡、三个通知与提醒领域文件、Android `MainActivity` 和清单与当前工作树逐文件核对一致。

- APK 的 24 个小组件提供器及刷新、渲染关键类均在 dex 中。启动日志确认 24 档布局、数据桥和深色模式自检通过。从设置页选择「数据一览 2×1」，在 Pixel Launcher 确认添加后，`dumpsys appwidget` 的实例区出现一个由该启动器宿主绑定的 `DashboardWidget2x1`。CLI 目录返回该尺寸，已放置数量显示为 `platform_only`。
- 点击普通预警和学习通测试按钮后，应用的通知 `970002` 和 `999999` 分别出现在 Android 活动列表，标题与正文和当前 CLI 预览一致。课前测试提醒 `940999` 在点击后第 7 秒可见且标为常驻，包含 CLI 预览的测试课程和教室，第 23 秒已从活动列表消失。
- 这次系统验收只覆盖一个实际放置尺寸和三条测试通知。独立 CLI 进程运行了对应四个只读入口。其余尺寸的实际放置、真实账号刷新和后台正式通知仍待验证。

### 课表投影

`schedule` 和 GUI 主课表共用 `resolveScheduleTermContext` 与 `scheduleBoardColumns`。
历史学期不会误套当前学期的周次，手选周次也不硬猜日期。JSON 的 `days[]` 描述
实际日期、假/班以及补课来源；每课次增加实际星期、日期、发生周、状态、教师和调课记录 ID。
补课日的 `dayOfWeek` 是实际上课日，若与来源星期不同则另给 `sourceDayOfWeek`；
`week` 是发生周，原有 `startWeek/endWeek/weekParity` 仍描述排课来源。
`count` 按有可显示课次的课程条目计，`--all` 可带上 `cancelled`/`movedAway` 占位。
整学期模板应用长期调课，单次调课保留 `onceRescheduleCount` 提示。human 与 JSON 使用同一投影。
当前学期在线周视图使用 GUI 同源的实时优先校历，`--cached` 只读本人课表缓存、调课记录和内置校历。
`today` 与 `live-class` 也共用内核的校历选择；`meta.calendar` 标明实际来源（`live` / `offline-snapshot`）。
`live-class` 在上课中、等待上课及无后续课程三种状态下都返回完整的 `data.todaySessions`（含停课标记）。
`data.teachingWeekContext` 给出教学周文案、单双周、学期代码及首周周一；`data.countdownTo` 是倒计时目标时刻，
`data.progress` 只在上课中提供已上与总分钟。`meta.periodTable` 给出作息表标题与来源，
`meta.refreshFailed` 标记课表刷新失败后的缓存回退。Android 通知投递和权限不由 CLI 处理。
`live-class` 的 `data.contextDisplay` 与 GUI 共用教学周、单双周、首周起始说明、学年学段、作息表和课表来源文案，`--human` 同样展示。课表来源区分教务系统、正常缓存和联网失败后的缓存；作息表标明原始来源，不把来自教务的缓存称作实时数据。

`live-class --cached --watch-seconds 60` 在前台观察上课和下课倒计时。命令只加载一次课表、调课、作息和校历，期间每秒按同一份今日课次重新判断状态。stderr 只显示倒计时进度，stdout 最后输出一次实况。`data.watch.stopReason` 说明结束原因，包含 `duration`（到时）、`interrupted`（观察时按 Ctrl+C）、`idle`（今日无后续课程）、`unknown`（教学周未知）和 `day_changed`（跨日，保留上一日最后一帧）。观察时长为 1 到 3600 秒，`--timeout` 还须留出加载时间，默认总超时 90 秒。观察期间要更新课表或调课记录，请退出后重新运行。该命令不发系统通知。

`today --no-effects` 不请求校历。`schedule` 的 `data.periodTable` 给出作息表的完整节次、学期和来源，
human 模式列出各课次的起止时间。作息与 GUI 一样取当下学期，即使查看历史课表也是如此。
CLI 与 GUI 周选择器共用学期上界：选中学期的教务校历周次 → 课表最大结束周 → 20。
`--cached` 跳过教务周次查询。`data.lastWeek` 给出上界，`meta.lastWeekSource` 标明来源
（`school-calendar` / `schedule` / `fallback`）。显式指定越界的 `--week` 返回 `usage`，详情包含上界及来源；
不指定时仍按 GUI 的规则查看实际当前周，历史学期或开学前仍默认整学期模板。`days[].sourceHint` 提供与 GUI 同源的补课来源提示。
课表导出当前两端均未实现，不作为单边缺口。

### 平台 GUID 的 CLI 管理

设置命令提供平台 GUID 状态查看、设置和清除。状态只返回是否已配置及前 8 位掩码；写入通过 stdin 的单行 JSON 接收（guid 字段，可粘贴原 GUID 或含 GUID 的文本），不会回显标识；清除必须显式确认。读写均使用 GUI 共用的 wxPlatform 存储。

## 55.9 已知限制（v1）

1. `today` **已经认校历**（2026-11-04 第二轮落地）：假期只剩「搬到这一天」的课、
   补课日改取**被补那一周那一星期**的课、本地调课记录（改时间/地点/停课/补课）一并生效
   —— 唯一实现 = `features/ims/schedule/domain/schedule_board.dart` 的
   `effectiveClassesOfDate`，与 GUI 首页「今日课程」、实况窗、课前提醒**同一份代码**。
   在线校历效应实时优先，失败或空响应退回内置快照；`--cached` 全程不联网。
   教学周优先使用所选学期的内置锚点，缺失时可用当日实时校历的周次。两者都不可用时，
   `today` 和首页课程卡保留按星期筛选的模板，标明 `meta.weekdayOnly: true`，
   `noClassReason` 返回 `null`。此时 `count` 只统计模板中的课次，无法确认当天实际安排。
2. `free-classroom` 与 GUI 共用教室占用模型：查整校区时用清单补足整学期没排课的房间；
   按楼查时只能用该楼报表（教务清单不支持可靠的楼房过滤）。输出 `classroomSource`
   区分这两种来源。未指定 `--week` 时，不把当前教学周套到其他学期的报表上。
   支持多星期与多段节次筛选（`--weekday` / `--period` 单值参数仍兼容）；
   加 `--use-defaults` 可复用 GUI 的「我的校区」、仍在该校区清单内的默认教学楼，
   以及按当前作息表和时钟选节（即使查历史学期）；没有可匹配的「我的校区」时需显式传校区码。
   显式参数优先，`--building=` 覆盖默认楼并查全校区。按教室查询不应用默认楼和节次，
   加此开关时默认包含周末，可用 `--include-weekend=false` 覆盖；旧调用仍须传校区，
   按时间查询默认 1–12 节、按教室查询默认不含周末。
   按时间查询保留原有 `free` 平铺结果与排序，另提供 `floorGroups`，与 GUI 同源按楼房、楼层分组，
   每组含 `building`、`floor`（未知为 null）、`label`、`count` 和按组顺序排列的教室名称 `rooms`。
   `free-classroom rooms` 独立复用 GUI 的校区教室目录、名称/类型搜索和楼层分组，不请求学期或占用报表。
   目录的 `rooms` 保留同名异码，`floorGroups[].roomCodes` 引用其中的 `code`，可直接传给 `--room`；容量未知为 0。
   `--room` 支持教室码、GUI 同源名称解析及已登记别名，但最终只接受当前校区实时清单中的教室；
   查询复用 GUI 的教室占用与空档算法，返回整学期排课条数（`scheduledSlotCount`）、
   指定周生效的占用时段（`weeklyOccupied`）、指定周空档及第 1–20 周都空闲的时段。
   有课表却无法通过归一名或已登记别名确认教室时，两端均不报空闲；CLI 返回 `network_failed`。
   `--include-weekend` 同时控制逐周占用和空档；`--min-periods` 只筛选空档。
   GUI 和 CLI 都基于教室课表报表，不包含临时借用等课表之外的占用。
   `settings set public_query_default_building '{"campusCode":"3","buildingCode":"35"}'`
   与 GUI 设置页共用默认教学楼，`campusName` 和 `buildingName` 可选，`none` 清除。
   代码可由 `public-options campuses` 和 `public-options buildings --campus CODE` 查询；
   `settings show` 通过 `publicQueryDefaultBuilding` 返回当前设置。
   校历显示通过 `calendarDisplay` 返回当前设置；`calendar_badge_style` 接受 `underNumber`、`cornerTag`、`filledCell`，`calendar_always_show_military` 与 `calendar_filter_by_category` 接受 `true` 或 `false`。与 GUI 共用原有存储，由内核打开 Hive box；只改显示偏好，不改校历数据或课表判定。在线 `calendar.months[].dayMarks[]` 由相同 `CalendarMarkIndex` 生成（字段：`date/kind/badge/label/calendarKind/reason/events`）；未在教务校历周格中出现的当月日期也会投影，保留官方事件详情并按 GUI 规则过滤人群。学籍仅读取当前账号归属正确的本地缓存，不会为角标联网刷新。
3. `electricity` 区分**本地宿舍记忆**（GUI/CLI 共用 `electricityBinding` box，key = 学号）
   与**服务端绑定**。`select` 不改校方记录；`bind --force` 不用 GUID 替换显式选定的已保存账号，
   收到确认后才更新本机宿舍记忆（`remembered` 表示是否写入成功）。回执不明确时返回
   `outcome_unknown`，不自动重试；先用 `electricity check ROOM_ID` 核对目标房间。
   `electricity recharge-options` 与 GUI 共用内核的充值服务，要求所选账号已保存在本机、平台 GUID 已配置，且平台解析出的账号与所选账号一致。返回校方充值服务的 `room.roomId`（不是本机选房目录 ID）、房间名称、金额上下限和应用支持的渠道键及名称，不返回凭据或支付地址，也不修改本机宿舍记忆。该查询不发起扣款。
   `electricity campus-card ROOM_ID --amount YUAN --force` 与 GUI 共用同一充值 application / datasource；要求显式确认、本人已保存账号与 GUID 匹配、ROOM_ID 等于校方当前绑定的充值房间、金额符合房间下限及校园卡渠道唯一可用。扣款只提交一次，禁止自动重试；HTTP/传输失败、重定向或无法解析受理回执均返回 `outcome_unknown`，应先核对校园卡流水与电费充值记录。微信支付当前应用不支持。
4. `curriculum` 的「本专业」靠**名字**在教务学院/专业列表里对上号（与 GUI 同口径：
   `AppKernel.myPlanKey()`）；学院/专业列表是懒拉取的，从没打开过相关页面的数据目录
   第一次跑可能要联网；若缺学籍缓存，可先运行 `sjxufe student --refresh`。涉及其他专业时，
   从 `curriculum colleges`、`curriculum majors` 取代码，再同时提供年级、学院代码和专业代码，
   不依赖学籍定位。GUI 与 CLI 共用内核的目录和方案仓库；方案缓存键按年级 / 学院名 / 专业名
   （不是账号键），`--cached` 保证不联网。理论明细含学时、课程地位和各级分类。
   `--with-practice` 额外返回 `practice`（含 `categoryCredits`）和 `theoryPracticeOverlap`；
   若实践表不可用，这两个值为 `null`，`practiceError` 给出错误码，理论部分照常返回；独立
   `practice-curriculum` 在离线缺表时返回 `cache_miss`。`curriculum --with-practice` 的 `totalCredits` 仍只计理论课程。`combinedCreditsBeforeDeduplication` 与 GUI 页脚一致，按两张完整表相加，筛选不影响合计，实践表缺失时为 `null`。`theoryPracticeOverlap` 标明两表重叠门数。合计未去重，不能用作已修或毕业学分。
5. `login` 在统一认证要求 MFA 时，默认只返回 `auth_failed`，并在 `details` 列出 `mfaRequired`
   和 `methods`；不会发码，也不会公开会话挑战或凭据。两种交互均在同一次 CAS 登录内完成：
   - `sjxufe login --saved --user <学号>` 先验证目标账号的 CAS 会话；只有失效才用该账号的已存口令
     重登。与 GUI 共用认证成功后才持久化当前账号的流程；失败或取消不切号。`--saved --mfa sms`
     的 stdin 只接收验证码；`--saved` 不读环境变量口令，也不接受显式口令参数。
   - `sjxufe login --user <学号> --password-stdin --mfa sms`：从 stdin 依次读口令与短信验证码，
     每次登录只发一次码，空行或 EOF 取消，验证通过才提交登录。
   - `sjxufe login --user <学号> --password-stdin --mfa qr --qr-out <新文件>`：把二维码写到指定文件
     （不覆盖），手机端核对码只显示在 stderr；扫码后必须在手机上确认，退出后请删除二维码文件。
   - 两种方法都不支持离线；二维码过期后须重新登录并指定新文件。默认命令超时为 90 秒，可用
     `--timeout` 延长等待。旧参数 `--mfa-state` 不再支持；也可在 GUI 登录一次后复用登录态。
   - 独立入口 `sjxufe auth-qr <cas|wechat> --qr-out <新文件>` 不需要账号，与 GUI 共用内核装配的
     二维码仓库。不会覆盖文件，也不输出 UUID、Cookie 或回调凭据。手机确认、取消、过期均是
     已读到的结果（退出码 0）；JSON 分别返回 `scanStatus: authorized|cancelled|expired`，
     `loggedIn` 始终为 `false`（表示**此次扫码不新建会话**，既有登录态不受影响）。待扫码及已扫描
     通知写 stderr；命令超时返回 `network_failed` 并停止轮询。使用后请删除二维码，重新扫码用新路径。
     独立企业微信入口两端均未开放。
6. 内核与 GUI provider 的装配**暂时并存**（55.6 的迁移进度），改数据层装配时
   **两处一起看**：`lib/kernel/app_kernel.dart` 与对应 provider。
7. 电费那一族 Dio 配置已抽成 `features/electricity/data/electricity_dio.dart` 的
   `createWxCourseDio()`（provider 与内核共用）；电费首页余额快照与 CLI 也共用同一个
   `ElectricityBalanceApplicationService`。网费余额汇总由 GUI provider 与 CLI 共用
   `AppKernel` 应用服务；微信充值使用内核装配的收银台专用 Dio，不能混用小程序 Referer。
8. `rules` 读的是**随包资产**（`assets/rules/meta/rules_catalog.json` + `text/*.md`），
   与 GUI 的差别只有「字节怎么读」：GUI 走 `rootBundle`、CLI 读文件
   （`AppKernel.rulesCatalog()` / `ruleMarkdown()`，定位逻辑 = 从 cwd / 可执行文件处
   逐级上溯找 `assets/rules/…`，可用 `--assets-dir` 指定）。
   `wiki` 与 `campus-map` 也依赖随包资产（`assets/campus_wiki/`、`assets/campus_map/`、
   `assets/images/campus_maps/`）。
   因此独立发行 CLI 时应随附 `assets/`，或为这些命令显式指定 `--assets-dir`。
   `campus-map official MAP_ID --preview --json` 可离线读取与 GUI 相同的官网原图，返回 `mimeType: image/jpeg` 和 `base64`（最多 4 MiB），不返回本机路径。省略 `--preview` 时仍返回本地文件路径。
   `rules original DOC_ID --preview --json` 可离线取得与 GUI 相同的 PDF 原件，返回 `mimeType: application/pdf` 和 `base64`（原件最多 4 MiB），不返回本机路径、不写文件或启动查看器；不与 `--open`、`--human`、`--output` 同用。GUI 注入随包字节读取器，两端在内核共用 PDF 文件头校验。原有路径和 `--open` 用法不变。
