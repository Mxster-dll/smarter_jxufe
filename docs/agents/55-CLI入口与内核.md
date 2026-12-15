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
| `ai create --stdin` / `ai edit PROFILE_ID --stdin [--apply-preset] [--force]` / `ai delete PROFILE_ID --force` | 新增、局部编辑、应用供应商预设、删除与 GUI 共用的 AI 配置档；新增或编辑后切为当前档。JSON 从标准输入接收；不回显 API Key、完整端点和额外系统提示词。详见下文 | 否 | 否 |
| `ai delete-preview PROFILE_ID [--cached]` | 与 GUI 共用删除确认文案；只返回目标档 ID 和名称、该档是否实际生效、删除后生效档的 ID（无剩余档时为 `null`）。不读取模型接口、不修改存档、不输出完整配置或密钥；正式删除仍须 `--force` | 否 | 否 |
| `ai models [PROFILE_ID] [--cached]` / `ai test [PROFILE_ID]` | 模型候选与连接测试复用 GUI 的模型接口；默认当前配置档，也可指定配置档而不切换。不回显远端原始错误 | 默认是；候选可离线 | 否 |
| `ai presets` / `ai models --stdin [--cached]` / `ai test --stdin` | 列出 GUI 同源的内置供应商预设，或用同一客户端探测未保存的配置草稿；不读取已保存密钥，不保存或切换配置档 | 预设离线；草稿候选可离线；测试只取模型列表 | 否 |
| `ai starters [--cached]` | 列出 GUI 开始新对话时的内置建议问题；`data.questions` 按 GUI 顺序返回，不读取对话或 AI 配置，也不会发送给模型 | 否 | 否 |
| `ai page PAGE_NAME [--cached]` | 与 GUI 共用首页服务名称解析；精确匹配优先，简称歧义时返回 `ambiguous` 和候选，找不到返回 `not_found`。匹配时返回服务标识、标题与已注册命令组，只建议查看 `--help`，不执行命令、不读取账号或 AI 配置 | 否 | 否 |
| `ai setting-preview KEY VALUE [--cached]` / `ai apply-setting KEY VALUE --force` | 与 GUI 的 AI 工具共用外观、主页布局、我的校区、AI 悬浮球和轮次上限的目标值校验及确认文案。预览只返回规范键值、标题、详情与 `requiresConfirmation`；显式保存走内核的本机设置，不接受 `--cached` | 否 | 否 |
| `ai history (--account ID \| --guest) [--cached]` | 只读指定范围的 GUI 本机对话，按原顺序返回可见的用户和助手文字、时间及错误标记；不输出工具参数、原始工具结果或系统提示，也不把记录上传给模型 | 否 | 必须显式选择已保存账号或游客 |
| `ai chat --live PROMPT...` | stderr 上逐行输出正文增量 `{"event":"ai.text","delta":"…"}`；工具调用或重试清空已有预览时输出 `{"event":"ai.reset"}`。不输出工具参数/结果和上游错误。关闭流式或降级为非流式时，收到完整正文后才发送该次片段，不强制向供应商启用流式。可与 `--continue` 同用；最终成功或错误仍以 stdout 的 JSON 信封和退出码为准（`--human` 不变），未开启时不输出正文预览；`--verbose` 的普通诊断可混入 stderr | 是 | 否（续聊需显式指定已保存账号） |
| `ai chat --live-reasoning PROMPT...` | 独立开启，仅将已配置供应商实际返回的临时推理片段写到 stderr：`{"event":"ai.reasoning","delta":"…"}`；和 GUI 一样在工具调用、请求重试和结束时清空已有预览：`{"event":"ai.reasoning.reset"}`。若命令超时，收到最终错误结果后丢弃未清空的预览。可与正文、工具进度组合；不改变模型配置、最终 stdout 或续聊历史。默认关闭；供应商没发送推理时没有推理事件 | 是 | 否（续聊需显式指定已保存账号） |
| `ai chat --live-tools PROMPT...` | 包含 `--live` 的正文事件，另在 stderr 输出 `{"event":"ai.tool.started","tool":"工具名"}` 和 `{"event":"ai.tool.finished","tool":"工具名","ok":true}`；`ok` 为布尔值。只报告当前 CLI 已开放的工具，不回显参数、结果、上游调用 ID 或未知工具名。无论是否开启此选项，成功返回的最终 JSON 均含 `data.toolTraces`：本轮已开放工具按调用顺序列出 `tool`、与 GUI 共用的中文动作 `label` 及 `ok`（包含失败项，无工具时为空数组）。轨迹不写入历史，原 `toolsUsed` 字段保留 | 是 | 否（续聊需显式指定已保存账号） |
| `ai chat --account ID --continue PROMPT...` | 显式把该账号对话的可见文字作为上下文发给当前已配置的模型；不重发历史工具调用、原始结果、本地错误或系统提示。完成后将本轮问答追加到 GUI 同一份本机记录，`historySaved` 标明是否保存成功；不加 `--continue` 仍不读写对话历史。生成中按 Ctrl+C 会停止当前模型请求，返回 `cancelled`（退出码 130），不保存未完成的本轮；若只读工具正在运行，等该工具返回后停止，不再发起下一次调用 | 是 | 必须显式指定已保存账号；历史文字可能含个人信息 |
| `ai chat --guest [--continue] PROMPT...` | 不回落到当前已保存账号，不使用个人工具。只有显式加 `--continue` 才会将游客记录的可见文字发给模型，并在成功后追加完整的新问答；支持与账号续聊相同的进度与取消选项 | 是 | 否；与 `--account` 互斥 |
| `ai chat` 入口建议 | 共用 GUI 的 `open_page` 工具与首页目录；GUI 仍由用户点击按钮跳页，CLI 最终 JSON 的 `data.pageHints` 按服务去重返回 `serviceId`、`title`、`commands`（无建议时为空数组），`--human` 附命令用法。建议字段不进入历史，不按模型参数执行命令，不改变设置 | 建议查询离线；对话联网 | 否 |
| `ai chat` 设置提案 | `update_app_setting` 在 CLI 只走离线预览；模型传入的额外字段（含 `force`）不转发。最终 JSON 的 `data.settingProposals` 按规范键值去重，未提案时为空数组；`--human` 附单独确认命令。提案字段不写入历史；对话内无法确认或保存 | 提案离线；对话联网 | 否 |
| `ai chat` 能力降级 | 完成时 `data.degradations` 按发生顺序返回 `stream_unsupported`（改为非流式）或 `tools_unsupported`（改为不调用工具），未降级时为空数组；降级后请求仍失败则由 `error.details.degradations` 返回已发生的降级，保留原错误码且不回显上游错误。仅去除 `stream_options` 重试不计。`--human` 附与 GUI 共用的提示；提示不进入回复、模型上下文或历史 | 对话联网 | 否 |
| `ai chat --live-degradations PROMPT...` | 每次检测到流式或工具调用能力降级时，在重试前向 stderr 输出 `{"event":"ai.degradation","code":"stream_unsupported","message":"…"}`；原因码和提示来自 GUI 共用实现，不回显上游错误。默认不输出实时降级事件，不改变最终信封 | 是 | 否（续聊需显式指定已保存账号） |
| `ai chat` 常驻快照 | 遵循当前配置档的 `includeSnapshot` 开关。开启时，账号及游客对话都从 GUI 共用内核取得离线时间、当下学期、与其匹配的教学周及可选学期，并附入模型提示词；关闭时不附。假期不沿用上一学期的周次，内置校历无法支持周次时不猜。CLI 默认快照不读本机学籍身份，不改变既有个人工具、降级数据和历史访问规则 | 附入已配置模型的请求；快照本身离线计算 | 否 |
| `ai chat --account ID --with-student-context PROMPT...` | 仅本次允许将已核验的姓名、学院、专业、入学年级和班级加入常驻快照并发给当前模型。GUI 与 CLI 共用字段白名单和账号归属检查；缺缓存、损坏、归属不符时只带校历。不迁移旧数据，不联网补取，不把提示词直接写入输出或历史。未启用 `includeSnapshot` 时返回 `usage` | AI 请求联网；快照仅读已有账号缓存 | 必须显式指定已保存账号，不接受游客 |
| `ai chat --account ID --with-fallback-context PROMPT...` | 仅本次调用授权；配置关闭工具调用或供应商明确拒绝工具调用时，按与 GUI 共用的降级清单向当前模型提供所选账号的本机数据。默认降级发送范围不变；显式授权才额外提供可确认的本周课表、近期截止事项（也含未完成的逾期事项，不含备注）及综测摘要（不含手填原文、材料标识和明细）。缺少数据的分区跳过，不联网补取校园数据，不直接把预取数据写进命令结果或对话历史；与常驻快照开关无关 | AI 请求联网；预取仅使用本机数据 | 必须显式指定已保存账号，不接受游客 |
| `ai clear-history-preview (--account ID \| --guest) [--cached]` | 返回所选范围及 GUI 同源的清空确认标题、后果与按钮文案，不读取或删除对话；不接受 `--force` | 否 | 必须显式选择已保存账号或游客 |
| `ai clear-history (--account ID \| --guest) --force` | 与 GUI 共用删除逻辑，只清除所选范围的本机对话，不影响其他范围或 AI 配置。`history` 和清除相关命令的游客结果返回 `scope: "guest"`，账号结果仍返回 `account`。不联网；存储失败时返回 `unavailable` | 否；修改本机存储，不接受 `--cached` | 必须显式选择范围并用 `--force` 确认；清除无法恢复 |
| `settings [show|set KEY VALUE|reset KEY]` / `settings guid [status|set --stdin|clear --force]` | 查看或修改 GUI 共用的外观模式、五档主题强调色（`campusRed` / `blue` / `purple` / `stoneBlue` / `graphite`）、窗口与托盘偏好、主页布局、底部导航、我的校区、校历角标/人群显示、课表周末/网格线显示、上课提醒、首页作业倒计时格式、公共查询默认教学楼、AI 偏好、通知预警与学习通推送偏好；`reset KEY` 仅恢复五项 GUI 外观控件的单项默认值；平台 GUID 状态仅返回掩码，设置从 stdin 读取 JSON，清除需 `--force`；不输出密钥；系统通知由 GUI 调度 | 否 | 否 |
| `settings sections [SECTION_ID] [--cached]` | 离线按 GUI 原有顺序列出共用的设置分节 ID、中文标题及 CLI 用法；指定 ID 读取单节。每节含 `entries: [{kind, usage}]`（读、写或预览）和 `notInCli`（未开放的操作）。整页和单节均附 `pinnedProfile`：置顶「我的」卡片的同源文案，以及查看已缓存学籍、头像和账号的参数。仅列目录，不执行命令、不读取个人信息、不登录，不代表设置控件逐项等价 | 否 | 否 |
| `settings alerts-status [--account ID] [--cached]` | 只读本机预警偏好和同账号桌面账本。`enabled` 表示至少一项开启，`intervalMinutes` 表示配置周期；`status` 和 `statusText` 与 GUI 共用，全部关闭为 `disabled`，否则按是否有检查记录返回 `not_checked` / `checked`（不保证取数或投递成功）。关闭不抹去上次检查时间、结果与七类历史状态；不读 Android 原生账本，不执行检查或发送通知 | 否 | 是 |
| `settings calendar-display [--account ID] [--cached]` | 读取校历偏好与所选账号已核实归属的本机学籍（仅入学年、培养层次），返回实际学生分节、是否排除教职工专属事件及 GUI 同口径说明；层次未知时不过滤两个学生分节，放假和补课不受分节过滤影响。不联网、不切换当前账号 | 否 | 否 |
| `settings schedule-display [--account ID] [--cached]` | 读取三个课表显示偏好与 GUI 同口径的本学期周六、周日课程门数（原课表、按课程名去重，不计校历或个人调课）；`weekendVisibility` 是与 GUI 共用的显示规则说明：关闭周末显示仅收起所查看周次中没有课的对应列。只查选中账号，优先使用经学籍归属核验的教务序号，再查账号键；`ready` 可返回 0，`no_account` / `schedule_unavailable` 的门数为 `null`。不联网、不切换当前账号 | 否 | 否 |
| `settings default-building [--campus CODE]` / `settings default-building set CAMPUS_CODE BUILDING_CODE` / `settings default-building clear` | 浏览 GUI 同源的教务目录，并仅保存可唯一核对的校区和楼房组合；浏览与保存可用 `--account ID`，不切换当前账号。偏好是全局的；清除不联网 | 仅浏览和保存 | 仅浏览和保存 |
| `settings alerts-test-preview` | 离线返回 GUI「发送测试通知」按钮使用的同源标题与正文；只预览，不发送通知、不读写预警账本或开关 | 否 | 否 |
| `settings notice-push-test-preview [--cached]` | 离线返回 GUI「学习通推送」卡片使用的 Android 与 Windows 两套同源标题/正文；只预览，不联网、不发送通知、不读写学习通快照、账本或开关 | 否 | 否 |
| `settings class-reminder-plan [--account ID] [--cached]` | 与 Android GUI 共用课前提醒计算：使用本人课表缓存、作息表、本地调课与内置校历生成未来七天的预览，返回触发时间、上课时间和通知内容。缺资料与已计算但无提醒分开返回；不读写系统排期、不发送通知 | 否 | 计算需要；无账号时返回 `no_account`（关闭时返回 `disabled`） |
| `settings class-reminder-test-preview [--cached]` | 和 Android GUI 共用测试提醒的示例内容、延迟及显示时长；返回预计触发和撤下时刻及排期选项。不读取课表、不探测通知权限、不排期或发送 | 否 | 无需账号 |
| `settings class-reminder-guidance [MANUFACTURER] [--cached]` | 和 Android GUI 共用后台保护说明、按钮文案和手动设置路径；省略厂商名时使用通用说明，指定 HUAWEI / HONOR 时显示对应指引。不识别运行设备、不读取权限、不打开系统设置 | 否 | 无需账号 |
| `settings notice-push-status [--account ID] [--cached]` | 只读推送偏好和 GUI 同源桌面账本；与 GUI 共用当前状态和文案，即使关闭也保留上次检查、结果和冷却时间。新通知数不代表成功投递；不返回通知 ID，不联网、不轮询、不发通知，不读 Android 原生账本 | 否 | 是 |
| `settings ims-session [status|refresh] [--account ID]` | 本地教务会话状态（可无账号）/ 在线探活并按需续期（仅已保存账号）；不返回令牌 | 仅 refresh | 是 |
| `settings background` | 显式查看已保存的应用及历史开屏图片路径，并按 GUI 口径检查文件是否存在；`settings show` 另含遮罩、模糊和是否设图，不回传本机路径 | 否 | 否 |
| `capabilities --json` | 机器可读：协议、命令、首页入口与其他界面的覆盖状态；不打开数据目录 | 否 | 否 |
| `platforms [ims\|comprehensive\|data-center] [--cached]` | 离线列出 GUI 原生平台选择器及其菜单入口；返回的下一步命令参数只供调用者另行执行，不自动登录或取数 | 否 | 否 |
| `status` | 本地登录态/账号/缓存概览（`--probe` 才探活 CAS） | 否 | 否 |
| `accounts [list\|use\|rm]` | 与 GUI「账户」页共用本地账号卡读取：当前登录、可用登录动作、姓名首字或通用头像，区分读取错误和空列表。`use` 只改本地选择，不验证登录。`rm` 不清理 CAS/IMS 会话或缓存凭据；删除非当前账号不改变当前账号，删除当前账号后不自动选择其他账号 | 否 | 否 |
| `accounts sync-name [--account ID]` | 与 GUI 登录、切号及启动恢复共用内核。从教务刷新已保存账号的本人学籍，只有一卡通号归属可核实且姓名非空时才更新本机显示名；不切号、不输出姓名、不修改校方记录 | 是 | 须本机已有目标账号 |
| `avatar [show]` / `avatar export --output PATH` / `avatar set --file PATH` / `avatar clear --force` | 查看、导出、更换或移除 GUI 共用的本地账号头像；不读取学籍证件照，导出不覆盖已有文件 | 否 | 须本机已有目标账号 |
| `login` | 统一认证口令登录，按需在原会话使用短信或扫码完成 MFA，写回与 GUI 共用的登录态 | 是 | 否 |
| `login --saved --user ID [--mfa sms\|qr]` | 与 GUI「账户 → 登录」共用内核切换流程：先验证目标账号已有 CAS 会话，失效才用其已保存口令重登，需要 MFA 时使用所选方式，成功才切换；切换后按 GUI 同口径核验并尽力同步本机显示名，失败不撤销切换。返回 `reusedSession`，不输出凭据，不修改头像 | 是 | 须本机已有目标账号 |
| `auth-qr <cas\|wechat> --qr-out PATH [--timeout SECONDS]` | 导出 CAS 或微信扫码二维码并观察授权状态；共用内核二维码仓库，不覆盖文件，不建立应用登录态，手机确认后仍须按 GUI/CLI 登录流程完成认证 | 是 | 否 |
| `logout [--purge]` | 默认只清所选账号的教务会话与 TGC；`--purge` 另删该账号记录和缓存凭据，保留其他当前账号。若删除的是当前账号，则留空，不自动切换 | 否 | 是 |
| `grades [--term all\|year\|semester] [--academic-year YYYY] [--semester 1\|2\|stage2] [--programs major,minor,micro] [--raw] [--only-failed] [--sort COLUMN[:asc\|desc]] [--retake-json JSON] [--cached]` | 按 GUI 同口径筛选、排序，返回成绩明细、贡献值、推免加权与成绩页总览，可临时模拟重修 | 是 | 是 |
| `transcript info` / `transcript prefill [--account ID]` / `transcript types` / `transcript send --type ID --email ADDRESS` | 查投递、计分与验证说明；预览默认学号邮箱；查可申请的类型；显式将签章 PDF 投递到指定邮箱（不是本地导出） | `info` / `prefill` 否，`types` / `send` 是 | `info` / `prefill` 无需账号或 GUID；`types` / `send` 需本机平台 GUID |
| `weighted [--type 1..7] [--cached]` | 加权成绩与班级/专业/年级排名；类型 1 额外返回成绩页同口径人数、百分比及分母来源 | 默认是，离线模式否 | 是 |
| `schedule [--year N] [--term 0\|1] [--week N\|--date DATE\|--template] [--all] [--cached]` | 默认当前学期当前教学周；历史学期或开学前默认整学期模板；`--date` 与 GUI 共用日期选周（如 `10-02` 或 `2026-10-02`，省略年份可命中跨年学期），仅在当下学期有日期锚点时可用，不自动切换学期；`--template` 显式看模板，`--all` 含已调走/停课占位。周课表复用 GUI 的 `scheduleBoardColumns`，含实际日期、假期、补课取源与账号调课记录；在线优先实时校历 | 默认刷新；`--cached` 严格离线 | 是 |
| `schedule --with-editor [--week N\|--template] [--all] [--cached]` | JSON 每个课节附 `editor`，复用 GUI 点选预填：普通课节保留原课程号、教学班、星期、节次、教室与教师；已调走占位和移动后课节指向同一调课记录。模板预填当前教学周，未知用第 1 周。不触发保存；不加此开关不输出 `editor` | 沿用 `schedule`；`--cached` 严格离线 | 是 |
| `reschedules [list\|add\|edit ID\|delete ID] [--year N] [--term 0\|1\|2]` | 读取及维护 GUI 同源、按账号和学期隔离的本地调课/停课/补课记录；`list` 保留原有平铺记录，另返回 `currentWeek` 和 GUI 同序的 `groups.activeOrUpcoming` / `groups.expired`（记录 ID）。仅当教学周已知且单次调课周早于它才算过期；历史学期不借用当前周次。`add` / `edit` 用 `--record-json` 传完整记录；写入拒绝 `--cached`，业务校验由 GUI / CLI 共用应用用例执行 | 否 | 是 |
| `reschedules clear --account ID --year YEAR --term 0\|1\|2 --force` | 与 GUI 共用清空用例；仅清指定已保存账号的指定学期（含第二阶段），不联网、不修改教务课表；成功返回该学期和空记录列表。写入不接受 `--cached` | 否 | 是，必须显式指定 |
| `reschedules delete-preview ID [--cached]` / `reschedules clear-preview --account ID --year YEAR --term 0\|1\|2 [--cached]` | 与两个 GUI 删除入口及清空确认框共用文案。单条返回目标及其作用范围，区分移除额外补课和移除本地覆盖；清空返回指定学期的记录数。预览不修改记录、不认领旧版无账号账本 | 否 | 是；清空预览必须显式指定账号与学期 |
| `reschedules conflict-preview --record-json JSON [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 和 GUI 调课编辑器共用时段冲突判断与提示文案。只检查生效首周，不叠加校历；在叠加其他本地调课后排除该草稿 ID、已调走/停课的占位及相同非空课号，按课名与节次去重并最多提示三项。`checked` 以空数组表示已检查但未发现冲突；`schedule_unavailable`（缺课表缓存）或 `not_applicable`（停课）返回 `conflicts: null`。仅读已保存账号、所选学期的缓存与记录，不联网、不写入、不认领旧版无账号账本 | 否 | 是 |
| `reschedules extra-courses [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 与 GUI 补课编辑器共用原始课表候选：按原顺序、同名取首条，返回课程号、课程名、教学班和预填教师。不叠加本地调课或校历；仅读本机已保存账号和所选学期的课表缓存。缓存缺失时为 `schedule_unavailable`、`courses: null`，仍可用自定义课程。不联网、不保存补课记录 | 否 | 是 |
| `reschedules editor [ID \| [--week N] [--day monday..sunday --period N]] [--account ID] [--year YEAR] [--term 0\|1\|2] [--cached]` | 只读返回 GUI 同源的调课表单预填。无 ID 时为新建单次补课，默认当前教学周（不能确认则第 1 周），可用 `--week` 指定正在查看的周；同时传星期和节次复现点击课表空白格的预填，不检查该格是否空闲。有 ID 时返回所选账号和学期里的记录及可编辑字段，找不到返回 `unavailable`。不联网、不认领旧账本、不保存。课程候选另见 `extra-courses` | 否 | 是 |
| `today [--date] [--no-effects] [--all] [--cached]` | 按查询日期选学期和教学周；在线实时校历优先、失败回退内置，支持假期不排课、补课换课和本地调课。JSON 与人读输出均列当日事件及无课原因；默认只显示实际上课的课次，`--all` 含停课和已调走占位。`overview` 的今日课程卡与 GUI 一致，保留停课但排除已调走；`overview --date` 只影响这张卡。个人课表未取得时，聚合卡仍返回校历事件和来源，并保留课表错误；`courses`、`count` 与 `noClassReason` 为 `null`，不表示无课。独立 `today` 保持原有错误信封和退出码 | 是 | 是 |
| `live-class [--cached \| --prefer-cache]` | 上课实况窗：当前、下一节、全天课次、教学周与作息表、倒计时及上课进度；与 GUI 共用课次投影和实况状态机，可选同源课表缓存优先策略 | 是 | 是 |
| `student [--refresh] [--cached] [--full] [--profile-cards] [--with-data-center] [--show-sensitive --force]` | 学籍；`--full` 另含 GUI「我的」页的拼音、曾用名、培养/生源等字段及联系方式；`--profile-cards` 返回 GUI 同源的身份头部、头像形态和学籍卡片；`--with-data-center` 联网读取共同的字段合并视图和冲突，不接受离线参数；证件、家庭联系人、家庭经济及高考字段仅双确认后返回；银行账号及班主任电话还须核实相应来源的一卡通号；GUI 可见的两项证件照片文本字段也仅双确认并核实学籍归属后返回，不返回图片附件 | 视缓存及选项 | 是 |
| `terms` | 公共查询可选学年学期 | 是 | 是 |
| `timetable --kind …` | 教师/班级/教室/课程课表；`--kind` 支持帮助中的名称和原教务代码，不传默认 `klass`。格子包含 GUI 同源的大节序号 `periodIndex`、首行文字 `primaryText` 与拆分片段 `parts`。`--use-defaults` 默认用已发布学期；`--account-defaults` 同样默认用已发布学期，并可按 GUI 共用解析预填本班或教务校区，JSON 返回实际 `filters`。手动指定班级范围或教室校区时不混入账号预填；无匹配时不查更宽范围。班级培养层次默认本科 05，`--train-level CODE` 可覆盖，`--train-level=` 不限；候选见 `public-options train-levels` | 是 | 是 |
| `free-classroom rooms (--campus CODE 或 --use-defaults) [--query TEXT]` | 浏览校区教室目录；按 GUI 同口径搜索名称或类型，按楼房和楼层分组。返回教室码、名称、容量和类型，不查占用或学期；显式校区优先 | 是 | 是 |
| `free-classroom [--campus CODE] [--use-defaults] [--term CODE] [--week N] [--weekdays 1,3,5] [--periods 1-2,5,8-9]` | 按学期、教学周、星期和节次找空教室；校区级查询含无排课教室。时段结果的 `roomCode` 可传给 `--room` 接着查单间；没有唯一目录匹配则为 `null`。楼房查询的目录只补编号和容量，不加入其他教室；`roomDirectoryAvailable` 表示已取得非空目录。`--room CODE/NAME/ALIAS` 可列指定周及整学期固定空档。两种模式都与 GUI 共用报表判定：只有教务明确返回「没有记录」才把空报表视作无排课，无法识别的报表或报表请求失败不返回空闲。`--use-defaults` 默认用当前教学周，未指定学期时优先当前已发布学期，其次首个发布项；没有发布项就不查报表 | 是 | 是 |
| `free-time [--use-defaults]`（`--self`，或 `--classes CODE[,CODE]` 和/或 `--teachers CODE[,CODE]`） | 本人课表缓存/刷新，或一至六个班级和/或教师的空闲时段；班级支持 `--campus`、`--department`、`--major`；`--use-defaults` 使用当前教学周，公共查询未显式指定学期时使用 GUI 同口径已发布学期；`--self --cached` 不查教务发布列表。`occupancy` 的 `periods` 是每节占用对象数，同下标的 `ownersByPeriod` 是占用对象（`kind`、`name`、如有 `code`），与 GUI 网格共用计算；AI 工具只保留每节数量。`complete=false` 时只返回已知占用及 `unresolvedTargets`（`no_report` / `network_failed` / `auth_failed`），`free` 和 `freeCount` 均为 `null`；全部未取到时报错并将逐项状态放进 `error.details`。`meta.source` 标识实际来源 | 视模式 | 是 |
| `electricity [--records] [--cached]` | 宿舍剩余电量（+ 最近充值记录）；余额与首页共用 24 小时快照；在线按同一规则返回带符号的 `balanceChange` 与 `balanceChangeText`；无可比前值、不变或仅离线读取时为 `null`。记录查询失败或离线时，仍保留余额，`records` 和 `recordsTotal` 为 `null`，`recordsStatus` 区分错误与离线 | 视模式 | 是 |
| `electricity screen` | 复用电费详情页自动查询规则：先有本机记忆，无平台标识就查该房间；有平台标识则核对所选已保存账号后，余额和最近 20 条充值记录都查校方充值绑定房间。`rememberedRoom` 和 `displayedRoomLabel` 分别是本机记忆及 GUI 余额卡的宿舍名称；`roomId`、`roomSource` 和可选的 `roomDisplayName` 描述实际查询目标。校方确认未绑定时，GUI 保留本机记住房间并显示明确绑定入口；CLI 的 `binding_required` 错误含 `rememberedRoomId`（`stage=balance` 另含查询 `roomId`），供调用方展示同一目标。查询不会自动绑定；只有单独执行 `electricity bind ... --force` 才会写线上绑定。记录失败仍保留余额。缺本机记忆返回 `error.details.reason=no_remembered_room`；按 GUI 同源判据确认需绑定时返回 `binding_required`，`stage` 区分 `recharge_room` 和 `balance`。两种原因均保留 `unavailable` 与退出码 6。`balanceCard` 与 GUI 共用标题、数值、单位、显示宿舍和充值按钮标签；标签不保证可充值，不增加请求。不改绑定，不提交充值，不写首页快照；无离线模式 | 是 | 是 |
| `electricity records [--recharge-room] [--expect-room ROOM_ID] [--page N] [--record-count N]` | 独立分页读取充值记录，不依赖余额也不发起扣款。默认查同账号本机记住房间；`--recharge-room` 则核对本人平台身份后查询校方充值绑定房间，适合核对付款回执。`--expect-room` 核对当前目标，目标不同返回 `unavailable / room_changed`（退出码 6），不发起记录查询；该参数不能用来查任意指定房间。默认第 1 页、每页 20 条（1–100），无离线模式 | 是 | 是 |
| `electricity campuses / buildings [CAMPUS_ID] / floors BUILDING_ID / rooms FLOOR_ID` | 逐级读取宿舍目录，取得内部 ID 和房间编码。`campuses` 保留原目录并返回本机预选的 `defaultCampusId`（没有则为 `null`，该 ID 不保证出现在远端目录）；`buildings` 返回实际 `campusId` 并保留原始 `buildings` 顺序；`buildingGroups[].buildings` 与 GUI 共用系列分组、组内排序，额外提供楼栋简称 `displayName`。预选复用 GUI 规则：优先该账号本机记住房间的校区，其次「我的校区」。`buildings` 省略校区且无预选值时返回 `unavailable`，需显式选校区 | 是 | 否 |
| `electricity building-rooms BUILDING_ID` | 复用 GUI 选房页的整栋查询；`floors[].rooms` 按校方顺序保留全部楼层、房间 ID 与有值的房号，`roomCount` 不变。附加 `picker` 表示 GUI 的弹窗标题、副标题、实际可选楼层 ID 和无房提示；`--human` 也只展示可选楼层。纯读取，不改变本机或校方绑定；目录格式异常返回 `network_failed`，不把空响应或部分目录当成完整结果 | 是 | 否 |
| `electricity binding [--cached] / check ROOM_ID` / `check --recharge-room` | 查看本机记忆；或联网查指定房间电量。`--recharge-room` 先核验平台身份与所选本机账号一致，再查校方充值绑定房间；只读，不写绑定或余额快照，不提交充值 | 仅 `check` | 是 |
| `electricity select / bind CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID` | 校验完整目录路径；`select` 只记在本机；`bind` 更改所选已保存账号的线上绑定，须加 `--force`。两者都可加 `--with-room-reading` 按各自的 GUI 规则读回电量和充值记录 | 是 | 是 |
| `electricity bind --remembered-room ROOM_ID --force [--with-room-reading]` | 对齐 GUI 直接绑定已记住宿舍：先用 `electricity binding` 核对房间 ID；必须匹配所选已保存账号当前的本机记忆，不再遍历目录，不改写本机记忆 | 是 | 是 |
| `electricity bind-preview CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID` / `bind-preview --remembered-room ROOM_ID [--cached]` | 与正式绑定共用账号和目标房间核验，返回 `previewOnly`、账号、房间及 `roomSource`。不执行绑定、不修改本机记忆、不查询电量；正式绑定仍须 `--force` 并重新核对 | 目录核验联网；本机记忆可离线 | 是 |
| `electricity recharge-channels` | 独立读取 GUI 同源的已知渠道、顺序和可用状态，不查平台标识或房间，不创建订单或扣款；响应格式异常不冒充空目录 | 是 | 否 |
| `electricity recharge-options` | 查询当前账号的校方绑定房间、充值金额限制、GUI 快选档位和实际预选金额（`defaultQuickAmountYuan`），以及已知渠道的可用状态，不提交扣款 | 是 | 是 |
| `electricity recharge-preview ROOM_ID --amount YUAN` | 复用正式扣款的预检，核对本人账号、校方绑定房间、房间充值下限及唯一受支持的校园卡渠道。返回核实的房间、拟扣款金额和方式，以及与 GUI 共用的 `confirmation`（标题、扣款说明、确认按钮文案）；不创建订单、不扣款，正式支付仍须单独确认并重新核对 | 是 | 是 |
| `electricity campus-card ROOM_ID --amount YUAN --force [--with-room-reading]` | 从本机已保存账号的校园卡直接充值校方绑定房间；房间、账号、金额下限和唯一校园卡渠道全部在线核验后单次提交，不自动重试。可选在受理后只读查询同一房间。回执异常返回 `outcome_unknown`，先核对校园卡流水与充值记录 | 是 | 是 |
| `overview [--date YYYY-MM-DD] [--cached \| --refresh]` | 一次汇总首页今日课程、校历、电费、网费余额、校园网流量、成绩、作业、排名与志愿累计/本学年/上一学年时长；每张卡独立返回 `ok` / `error` / `unavailable`。未登录时只读内置校历和指定日事件（`meta.source=bundled`），个人卡片标记 `unavailable/not_logged_in`，不读取个人数据也不联网。志愿卡与 GUI 共用 AppKernel 的活动读取及校历学年统计，学年日期未知时两学年时长返回 null。网费余额卡不读取或嵌套宿舍电费；无余额或离线无快照时是 `unavailable`，使用 GUI 同源网费快照时 `meta.source=cache`，保留 `data.fetchedAt` 与已有 `data.refreshError`。校园网流量刷新失败时，只回退到同账号、同平台标识、24 小时内且仍在账期的快照，并返回原保存时间和 `meta.refreshError`；独立 `network usage` 在线失败仍返回错误；离线模式严格不联网，志愿与排名读取同账号 24 小时内的快照（志愿另校验学年，排名只读类型 1），缺失时各自返回 `unavailable` 和 `cache_miss`；`--refresh` 额外刷新学习通作业，不可与离线参数并用 | 视模式 | 仅个人卡片需要 |
| `net-fee [--cached]` | 网费余额、与上次成功余额的变化量（`balanceChange`，元；无变化或缓存不可得时为 null）与近期充值记录；GUI / CLI 共用双源汇总及 24 小时缓存。`recordsSection` 投影与 GUI 共用；分区含标题、更新提示及成功变空时的空态，`--human` 同时列出格式化记录行。畸形成功响应不视为无记录、不会覆盖上次快照。`recordsChanged` 对齐 GUI：同账号、同 GUID、同源快照比较，记录从有到无也可为 true；首次读取、未变化、离线或刷新回退时为 false。`--cached` 严格只读该账号和 GUID 对应快照 | 视模式 | 是 |
| `net-fee docs [faq\|notice] [--cached]` | 不带文档名时列出与 GUI「充值问题」区同源的两个入口、说明和后续命令，不请求正文；指定文档时复用 GUI 的原文解析、阅读文案和最近成功快照，支持 `--human` 直接阅读 | 指定文档且未用 `--cached` 时联网 | 否 |
| `net-fee recharge-options [--cached]` | 离线读取网费页充值表单的常用金额、目标余额档位、默认金额和支付方式；这是内置选项，不代表实时渠道状态 | 否 | 否 |
| `net-fee recharge-preview USER (--amount YUAN [--balance YUAN] \| --target YUAN --balance YUAN) [--payment-method card\|weixin] [--own-network-account OWN_USER \| --use-cached-network-account \| --verify-network-account] [--cached]` | 共用 GUI 的账号格式、金额校验、目标余额差额和充值后余额估算；显式提供余额时返回 `balanceBeforeYuan` 和 `estimatedBalanceAfterYuan`。校园卡返回拟扣款确认说明；微信可按所选来源比对，代充返回 GUI 同源确认。仅显式实时核验时联网；始终不创建订单、不扣款 | 仅实时核验时联网 | 取快照需选定本地账号；实时核验另需本人平台标识 |
| `net-fee checkout USER --amount YUAN --qr-out PATH --force [--own-network-account OWN_USER \| --use-cached-network-account \| --verify-network-account] [--confirm-other-recipient] [--wait-seconds 1..600 \| --interactive]` | 微信扫码：显式确认后向校方提交一次，导出该笔订单的 JPG；按选定依据判为代充时须独立确认。可在同次调用中自动轮询，或交互查单和补导。不覆盖文件、不自动付款、不保存会话 | 是 | 同预览 |
| `net-fee checkout USER --amount YUAN --qr-inline --json --force [--own-network-account OWN_USER \| --use-cached-network-account \| --verify-network-account] [--confirm-other-recipient] [--with-wechat-link]` | 微信扫码：使用同一确认规则，提交一次并返回该笔订单的付款码 JPEG，可显式取同一个码的微信付款链接，不写二维码文件、不查单、不自动付款 | 是 | 同预览 |
| `net-fee web-pay USER --amount YUAN [--open] [--cached]` | 与 GUI 的备用入口共用账号、金额校验和校方网页地址（`paymentPageUrl` 含用户显式提供的上网账号及预填金额，不含会话凭据）。默认只生成链接；显式 `--open` 才交给系统浏览器打开，打开后由用户在网页操作。CLI 不提交订单、不自动支付。上一笔结果不明时先核对，不要重复下单 | 仅 `--open` | 否 |
| `net-fee campus-card USER --amount YUAN --force [--with-reading]` | 校园卡直接扣款：须选择本机已保存的账号，且收款账号与校方实时计费账号均匹配；只提交一次，不自动重试，回执不明时先核对充值记录。显式加 `--with-reading` 可在校方确认扣款后读回同一账号的余额和充值记录；读取失败或超时仍保留已确认的扣款回执 | 是 | 是 |
| `network [overview\|usage\|bills\|payments\|sessions\|history\|records\|devices\|plans\|operations\|stop-logs\|reopen-logs\|package-logs\|package-options]` | 本人校园网概览、周期用量、年度账单、充值、在线会话、近期/区间上网记录、绑定设备、资费、业务办理/报停/复通/套餐记录及可选套餐；`records` 支持 `--from YYYY-MM-DD --to YYYY-MM-DD`（默认近一年）；`usage` 返回套餐名、已用时长、周期流量及与上次成功快照的变化文案，`--cached` 返回该账号当前周期的首页同源快照与保存时间，不联网。省略密码、证件号、MAC/IP、设备会话标识、终端/备注、内部 ID 与 csrfToken 等敏感信息 | 视模式 | 需本地保存账号及本人平台标识 |
| `network device-screen [--show-sensitive --force]` | 对应 GUI「我的设备」。`online`（当前在线）和 `bound`（已绑定）各自返回 `ok`、`empty` 或 `error`；读取失败不当作空列表，也不丢弃另一分区。列表与 `sessions` / `devices` 复用内核及 CLI 投影，`key` 可用于下线或解绑。本命令只读，默认不返回 IP/MAC；只在核验本人且同时指定两个参数时返回。不输出原始会话号；账号不匹配时整个命令拒绝返回 | 联网 | 需本地保存账号及本人平台标识 |
| `network disconnect-preview SESSION_KEY` / `network unbind-preview DEVICE_KEY` | 只读核验目标仍存在且唯一，返回选中 key、终端类型、登录时间及 GUI 共用的确认标题、按钮文案和后果；不读取解绑凭据、不发业务写入、不输出 IP/MAC 或上游会话号。过期或歧义返回 `unavailable`，列表读取或解析失败不作空结果。实际 `disconnect` / `unbind` 仍要求 `--force`，并在提交前重新核验 | 联网 | 需本地保存账号、本人平台标识及相应列表的 key |
| `network service-logs [--show-sensitive --force]` | 对应 GUI 校园网「账号服务 → 办理记录」。`stop`、`reopen`、`package` 分别返回 `ok`、`empty` 或 `error`；单区取数失败不丢弃其他结果。复用三个原有子命令的查询与字段，联网核验本人且同时指定两个参数才返回备注或复通说明；账号不匹配时拒绝整个命令 | 联网 | 需本地保存账号及本人平台标识 |
| `network services [--account ID]` | 对应 GUI 校园网「账号服务」页签。从同一内核读取本人状态、余额、套餐、计费方式和周期，不更新流量快照、不办理业务。账号卡读取失败时 `account.status=error`，仍返回 GUI 同源的办理说明；账号不匹配时拒绝整个命令。`actions[].enabled` 只表示 GUI 是否提供入口，不代表校方确认该账号可办理；运营商绑定为 false，无提交命令。另两个页签分别由 `network plans`、`network service-logs` 读取 | 联网 | 需本地保存账号及本人平台标识 |
| `network profile [--show-password --force]` | 从 GUI 同一内核方法读取本人上网账号、姓名、掩码证件号、套餐、计费周期和在线设备限额；不更新流量快照。上网密码默认掩码，同时指定两个参数才在结果中输出明文。不返回完整证件号、联系字段或会话凭据；账号不匹配时不返回资料 | 联网 | 需本地保存账号及本人平台标识 |
| `network stop-logs\|reopen-logs\|package-logs --show-sensitive --force` | 联网核验本人后，报停与套餐记录附 GUI 可见备注 `memo`，复通记录附 GUI 同源说明 `description`；不返回管理员或对象 ID，不新增单独的原始状态字段。默认结果不变；不允许离线披露 | 联网 | 需本地保存账号及本人平台标识 |
| `network reserve-package PLAN_NAME --plan-ref REF --force` | 从 `package-options` 取完整且唯一的套餐名和对应 `planRef`。GUI / CLI 共用内核：同一会话核验账号、重读并核对确认的套餐，只提交一次，以新增套餐变更记录确认。结果为 `outcome_unknown` 时先查 `package-logs`，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `network disconnect SESSION_KEY --force` / `network unbind DEVICE_KEY --force` | 从 `sessions` / `devices` 取 `key`；不接收裸会话 ID 或 MAC。GUI / CLI 共用内核：在同一已核验会话重新定位唯一目标，只发送一次，再从完整列表确认目标已消失。结果为 `outcome_unknown` 时先重新查询，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `network change-password --stdin --force` | 从管道或重定向读取一行 UTF-8 JSON，字段为 `oldPassword`、`newPassword`。不接受命令行密码，不回显密码、凭据或原始回执。与 GUI 共用核验和单次提交；明确受理时返回 `accepted`，不代表已独立验证新密码。若返回 `outcome_unknown`，先通过校园网认证页面核对，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| network update-profile --stdin --force | 从标准输入读取一行 JSON，必须显式提供 phone、email、address、company 四个字符串；留空写成空字符串，拒绝缺键、null 或仅含空白的值。命令行参数不接收个人资料值，输出不回显个人资料。写入前核验本人账号与页面校验码，发送后结果不明返回 outcome_unknown，应先到校园网账号设置页核对 | 联网 | 需本地保存账号及本人平台标识 |
| `network status-options [--cached]` | 离线返回 GUI 确认框同源的报停与复通效果、立即/预约选项及是否需要日期。不查询账号、不发请求，不判定该账号是否能办 | 否 | 不需要 |
| `network reopen-options [--cached]` | 离线返回 GUI 日期选择器共用的预约复通窗口 `earliestDate`、`latestDate`：本机日期的明天至第 90 天（含起止日）。不验证账号状态或学校是否会受理 | 否 | 不需要 |
| `network stop-preview now\|scheduled`、`network reopen-preview now\|scheduled` | 核对选定方式及 GUI 同源的办理效果；预约复通必传 `--date YYYY-MM-DD`，使用与正式复通和 GUI 日期选择器相同的窗口。支持 `--cached` / `--human`；不查询账号资格、不提交、不接受 `--force` | 否 | 不需要 |
| `network stop now\|scheduled --force`、`network reopen now --force`、`network reopen scheduled --date YYYY-MM-DD --force` | 立即办理回查同一账号的状态确实改变才返回 `effective`；预约只在明确受理时返回 `accepted`，不代表已生效。日期超出 `reopen-options` 的共用窗口时，不发出办理请求。结果为 `outcome_unknown` 时查看概览和办理记录，不要重复提交 | 联网 | 需本地保存账号及本人平台标识 |
| `mail [--show-password]` | 本人邮箱地址与学校下发的初始密码，并返回 GUI 同屏展示的邮箱说明；默认掩码，显式 `--show-password` 才返回明文 | 是 | 是 |
| `mail info [--cached]` | 与 GUI 共用的邮箱说明；返回 Web 主机、校园网限制和初始密码的含义，不读取账号或密码 | 否 | 否 |
| `leave list [--page N]` / `detail INSTANCE_ID [--with-approvals]` / `approvals INSTANCE_ID` / `proof INSTANCE_ID --output PATH` | 查询本人请假及审批。列表默认第 1 页，每次只查指定页，返回 `pagination`（页码、每页 10 条、服务端总条数及是否有下一页）；服务端报告为零条时第一页是合法空页，超出总页数、回包页码不符或分页数据异常时返回 `network_failed`，不报空列表。详情可选附带 GUI 同源的审批时间线；通过审批可导出 GUI 同源的校方签章 PDF 原件（默认）或 300 DPI PNG，不覆盖已有文件。普通导出不回显校方下载地址 | 只读联网 | 账号、平台 GUID；PNG 另需本地 PDFium |
| `leave proof-link INSTANCE_ID --show-sensitive --force` | 对应 GUI 的「复制下载地址」：核验记录归属并取得签章 PDF 后，返回 `sourceUrl`、`fileName`、`mimeType`；地址含姓名和学号，不写文件、不打开浏览器 | 只读联网 | 账号、平台 GUID；两项确认缺一不可 |
| `leave list` 的 `items[].display` | 保留原始字段，另提供与 GUI 列表卡片一致的 `title`、`status` 和 `subtitle`。请假标题为空时回退到流程名称；副标题由本地时间（分钟精度）和校方返回的节点组成。「已结束」表示流程结束，不等于审批同意 | 同 `leave list` | 同 `leave list` |
| `leave list --human` / `items[].detailArgv` | 文本输出使用 GUI 卡片的标题、状态及副标题。合法空页显示「暂无请假记录」，JSON 同时提供 `emptyState.message`。每条 `detailArgv` 可直接读取该申请的详情，列出记录时不会自动查详情。如需沿用显式账号，将 `--account ID` 放在参数里的 `--` 之前 | 同 `leave list` | 同 `leave list` |
| `leave flowchart [--cached]` | 读取 GUI 同源的内置审批流程图（节点和有向连线）；原图未标出分流判断条件，不预测某次申请的实时审批路径 | 离线只读（`meta.source: bundled`） | 无需账号及平台 GUID |
| `leave draft show` / `save --values FILE` / `clear --force` / `preview [--values FILE] [--prefill FILE] [--approver USERNAME] [--show-sensitive]` | GUI 共用的按账号草稿；预览复用校方默认值和表单校验，唯一候选默认预选，多候选可显式指定班主任。表单有效且班主任唯一确定时才返回 GUI 同源的确认摘要。预览不保存、不上传、不提交，申请人电话默认隐藏，确认摘要始终不含电话字段或材料引用 | 本地读写；预览联网 | 账号；预览另需平台 GUID |
| `leave compress --file PATH --output IMAGE.jpg --max-bytes N [--cached]` | 用 GUI 同源的压缩算法按指定上限导出 JPEG，返回路径、尺寸和字节数；不上传、不改草稿、不覆盖文件 | 离线，只写指定的新文件 | 无需账号或平台 GUID |
| `leave draft upload --file PATH --force` / `attachment --output PATH` / `leave submit --approver USERNAME --force [--values FILE] [--prefill FILE]` | 从文件上传材料到现有草稿；下载草稿材料（不覆盖）；显式指定本次校方候选并确认提交。提交成功才清草稿，结果不明先查列表，不得自动重试 | 联网 | 账号、平台 GUID |
| `leave draft detach --force [--account ID]` | 只移除所选账号本机草稿的材料引用，保留其余表单字段；不删除校方文件、不提交申请。没有材料或草稿时返回 `removed: false`，不写入。不接受 `--cached`（该标志只读） | 否 | 账号，无需平台 GUID |
| `data-center <overview [--show-sensitive]|peers|peer-list RELATION [--query TEXT]|peer-count|related-counts|extra|pages|page|basic-info|my-fields>` | GUI 数据中心的个人概览、关系数据、扩展模块与子页面；概览班主任电话默认脱敏，仅 overview 显式 `--show-sensitive` 才显示；基础信息/子页面敏感字段始终省略 | 是 | 是 |
| `data-center relogin [--account ID]` | 与 GUI「重新登录」共用会话续签，清除并换取指定账号的数据中心会话，不切换当前账号，不输出凭证 | 是 | 是；不接受离线标志 |
| `data-center screen` | 一次读取数据中心首页四区：概览、子页面目录、补充模块、关系卡。保留可用分区，子页目录附可另行执行的 `argv`；不返回关系名单，不开放敏感字段开关 | 是 | 是；需联网 |
| `data-center relations` | GUI 关系卡的排序、同班／舍友合并人数、数据来源及同年级占比。每条 `items[].rosterArgv` 指向对应的 `peer-list`，沿用同一账号可另行读取名单并按 `--query` 筛选。查询关系卡不会输出名单条目 | 是 | 是；需联网 |
| `data-center related-counts` | 并行读取「校内关系」与「相关人员」的原始计数，不拉名单；仅一组失败时保留另一组，失败组为 `null` 并列入 `unavailableSources`；两组都失败仍返回错误。组内保留旧语义：`0` 是确认为零，`-1` 是该维度未取到 | 是 | 是；需联网 |
| `data-center page PAGE_KEY` | 子页展示摘要（来源、模块数、指标数、明细表数、空态及块可见性）；`emptyReason` 为 `no-blocks`（没有可展示模块）、`no-data`（模块均无可展示内容）或 `null`；每块返回展示标题及已取回／GUI 展示／GUI 省略的行数。`rowCells` 按展示顺序保留同名列，原 `rows` 不变，两者均保留所有已取回的行并沿用敏感字段过滤 | 是 | 是；需联网 |
| `curriculum colleges` / `curriculum majors --year YYYY --college-code CODE` | 年级、学院与专业目录；两个子命令均支持 `--cached`、`--refresh` | 视缓存 | 是 |
| `curriculum [--year YYYY --college-code CODE --major-code CODE] [--cached] [--refresh] [--with-terms] [--with-practice] [--query TEXT] [--group category\|term\|flat] [--filter all\|compulsory\|elective\|core]` | 默认本专业，也可显式选择；含完整理论课程详情，`browse` 复用 GUI 搜索 / 快筛 / 分组；按学期分组自动读取学期侧表，可合并实践环节与重叠项数 | 视缓存 | 是 |
| `teaching-plan [--theory-only \| --practice-only]` | 本人主修教学进度计划表；默认同时返回理论课程与实践环节，筛选项互斥。仅有表头或无课程内容时返回 GUI 同源的 `emptyState`（`reason: no_course_content`），JSON 保留全部单元格坐标，终端显示无内容提示；无法识别的报表仍报错 | 是 | 是 |
| `practice-curriculum [--year YYYY --college-code CODE --major-code CODE] [--cached \| --refresh] [--query TEXT] [--group category\|term\|flat] [--filter all\|compulsory\|elective\|core]` | 默认本专业，也可显式选择；返回实践明细、类别学分与同 GUI 口径的 `browse`（必修筛选下保留，选修 / 主干筛选下筛空） | 视缓存 | 是 |
| `course-selection [result\|all\|cancelled\|session\|quota\|scopes\|departments\|grade-majors\|optional\|sections\|timetable\|expansion\|submit\|drop]` | 本学期 / 入学以来结果、被取消课程、选课轮次与额度、课程范围/院系/年级专业选项、可选课程及教学班；`optional` 支持 `--channel plan\|cross-grade`、`--scope`、`--department`、`--njzy`、`--keyword`、`--vacancy` 和客户端 `--category-key` / `--attribute`；加 `--with-credit-targets` 读取本人毕业学分报告，返回 `creditGap`、`creditTargetsReady` 及逐门 `creditTarget`，与 GUI 共用缺口和标签判定。依据不齐时仍返回课程列表，不贴标签，缺口数字为 `null`；不加参数不额外取报告。`sections` 用 `--internal-code` 读教学班；`timetable` 与 `expansion` 读取开课课表和扩容审核列表；`submit` / `drop` 均须 `--force` 显式确认，并由 GUI / CLI 共用用例做写前核验与写后对账；扩容申请仍须在教务网页操作 | 是 | 是 |
| `graduation [--cached]` | 毕业学分进度、差额与逐门课；必修、实践、选修卡复用 GUI 的完成门数与进度比例，包含实践方案标识和选修分项计入/溢出学分；`compulsory.pending` 返回「查看还差几门」的课程清单、挂科/在修/未修文案及标称学分合计（区别于 `remaining`）；缺少培养方案时为 `null`，必修全修完时清单为空。三路资料不齐时返回 `ready:false` 与 `missing`；离线复用同账号要求表快照。`requirementsStatus` / `requirementsNotice` 区分空表、缓存缺失或损坏、读取失败；挂科警示与 GUI 同源，不影响其他分项 | 视模式 | 是 |
| `course-selection credit-gap [--cached]` | 单独读取选课页「毕业学分缺口」卡及明细，不进入选课轮次。复用 `optional --with-credit-targets` 的 `creditGap` 结构，含各项要求、课程池门数与学分、未修必修课及其学分合计。离线只读同账号的成绩和要求表快照及本地培养方案；依据不足时 `ready:false`、`remaining:null` | 视模式 | 是 |
| `rules [list\|search\|read\|original]` | 校规版本目录、全文检索、结构化正文及 PDF 原件定位（完全离线） | 否 | 否 |
| `rules outline DOC_ID [--human]` | 返回 GUI 阅读器的跳转目录、版本、所属通知与附件关系。与完整 `rules read DOC_ID` 一样，通过 `originalActions` 返回打开和预览原件的参数，沿用显式的 `--assets-dir`。人读目录也显示对应 GUI「原件」按钮的打开命令。执行原件命令时才检查 PDF；无目录项时提示读全文 | 否 | 否 |
| `rules read DOC_ID --block-index N [--human]` | N 是该文档 `outline` 项的 `blockIndex`（从 0 起，不是目录序号）。只返回所选章节（止于下一章前）或单张分类表，JSON 的 `selection` 标明目标，`blocks` 保留合并单元格。不按同名标题猜测；非目录位置返回 `usage` | 否 | 否 |
| `wiki [list\|search\|read\|image]` | 校园百科目录、标题及正文搜索、搜索 JSON 的 `titleHits[].location` 和 `display` 复用 GUI 的标题位置（无可显示位置时为空字符串）、空态、下一步建议和缺页提示；原始 Markdown、GUI 同源正文块及出处、按页内序号定位随包图片；`image --preview --json` 离线返回单张 WebP 的 `mimeType` 和 `base64`（最多 4 MiB），不返回本机路径 | 否 | 否 |
| `sites [list\|favorite\|unfavorite\|open]` | 网站目录、筛选计数、空态和 GUI 共用的全局收藏；`open` 仅允许精确匹配目录 URL 并交给系统浏览器。`--cached` / `--no-refresh` 下 `open` 返回 `cache_miss`，只查地址可用 `sites list --cached` | 目录和收藏不联网；浏览器由系统访问目标站点 | 否 |
| `campus [list\|set ID\|clear\|hint\|sync]` | 校区地址、邮编和 GUI 共用的「我的校区」偏好。`hint` 在线读取当前账号的数据中心校区和冲突状态，不修改偏好；`sync` 只补齐空设置，不覆盖已有偏好；`list` 不联网 | `hint`、`sync` | `hint`、`sync` |
| `campus-map [list\|vector [CAMPUS_ID]\|official MAP_ID]` | 校区目录、随包经纬度矢量数据与 OSM 署名、官网原图的本地绝对路径。`list` 返回 `myCampus`、`defaultVectorCampus`，相关官网原图置顶并标记 `isMyCampus`；`vector` 不传 ID 时与 GUI 一样默认「我的校区」，未设置则用蛟桥园，显式 ID 优先。`labelCandidates` 是 GUI 排版候选（`name`、WGS84 `lon` / `lat`、`priority`，优先级降序、同级按资源顺序），不代表当前屏幕可见；原始 `label` 图层不变 | 否 | 否 |
| `campus-map building-at CAMPUS_ID --lon LONGITUDE --lat LATITUDE` | 按 WGS84 经纬度查询随包矢量图，复用 GUI 点击建筑的命中规则；重叠时取面积最小的建筑。返回名称、类别与地图署名；`building: null` 仅表示随包地图未命中，不代表实地无建筑 | 否 | 否 |
| `campus-map style [--system-brightness light\|dark]` | 离线读取地图偏好，返回与 GUI 同源的当前风格、跟随 / 固定状态及切换目标；不写设置 | 否 | 否 |
| `volunteer [--account ID]` / `volunteer export --output PATH [--account ID]` | 本人志愿活动记录、累计认定时长、分数与各档位达标状态；`progressFraction` 与 `activityTimeText` 复用 GUI 口径（比例 0–1，日期未取得是空串）；成功读取的空列表附 `emptyState.reason=no_activities` 与 GUI 同文案；缺失表格或无法识别数据行作为读取失败，不伪装为空；导出遇到已确认的空列表与 GUI 同样拒绝并提示；否则原样下载学校认定登记表到指定路径，不覆盖已有文件 | 是 | 是 |
| `second-class [--account ID] [--show-sensitive --force]` | 本人第二课堂成绩单、学分预警；总进度及各板块 `progressFraction` 与 GUI 共用（0–1，无有效要求时为 null）。保留原始数值和状态，另返回与 GUI 共用的总进度文案、各板块要求与达标标签，以及记录的年份/累计标记、加分文案和记录区说明。没有达标要求的板块 `statusText` 为 `null`。成绩单抬头默认省略，仅在双确认且学号匹配所选账号时返回 GUI 可见的姓名、学号、班级、专业及学院；学号不匹配返回 `unavailable` | 是 | 是 |
| `competition [applications\|application-detail ID\|application-award ID\|games\|awards GAME_ID\|publicity\|publicity-detail ID]` | 本人申请列表、详情与加分，全校公示列表/详情，比赛目录及可选奖项；两种列表均可加 `--with-awards`；只读 | 是 | 是 |
| `competition (application-detail\|publicity-detail) ID --open-attachment N` | 沿用对应列表的页码和筛选条件核对记录，再按详情 `attachments` 从 1 开始的序号，把一个有效的 SSP 证书交给系统浏览器。不导出、不传递应用会话 | 是 | 是 |
| `competition delete-preview ID --year YEAR --name EXACT_NAME [--account ID]` | 只读核对本人申请，返回具体比赛和 GUI 同源的删除确认文案；不接受 `--force` | 是 | 是 |
| `competition delete ID --year YEAR --name EXACT_NAME --force [--account ID]` | 显式确认删除本人申请；写前核对目标、写后核对列表；不自动重发 | 是 | 是 |
| `competition members (--name NAME\|--student-id ID) [--page N] [--account ID]` | 查询团队成员，可同时按姓名和学号筛选；返回内部成员 ID 和学号 | 是 | 是 |
| `competition applicant [--account ID]` | 与 GUI「加自己」共用本人身份核验，返回团队成员资料；只读 | 是 | 是 |
| `competition apply-preview --values FILE [--account ID]` | 校验个人或团队草稿，返回参考分、团队顺序及附件数；不上传或提交 | 是 | 是 |
| `competition apply --values FILE --force [--account ID]` | 提交本人个人或团队申请；与 GUI 共用奖项、成员与证书校验，写后核对本人申请 | 是 | 是 |
| `competition-award [--range PRESET 或 --from YYYY-MM-DD --to YYYY-MM-DD] [--team-total] [--account ID] [--cached]` | 离线读取 GUI 共用的竞赛奖励报告、材料自动带入、奖励标准、赛事目录和计入原因；默认团队奖金按人均展示 | 否 | 需本地保存账号 |
| `competition-award ranges [--cached]` | 列出与 GUI 同序的日期预设、标签及当前起止日期；`id` 可直接传给报告的 `--range`，「全部」的 `range` 为 `null`，表示不筛日期 | 否 | 无需账号 |
| `competition-award catalog [KEYWORD] [--cached]` | 搜索竞赛目录，返回原文 ID 和可用于预览或登记的预填 `draft` | 否 | 不需账号 |
| `competition-award record remove-preview ID` · `coefficient remove-preview NAME` | 离线预览与 GUI 同源的删除确认说明，分别适用于本人手填记录和已保存的赛事系数，预览不写账本 | 否 | 需本地保存账号 |
| `competition-award record preview --values FILE [--cached]` | 按与 GUI 登记表单相同的口径测算单条草稿，返回团队总额和个人金额 | 否 | 不需账号，不写账本 |
| `recommendation [--account ID] [--cached]` | 推免主干/非主干加权、附加分、材料自动带入、逐条计入原因及规则目录 | 否 | 需本地保存账号 |
| `recommendation catalog [KEYWORD] [--category CATEGORY] [--cached]` | 与 GUI 加分登记表单共用搜索，返回规则原文 ID 和可编辑的条目草稿；类别为 contest、patent、copyright、honor、research | 否 | 不需账号 |
| `recommendation record remove-preview ID [--cached]` | 离线预览本人手填加分项的删除确认说明，与 GUI 共用文案，预览不写账本 | 否 | 需本地保存账号 |
| `recommendation record` / `competition-award record`：`add --values FILE`、`edit ID --values FILE`、`remove ID --force` | 离线维护与 GUI 共用的手填记录；删除前另需显式 `--force`；写入不接受 `--cached` / `--no-refresh` | 否 | 需本地保存账号 |
| `<competition-award\|recommendation> material <exclude\|restore> MATERIAL_ID [--account ID]` | 忽略或恢复该页从材料库自动带入的记录，不修改原材料 | 否 | 需本地保存账号；写入不接受 `--cached` |
| `competition-award coefficient set NAME FACTOR [--account ID]` / `competition-award coefficient remove NAME --force [--account ID]` | 设置或移除赛事经验系数；移除前另需显式 `--force` | 否 | 需本地保存账号；写入不接受 `--cached` |
| `jh-read [--account ID] [--show-sensitive --force] [--human]` | 单独读取本人学工平台加分记录，按完整学号过滤同名结果。JSON 保留原字段及 GUI 共用的 `bonusLabel`、`entryLearningLabel`、`borrowQualifiedLabel`；`--human` 区分「未录入」与「否」，无本人记录时显示 GUI 的空态说明。姓名、学号、学院和班级须双重确认；已生成详单时返回 `hasDetail: true`，不返回详单 ID | 是 | 是 |
| `jh-read screen [--account ID] [--show-sensitive --force] [--cached]` | 一次读取蛟湖阅读页的 `progress`、`rules` 和 `ssp`；规则与进度复用 `read-credit` 投影，SSP 与 `jh-read` 投影相同。身份字段须双重确认；仓库按完整学号过滤同名记录。各区独立返回 `status`：`ok` 有数据、`empty` 为 SSP 成功但无本人记录、`error` 为读取失败、`unavailable` 为离线或本机账号资料不足。HTTP 200 但缺少考核表或表体时，两端都判为读取失败；CLI 返回 `network_failed`，不将其当作空表。单区失败不改变整页成功信封；缺账号或离线不做网络请求，只返回规则，并为两个在线区块返回 `not_logged_in` 或 `cache_miss` | 有本机账号且未指定 `--cached` 时联网 | 规则无需账号 |
| `read-credit [score\|progress] [--account ID]` | 阅读学分平台总览、GUI 同源四部分实际进度；进度由 AppKernel 共用聚合。进度条另返回实际比例及文案、平台生效比例及文案。平台已认定该部分达标时，各条 `effectiveRemoteRatio` 为 1、`effectiveRemoteText` 为「已完成」，不改写原始计数或计数达标标记；没有平台计数也未认定时，两字段为 null。进度总卡的 `creditDescription`、`progressNote`、`cultureNote` 与 GUI 同源，`jh-read screen` 复用同一投影；人读输出不为文化活动判定四部分完成状态，平台认定完成但无计数时仍显示「平台 已完成」 | 是 | 需本地保存账号 |
| `read-credit detail KIND [--account ID] [--show-sensitive --force]` | 四类实时明细；`summary` 返回记录条数和 GUI 同口径的页首统计，`highlights` 返回 GUI 页首文案，`records` 返回 GUI 同源的记录标题及格式化字段。`headers` / `rows` 仍保留原始表头及数值，身份列不进入原表或记录；身份卡须双重确认。核验优先使用“一卡通号”，缺失时才回退“读者学号/学号”；重复出现的选定身份列必须全部与所选账号匹配，否则返回 `unavailable` 且不披露任何身份字段 | 是 | 需本地保存账号 |
| `read-credit rules [--cached] [--human]` | GUI 同源的学分说明卡标题、副标题、四部分规则及认定和更新提示；`jh-read screen` 的 rules 区共用同一 JSON 结构 | 否 | 否 |
| `cxstar [overview` / `categories` / `hot-search` / `books [CATEGORY_ID]` / `search KEYWORD` / `catalog BOOK_ID` / `progress BOOK_ID` / `report BOOK_ID] [--account ID]` | 畅想之星统计、阅读记录、书架分类、热搜、书单与全库检索、逐书目录、续读位置和阅读报告；仅书单与检索支持 `--page N` | 是 | 总览允许无本地账号；书架、目录与续读位置须个人会话，可用本机手工令牌；独立 `report` 仍须本地保存账号 |
| `cxstar screen [--account ID] [--show-sensitive --force]` | 分区读取畅想之星实时统计、可用的个人逐书报告和学分平台认定的经典阅读明细；不启动阅读会话 | 是；不接受 --cached | 总览允许无本地账号；经典阅读学分明细需登录 |
| `cxstar page BOOK_ID PAGE --output PATH --force [--format pdf\|png] [--account ID]` | 显式开启一次阅读会话并导出平台加密 PDF 原件（结果包含打开口令），或用本机 PDFium 导出该页 PNG（不输出口令）。PNG 最长边 2400 像素，渲染不追加平台请求。可能计入阅读时长；不启动定时心跳、不自动保存续读位；不覆盖已有文件 | 是 | 须个人会话；无本地账号时可用本机手工令牌 |
| `cxstar read BOOK_ID --output-dir DIR --force [--format pdf\|png] [--stdin] [--account ID]` | 支持前台终端输入，以及显式 `--stdin` 的管道或重定向（每行一条命令）。输入 `next` / `prev` / `goto PAGE` 翻页，`catalog` 在 stderr 展示同源目录及可用跳页命令，`quit` 或 EOF 退出。越界提示不结束会话；取页或渲染失败可用 `retry` 重试，不重开会话、不保存失败页的续读位；有成功导出时，退出结果用 `failedPage` 标记仍未重取成功的页。只在成功切换到不同页时保存续读位；打开起始页、重试起始页或跳到当前页不写续读位。重复翻到本次已导出且文件仍在的页，不重复下载或覆盖。首次到达各页默认保存加密 PDF，口令随机器结果返回；`--format png` 用本机 PDFium 渲染同一份加密页，不返回口令，缺库时在打开阅读会话前报错。开始时和每次成功的 60 秒心跳后读取 GUI 同源的今日已计分钟数，实时显示走 stderr，退出 JSON 附最后一次成功的 `todayReadMinutes` 与 `readingStatsUpdatedAt`（UTC；未取到时均为 null）。统计或目录获取失败不阻断翻页。可能计入阅读时长；不覆盖已有文件；退出或超时停止心跳，需要长时间阅读可指定 `--timeout 600` | 是 | 须个人会话；无本地账号时可用本机手工令牌 |
| `cxstar set-progress BOOK_ID PAGE --force [--account ID]` | 开启一次个人阅读会话并保存续读位置；不抓取正文、不发定时心跳 | 是 | 仅统一认证绑定的个人会话 |
| `cxstar session [status` / `set-token` / `clear-token]` | 查看本机是否配置手工回退令牌，或设置 / 清除；令牌仅从 stdin 接收（终端不回显），结果只返回是否配置；对本安装生效，不接受 `--account`；仅状态查询允许 `--cached` | 否 | 否 |
| `cxstar session renew [--account ID]` | 通过统一认证重建指定账号的个人会话；失败不删除原会话，不切换磁盘当前账号；若需要 MFA，先单独完成 `sjxufe login` | 是 | 需本地保存账号 |
| `library-edu [summary\|grades\|chapters\|ranking\|profile]` / `library-edu bank` | 新生入馆教育成绩、章节/线索进度、排行榜和个人资料；排行榜和 GUI 共用摘要与前 60 条，`topRank` 是榜首而非本人名次；`status` 区分 `ok` / `empty`，读取失败仍报错，`hiddenRowCount` 标明未展示条数，`--human` 可直接读榜；章节节点的 `imageSource` 是与 GUI 共用的节点图标完整地址；`bank` 返回 GUI 后门模式同源的本地题库题数，不联网、不暴露答案内容；默认遮蔽个人资料中的账号，仅 `--show-sensitive` 显示 | 除 bank 外是 | 在线视图需本地保存账号；bank 不需账号 |
| `library-edu profile [--show-sensitive] [--human]` | 与 GUI 共用个人资料页校验、缺字段文案和手机号绑定说明。只读取资料，无短信操作；可识别资料中的缺字段列入 `missingFields`，不能识别为资料页时返回 `network_failed`。默认遮蔽 `data` 与 `meta` 的账号；`--show-sensitive` 只对 JSON 生效，`--human` 始终遮蔽账号 | 是；不接受 --cached | 需本地保存账号 |
| `library-edu chapter CHAPTER_ID [--account ID]` | 只读取首页列出的指定章节地图，不逐章请求、不标记线索为已读、不打开考试。返回该账号本机的线索阅读标记、GUI 同源的 `nodes[].displayTitle`（缺失原名时用「线索 N」）和当前答题模式下的入口状态；未解锁时返回占位和 `previousChapterId`（首章为 null）。`--human` 只列出 GUI 当前模式显示的线索 | 是；不接受 --cached | 需本地保存账号 |
| `library-edu screen [--account ID]` | 一次读取首页的 `readCredit`（与 GUI 同源学分卡）、`grades` 和 `chapters`；各区独立返回 `status`（`ok` / `empty` / `error` / `unavailable`）。`batchPass` 返回 GUI 批量入口的 `visible`、`enabled`。各章 `homeEntry` 与 GUI 共用副标题、是否可打开和锁定指引；锁定时 `openArgv` 为 null，`lockedHint` 可给出去上一章的参数。`moreEntries` 提供排行榜与个人资料入口，即使其他区读取失败也保留。后续命令使用同一账号；参数仅供发现，不自动执行。单区失败不丢弃其他结果，不打开考试或学习内容页 | 是；不接受 --cached | 需本地保存账号 |
| `library-edu relogin --force [--account ID]` | 复用 GUI 的入馆教育会话重建操作；只更新指定账号，不切换当前账号、不打印票据 | 是；不接受 --cached | 需本地保存账号；不启动交互式 MFA |
| `library-edu content NODE_ID --force` | 阅读线索正文（可能更新平台进度）；`imageSources` 按阅读顺序给出与 GUI 共用的正文图片完整地址，`imageUrls` 保留相对路径；命令本身不下载图片。无图文时 `emptyMessage` 与 GUI 一致。`navigation` 给出上一节、返回地图与下一节的参数；`argv: null` 表示目的地不可用，前后节须调用方另加 `--force`，后续命令请复用同一账号。与 GUI 共用本地已浏览标记，`localVisitRecorded` 仅表示本地写入已确认；本地失败不影响已取得的正文 | 是 | 需确认；不是只读请求 |
| `library-edu image IMAGE_SOURCE --output PATH` | 导出 `content` 返回的一张正文图片或 `chapters` 返回的一张线索图标。只请求校方公开图片路径，不跟随跳转；只接收可识别的位图，单张至多 16 MiB；不覆盖输出文件 | 是；不接受 --cached | 不需账号或 Cookie；不重新打开正文，不改变学习进度 |
| `library-edu exam-pass CHAPTER_ID --force` | 后门模式下复用 GUI 线索逐条补全/复核、开考、题库优先探底并在明确失败时自动重开最多 10 轮；复用同一考试检查点 | 是；不接受 --cached | 需本地保存账号；仅后门模式；回执不明时停止 |
| `library-edu exam-pass-all --force` | 从服务端章节列表起按顺序运行单章流程，首个未通过、受锁或结果不明时停止；若已有可恢复检查点，从该章继续，不覆盖本账号其他考试检查点 | 是；不接受 --cached | 需本地保存账号；仅后门模式；每个单章仍使用相同检查点与不重放规则 |
| `library-edu exam-start CHAPTER_ID --force` / `exam-question CHAPTER_ID` / `exam-answer CHAPTER_ID --question ID --answer VALUE [--prop KEY] --force` / `exam-probe CHAPTER_ID --force` / `exam-finish CHAPTER_ID --force` / `exam-forget CHAPTER_ID --force` | 开考、续看当前题、手动逐题提交（`--prop` 仅可使用上一题回执给出的道具重答）、题库优先自动探底与交卷；探底遵守 GUI 共用答题模式：normal 模式明确失败后停止，backdoor 模式明确失败后最多自动重开 10 轮；结果不明时始终停止且不重放。忘记本地指针不撤销服务器状态 | 除 forget 外需要联网；不接受 --cached | 复用 GUI 的内核仓库、账号会话与答题模式偏好 |
| `library-sync [status\|local-status\|enable\|disable\|upload\|auto-upload\|restore\|clear]` | `local-status --cached` 离线查看开关、上传时间、自动配额与冷却，并比较所选账号本机数据和上次读回验证的完整上传；不核对当前云端。`auto-upload --cached` 离线预览单次自动上传资格；云端操作不回传订阅词原文 | 云端操作及确认开启需要；自动上传仅用当前账号，关闭或限流时不建立远端会话 | `enable --confirm-disclosure` 才保存全局开关，不立即上传；`disable` 只停自动上传。上传、恢复、清理需 `--force`；恢复与清理须显式指定 `--account ID`，恢复还须传入预览的 `--snapshot-id ID`，版本变化或留档失败均中止。`auto-upload --force` 执行一轮共享自动上传流程，跳过时返回 `skippedReason`（`disabled` / `cooldown` / `daily_limit`）；改动监听、防抖定时、回前台触发仍由 GUI 执行 |

选课的 `cancelled`、`timetable`、`expansion` 只有在成功读取且确认为空时才返回 GUI 同源的 `emptyMessage`；失败仍走错误信封。`expansion` 无论有无教学班，均返回 `application.channel=academic_portal` 和 GUI 同源的 `application.message`：审核列表可读，提交申请仍须前往教务网页。

云同步恢复预览和成功回执都在 `snapshot.label` 返回 GUI 恢复弹窗同源的摘要，含本地时间、内容和裁剪概况及订阅词条数，不含订阅词原文；版本确认仍以 `snapshotId` 为准。

GUI 在开启自动同步的告知弹窗确认后、写入本机开关前重新检查当前账号；若已切换账号或退出登录则不启用，并提示重新确认。CLI 确认开启同样要求当前账号；预览告知不联网、不改变开关。

恢复预览只有在云端读取成功、确无可恢复快照时才返回 `snapshot: null`；此时 `confirmation: null`、`requiresSnapshotId: false`，`emptyState.message` 与 CLI 人读输出及 GUI 共用提示，不引导执行恢复。云端读取失败时 CLI 返回 `network_failed`（超时仍按超时处理），GUI 提示重试，不显示恢复确认。两端均不显示远端异常原文，也不在预览阶段写入云端或本机。

`library-sync disable` 仅关闭本机的全局自动上传开关，不联网、不清理云端。省略账号时即使已经退出登录仍可关闭；显式提供 `--account ID` 时，只有该账号是当前账号才会写入，不会切换账号。GUI 设置页同样允许退出登录后关闭已开启的自动上传；`local-status --cached` 的 `guiActions.toggleAutomaticSync` 与 GUI 共用判断。未登录不能重新开启，也不开放上传、恢复和清理；此字段不反映运行中的 GUI 是否正忙。

`library-sync clear` 不带 `--force` 时只预览：除条数和确认参数外，还返回与 GUI 共用的 `confirmationTitle`、`confirmationText` 以及 `automaticSyncEnabled`。清理不改变自动同步开关、原有订阅词或参与同步的本机内容；成功清理会重置本机同步回执与比对基线。预览返回 `requiresAccount: true`，正式清除须用 `--account ID --force` 显式指定已确认的账号，不回退到当前账号；GUI 若在确认期间切换账号则中止，需重新确认。

`library-sync clear --account ID --force` 回读对账后，`deleted` 只计清理前属于本应用且回读时已不存在的条目，`remaining` 是回读时仍属于本应用的条数。完全清理在 `data` 返回两项；确认仍有残留时保留 `network_failed`（退出码 4），在 `error.details` 返回两项。CLI 可读输出与 GUI 共用清除回执文案，残留时均报告已清除数和残留数。未完成对账时不提供这两个数字、不展示原始异常；两端均提示先查状态，不直接重试。

图书馆云同步首次云端写请求前超时是普通超时；发出写请求后超时返回 `outcome_unknown`。后者应先核对云端状态（恢复还需核对本机数据），不要直接重试。命令超时后不再发送新的云端写请求，但已发出的请求无法撤回。

图书馆云同步的 `enable --cached` 离线读取与 GUI 同源的告知标题、同步范围、排除项和存放说明，不开启自动同步。`--human` 展示完整告知与后续确认命令；JSON 保留原字段，补充 `confirmationTitle`、`includesTitle`、`excludesTitle` 和 `confirmationLabel`。

云同步的 `restore` 和 `clear` 预览在可确认时返回与 GUI 共用的 `confirmationLabel`，`--human` 同时给出确认参数。恢复成功时返回 `message` 和实际恢复的快照摘要。预览不修改本机或云端；恢复与清理仍须显式指定账号，恢复还须确认预览中的快照 ID。

`clear --cached` 离线读取清理确认与本机自动同步开关，`ownedWords` 和 `unrelatedWordsUntouched` 均为 `null`（未查询，不是 0）。不带 `--cached` 的清理预览仍联网查询两项计数。开启仍需 `--confirm-disclosure`，正式清理仍需 `--force`，二者均不能与 `--cached` 同用。

手动与自动上传保留错误码 `network_failed`（退出码 4），并按 GUI 所用的内核结果补充 `error.details.reason`：`snapshot_too_large` 表示快照超出容量、未写入云端；`verification_failed` 表示写入后的读回校验未确认新快照，应先核对云端状态。其他失败不附这两个原因，不输出校方原始报错或订阅词。

`library-sync local-status --cached` 的 `lastUploadResult` 是 GUI / CLI 共用、安装级的最近一笔上传回执：`status` 为 `confirmed`（有已验证副本）或 `unconfirmed`（未能确认成功，不代表云端未被修改），带完成时间 `finishedAt`（epoch ms）及是否自动触发 `automatic`；确认成功时可带 `verifiedCopies` 和 `trim`。没有回执（包括旧版数据）或成功清除云端后为 `null`。回执不含订阅词或异常原文；它也不代表此刻本机与云端一致。

`library-sync auto-upload --cached` 在开关、冷却和配额都允许，但本机没有当前账号时，返回 `eligible: false`、`skippedReason: no_current_account` 和本机状态。

`library-sync clear --cached` 在没有保存账号时也可读清除说明与本机同步开关。条数为 `null`，执行清除仍须显式指定账号并确认。

`local-status` 的 `display` 使用与 GUI 同源的上次成功上传时间、本机比对和回执文案，含「未核对当前云端」、单副本与精简提示；无回执时 `display.lastUploadResult` 为 `null`。时间按本机时区显示，原有时间戳和枚举不变。此命令不查询图书馆、不写入状态。

`guiActions` 返回 GUI 设置卡按当前本机账号判定的操作门槛（切换开关、立即同步、恢复、清除），`display.accountHint` 返回同源提示。`--account` 仅选择本机数据比对的账号，不改变 GUI 当前账号或操作门槛。这不是图书馆认证探活，也不表示 GUI 当前不忙或已满足写操作确认；原有 CLI 操作规则不变。

顶层 `localChangesSinceVerifiedUpload` 和 `display` 中的同名文案仍针对命令所选账号；`comparisonAccountScope` 标记其范围：`current_account`（与 GUI 当前账号相同）、`selected_account`（选择了非当前账号）或 `no_account`（未选账号）。`guiCurrentAccount` 始终提供 GUI 当前账号是否存在（`hasAccount`）、比对枚举和卡片文案（`display`）；操作门槛仍从 `guiActions` 读取。选择其他账号时，`--human` 分行标注两项比对。开关、配额和最后上传回执仍为安装级；此命令的 `meta.account` 固定为 `null`，不输出任一学号。已用两个合成账号验证归属、离线读取以及不切换 GUI 当前账号。

`library-sync auto-upload --if-changed --cached` 离线预览当前账号的自动上传资格；改用 `--force` 才执行一轮。预览和执行都先检查开启、冷却和每日配额，再用与 GUI 本机状态卡相同的完整上传基线比较本机内容。没有差异时返回 `skippedReason: unchanged`；没有已验证基线或无法比较时返回 `comparison_unavailable`。这两种情况都不建立远端会话、不扣配额；可以先显式手动上传建立基线。它不比较当前云端、不启动后台监听，也不从普通 CLI 写命令隐式发起上传。

`library-sync upload --force` 和 `auto-upload --force` 只读回验证了一份最新版时，上传仍算成功，`slotsWritten: 1` 且返回 `warning.code: single_verified_copy`；`warning.message` 与 `--human` 提示复用 GUI 的冗余不足文案，不包含服务端异常原文。两份均验证通过时没有这条警告。

`library-sync status`（也是省略子命令时的默认动作）只读取一次云端，保留槽位校验与订阅词计数，并返回与 GUI 恢复确认框及 CLI 恢复预览共用的 `snapshot` 摘要。读取成功但没有可恢复快照时为 `snapshot: null`，`emptyState.message` 与 GUI 共用。读取失败仍返回网络错误。`--human` 同时显示摘要（或无快照提示）与槽位校验结果。两种输出都不包含订阅词原文，不写入云端或本机同步数据。

`library-sync restore --human` 只预览，与 GUI 确认框共用快照摘要、覆盖范围和留档说明；留档失败不会恢复。正式恢复须传回 `--force --snapshot-id ID --account ID`（使用预览时的账号），GUI 在确认期间切换账号则中止。CLI 预览的 JSON 提供 `requiresAccount`，有快照时另提供 `confirmationTitle` 与 `confirmationText`。合成测试核对两端文案、账号闸门，以及预览不写入云端或本机。

同一命令的 `localChangesSinceVerifiedUpload` 与 GUI 的本机改动行共用内核：`different` / `unchanged` 表示本机同步范围内的数据不同于 / 等于本安装、同账号上次读回验证的完整上传；`unknown` 表示缺少可信基准或无法读取本机数据。比较完全离线，不核对当前云端，不输出数据内容或指纹；旧回执不能充当基准。上传被裁剪、未能确认或成功清理会使相关账号的原基准失效。GUI 的防抖监听仍独立负责自动上传，不是这项比对的信号来源。
| `aa [--account ID] [--cached]` / `aa members list\|add\|edit ID\|delete ID\|self\|import-roommates\|backfill` / `aa expenses list\|add\|edit ID\|delete ID` / `aa members\|expenses editor [ID] [--cached]` / `aa members\|expenses delete-preview ID [--cached] [--human]` | 本人 AA 账本、净额与转账建议；JSON 列表与账本在 `display` 下附 GUI 同源的成员 `detail`/活动摘要及开销摘要/金额文案，原始字段保留；成员管理按原始账本记录计笔数，结算只计纳入结算的记录，开销行分摊人数只计当前成员；成员与开销本地增删改，编辑预填和删除预览与 GUI 共用；self 导入本地本人资料，import-roommates 导入舍友，backfill 补全成员标识；金额以整数分输出 | import-roommates / backfill 联网；编辑预填和删除预览不联网、不修改账本 | 需本地保存账号；`--cached` 仅适用于只读查询和预览 |
| `materials [--account ID] [--cached]` / `materials types` / `materials activities TYPE_ID [KEYWORD]` / `materials attachments ID` / `materials attachment ID INDEX --output PATH` / `materials add --record-json JSON` / `materials edit ID --record-json JSON` / `materials attach ID PATH...` / `materials detach ID INDEX` / `materials delete ID --force` | 共用 GUI 的类型目录、添加向导候选目录、账号账本、计分、校验和附件目录；`attachments` 显式返回附件路径、存在状态和字节数；`attachment` 按从 0 开始的索引导出本地附件，不覆盖已有目标；删除前建议先运行 `delete-preview` 查看确认摘要，正式删除必须显式传 `--force` | 写操作不接受 `--cached` / `--no-refresh`；删除预览离线只读 | 需本地保存账号（`types`、`activities` 除外） |
| `materials delete-preview ID [--account ID] [--cached] [--human]` | 与 GUI 共用删除确认摘要；`attachmentCount` 是记录内附件条目数，`cleanupCandidateCount` 与 `retainedAttachmentCount` 按去重后的附件名计数；不返回附件名或路径 | 离线只读账本，不认领旧版无账号账本，不检查文件是否存在，不保证正式删除时清理成功 | 需本地保存账号；找不到记录返回 `unavailable` |
| `fill-form inspect\|preview\|export` | 扫描 DOCX、默认按 GUI 同源学年自动建议，也可指定学年；预览手工覆盖与清空的结果，或导出新文件；可显式刷新志愿时长 | 按需 | 显式指定学年时需要本地当前账号或 `--account`；指定 `--account` 时该账号须已保存 |
| `zongce [--year-end YYYY] [--account ID] [--cached] [--refresh-volunteer] [--refresh-tice] [--refresh-curriculum]` / `zongce manual set --values JSON` | 五育分数、总评与等次；默认读取教务成绩与本人同学年志愿快照，手填志愿值优先；可显式刷新志愿时长、读取对应学年实测体测（只用于本次计算），或补取加权所需的实践环节；可按字段局部修改 GUI 共用的学年手动项 | 默认否，显式刷新时按需 | 需本地保存账号；`--cached` / `--no-refresh` 不能与刷新选项同用；手动项写入不支持刷新选项 |
| `zongce rules [SECTION_OR_RULE_ID] [--cached]` | 列出综测页规则索引，或按界面分节键 / 规则 ID 读取有序说明行和表格；与 GUI 共用规则数据 | 否 | 不需要账号 |
| `zongce tice save [--year-end YYYY] [--account ID]` | 读取本人对应学年的实测体测分数，仅回填共用账本的 `tScore` | 是 | 需本地保存账号及本人学籍缓存，不能与离线选项同用；已免测则跳过 |
| `zongce options [--cached]` | 与 GUI 共用的可选测评学年、默认学年、占比预设与容差、排名选项 | 否 | 不需要账号 |
| `score-estimate [--query TEXT \| --course-id ID] [--goal SCORE] [--account ID] [--cached \| --refresh-curriculum]` | 本人成绩估计、逐课成绩来源与加权汇总；默认按 GUI 初始目标 85 分反推期末所需分，`--goal` 可指定 0–100 的目标总评，并返回可行 / 需补平时分 / 不可达状态 | 默认否；显式允许时只补取缺失的培养方案相关缓存 | 需本地保存账号 |
| `score-estimate model` | 查看 GUI 同源的计分模型、分项计分方式和目标反推说明 | 否 | 无需账号 |
| `score-estimate course/part/deadline add/update/delete` | 本地课程、分项和截止事项增删改；截止事项另支持 `done` / `undone` | 否 | 需本地保存账号；课程和截止事项的 `delete` 须 `--force`；写操作不接受 `--cached` / `--no-refresh` |
| `score-estimate course/deadline delete-preview` · `memo remove-image-preview` | 预览课程、截止事项或备忘录图片的删除影响 | 否 | 支持 `--cached` / `--human`；实际删除须 `--force` |
| `score-estimate deadline reminders [--course-id ID] [--cached]` | 离线预览 GUI 截止通知的计划、触发时间及通知 ID | 否 | 只读账本，不读取或登记系统通知 |
| `score-estimate import-schedule preview [--cached]` · `apply [--from-cache]` | 预览或追加导入本学期课表课程 | 默认是，可显式只读课表缓存 | GUI 与 CLI 共用导入规则；只有 apply 写分数估计账本 |
| `chaoxing [--account ID] [--cached]` / `chaoxing courses [--term TERM] [--query TEXT]` / `chaoxing refresh` / `chaoxing check-now` / `chaoxing detail COURSE_KEY --section progress\|study\|signs\|materials` | 学习通课程、作业、签到状态和通知的 GUI 共用快照；课程列表按 GUI 同源学期与关键词规则筛选，并附课程作业预览；显式刷新与 GUI 共用仓库及限流/风控/缓存保留流程；`check-now` 只取最新通知并返回结果，不改快照、推送账本或本地通知状态；按快照中的单课程键在线读取课程进度、学习统计、单课签到统计；进度中可打开的小节提供稳定 `entryKey`，不输出平台内部 ID | 此行的 refresh、check-now 及所列课程详情不支持 `--cached`（稳定返回 `cache_miss`）；快照及课程列表支持 | 需本地保存账号；详情与刷新遵守学习通限流与风控冷却 |
| `chaoxing today [--account ID] [--cached]` | 与 GUI 共用「今天」工作台投影：按同一顺序预览进行中签到、待做与最近完成作业、未读通知，以及尚未匹配到本地作业的通知提醒；预览有条数限制，总数不截断。`workScanCoverage` 返回当下学期扫描范围（不是成功数）、作业待扫、失败、往期跳过的门数及 GUI 同源说明；保留原始覆盖标记。`coverageWarning` 返回快照覆盖告警的 `reasons` 与 GUI 同源 `message`；原因可同时出现，顺序固定为 `throttled`、`failed_works`、`failed_signs`、`pending_works`、`notices_unavailable`。没有告警时为 `null`，仅跳过往期课程不触发告警。通知本轮不可用时，`unreadNoticeCount` 为 null，旧条数由 `cachedUnreadNoticeCount` 单独报告 | 默认及 `--cached` 均严格离线；无同账号快照则 `cache_miss` | 需本地保存账号 |
| `chaoxing works [--filter FILTER] [--query TEXT] [--cached]` | 共用 GUI 作业列表及筛选：`filterOptions` 的数量统计全部本机快照，不随关键词改变；`coverage` 分开报告当下学期范围、已确认、未确认及往期未扫数量。`summary`、`emptyText` 与 GUI 同源；`emptyReason` 区分 `no_matches`、`not_fetched`、`incomplete_scan`、`no_scope`、`no_works`，有匹配条目时为空。`--human` 同样展示摘要与空态 | 只读本机账号快照；无快照仍为 `cache_miss` | 需本地保存账号 |
| `chaoxing notices [--filter FILTER] [--query TEXT] [--cached]` | 与 GUI 共用列表筛选、`summary` 与旧数据告警 `warningText`。`filterOptions` 是本机快照的全部/未读计数，不随查询变化；置顶只显示标签，计数为 `null`。空结果用 `emptyReason` 区分 `no_matches`、`unavailable`、`not_fetched`、`filtered_out`、`no_notices`，并给出 GUI 同源 `emptyText`；`--human` 同样显示。计数不代表整个收件箱 | 默认及 `--cached` 都只读本机账号快照，不标已读；无快照仍为 `cache_miss` | 需本地保存账号 |
| `chaoxing courses [--term TERM] [--query TEXT]` | 逐教学班附 GUI 同源的 `workScanStatus`（`failed` / `pending` / `skipped` / `unconfirmed` / `scanned`）、备注 `workScanNote` 和列表副标题 `workPreviewText`；非 `scanned` 的空作业列表不代表没有作业，签到失败不影响作业覆盖状态 | 默认及 `--cached` 均离线 | 需本地保存账号 |
| `chaoxing space [--account ID]` | 复用打开 GUI 学习空间时的账号级会话，读取认证落地页的标题和菜单名称；保留 `menu`，另用 `menuEntries[].relatedCommand` 标明已识别的收件箱或课程入口可参考的只读命令。只返回固定入口 URL，不返回菜单内部地址、签名、凭据或原始 HTML，不读写快照。不执行 WebView 脚本或导航；未知、含动态目标或同名目标冲突时 `relatedCommand` 为 `null` | 是；`--cached` 返回 `cache_miss`，取不到可用菜单返回 `unavailable` | 需本地保存账号 |
| `chaoxing space inbox [--filter all\|unread\|pinned] [--query TEXT] [--account ID]` | 只读学习空间收件箱当前可取页与首页红点，不标已读、不读写快照。关键词（标题、发件人、正文）、未读及置顶与 GUI 通知页共用筛选规则，保留平台顺序。`coverage: current_page` 表明不翻页；`pageNoticeCount` 是筛选前取到的条数，`noticeCount` 是命中条数，两者都不是收件箱总数。`hasNew` 为布尔或 `null`（红点响应不可用），不受筛选影响，不是未读条数 | 是；离线返回 `cache_miss`；列表不可用返回 `unavailable` | 需本地保存账号 |
| `chaoxing space inbox NOTICE_ID [--show-sensitive]` / `chaoxing space inbox NOTICE_ID (attachment NAME_OR_KEY 或 media ENTRY_KEY) (--output FILE 或 --preview --json)` | 从实时收件箱当前可取页唯一匹配通知，返回与原生通知页共用的正文分块和附件投影。收件人默认不输出；不读取本机快照，因此不补课程名或关联作业。不访问会标记已读的详情网页、不查红点、不写快照。可用详情中的 `entryKey` 导出或预览允许下载的附件或可信位图，不返回源地址、不覆盖已有文件 | 是；离线返回 `cache_miss`，当前可取页没有唯一匹配则返回 `unavailable` | 需本地保存账号；通知 ID 来自 `space inbox` |
| `chaoxing space courses [--term TERM] [--query TEXT] [--account ID]` | 复用 GUI 数据仓库实时读取课程清单与教学班标识；学期候选与关键词筛选复用 GUI 规则。`availableTerms` 和 `totalCount` 基于未筛选清单，学期筛选用候选里的标签（如 `261学期`），不猜无标签课程所属学期。不扫描作业、不读写快照，也不输出站内认证地址；离线课程与作业预览仍用 `chaoxing courses --cached` | 是；离线返回 `cache_miss` | 需本地保存账号 |
| `chaoxing detail COURSE_KEY --section progress\|study\|materials\|signs --live` / `chaoxing slides COURSE_KEY SECTION_KEY --live` | 先在所选账号的实时课程清单精确核对课程和教学班，再复用既有业务读取。`meta.courseSource` 为 `live-list`；不扫描作业、不读写学习通快照，不返回认证字段。`overview` 不支持 `--live`；学习统计页头仍须双确认，原有下载和覆盖限制不变 | 是；离线返回 `cache_miss`，无唯一教学班则返回 `unavailable` | 需本地保存账号；教学班键来自 `space courses`，课件键来自同账号的 `detail --section progress --live` |
| `chaoxing detail COURSE_KEY --section progress` | 与 GUI 共用章节进度，`hasData=false` 表示本次没有取得可解析的章节，不等于零进度；`chapterCount`、`pendingSectionCount` 等只统计本次取到的章节，不代表整门课。章、节名称提供 GUI 同源的 `display`；两端使用同一课件入口条件，必要信息不全时 `entryKey` 为 `null`，不暴露签名或内部身份字段 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing detail COURSE_KEY --section study [--show-sensitive --force]` | 与 GUI 共用课程学习统计；`cards` 只包含取到的记录（保留真实零值），另附同源指标文案 `metrics[].display` 与每日访问 `dailyActivity[]`（`label/count`，缺日期时用「第 N 天」，不推算日期）。`unavailableCards` 按页面顺序报告没取到的统计卡 ID 和标题；远端未返回任何可用统计时返回 `unavailable`，不输出上游错误正文；页头可能含姓名，默认省略，仅双确认后返回 `headerText`（平台未给则为 `null`）；不输出请求签名。`--human` 直接显示提醒、指标、每日访问及缺项，页头遵循同一隐私规则 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；遵守仓库限流和风控 |
| overview 的 homework 卡 | 与 GUI 首页作业卡共用账号级学习通快照，输出待交作业、课程、截止/逾期与扫描不完整状态；`works[].remainingText` 复用 GUI 倒计时规则，`--human` 也逐项列出标题、课程、倒计时和截止时刻；`warningCode` 区分限流、部分失败、待扫描、未更新；未完成的快照仍返回已取得的待交作业（`fetchedAt: null`）；既无完成时间又无可展示作业时返回 `cache_miss` | 默认仅读快照；仅 `overview --refresh` 调共享扫描，不强制跳过进程内冷却；失败时有可展示快照则返回 `meta.source=cache` 和 `meta.refreshError`，否则单卡返回错误 | 需本地保存账号 |
| `chaoxing detail COURSE_KEY --section overview [--cached]` | 与 GUI 共用课程概览：从当前账号快照列出该课程的作业和通知、指定教学班的签到，以及扫描失败、未完成和通知可用性提示。作业与 GUI 作业页同序：待做优先，同组按截止时间升序，未给截止日期排在组尾。`learningTools` 列出 GUI 同源的章节与任务点、学习记录、课程资料和讨论区入口；前三项标为 `on_demand`，`section` 可传给同一命令另查；讨论区标为 `unavailable`、`section=null`，并返回与 GUI 相同的提示，不把不可读解释为没有话题。`meta.source=cache`，即使不传 `--cached` 也不触发网络请求或更新快照 | 否 | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing detail COURSE_KEY --section signs [--cached]` | 只查询指定教学班。`--cached` 与 GUI 打开课程签到页一样读取已有记录，`refreshStatus` 为 `not_requested`。省略时刷新该班统计，结果为 `ok`、`throttled` 或 `failed`，后两种保留旧数据并标记 `meta.source=cache`。两种模式都不执行签到 | `--cached` 否，默认是 | 需本地保存账号；从快照 `courses[].key` 选课 |
| `chaoxing detail COURSE_KEY --section signs --live` | 核对同账号实时教学班后，复用 GUI 的单课签到统计，只读并返回个人签到状态，不执行签到，不读写快照。只有可信空表才返回空列表；请求失败或响应不完整返回错误，不回退缓存；遇安全验证按仓库冷却规则处理 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；教学班键来自 `space courses` |
| `chaoxing detail COURSE_KEY --section works` | 默认或 `--cached` 读取 GUI 同账号快照中的课程作业，返回待做计数、扫描状态、同源摘要与空态，不建立远端会话。`--live` 核对实时教学班，只查该班列表；不读写快照、不打开题页或提交。两种模式都将待做排在前面，再按截止时间排序。 | 默认否；`--live` 与 `--cached` 互斥 | 快照键来自 `chaoxing courses`；实时教学班键来自 `space courses` |
| `chaoxing detail COURSE_KEY --section notices` | 默认或 `--cached` 读取 GUI 同账号快照中的课程通知，保留已有通知并区分本轮未取到与确实无匹配。`--live` 核对教学班后读取当前收件箱页，返回 `coverage: current_inbox_page`、`pageNoticeCount` 和 `noticeCount`；零条仅指当前页无匹配。两种模式都按课程 ID 而非班级筛选，不标已读；实时模式不读写快照。 | 默认否；`--live` 与 `--cached` 互斥 | 快照通知可交给 `chaoxing notice NOTICE_ID`，实时通知可交给同账号的 `space inbox NOTICE_ID` |
| `chaoxing signs [COURSE_KEY] [--filter all\|unknown\|known\|ongoing] [--query TEXT] [--cached]` | 与 GUI 共用签到列表的筛选、排序、空态和覆盖提示。可按教学班读取；返回筛选前与匹配条数、未知状态条数、失败/待扫描/跳过的课程键，以及 `emptyReason`、`emptyText`、`coverageWarning`；单条 `key` 可供 `chaoxing sign` 后续补查 | 否；始终只读当前账号快照，不补查个人状态或执行签到 | 需本地保存账号；省略课程键时列出全部课程 |
| `chaoxing refresh-signs --force [--all]` | 复用 GUI「补全全部状态」的共享仓库，默认按当前学期范围逐课读签到统计，`--all` 含往期；只更新签到快照，不执行签到、不逐条补查。返回本次成功、失败与尚未尝试的课程键；遇安全验证立即停，保留已更新和旧数据 | 是；`--cached` 返回 `cache_miss`，离线查询用 `chaoxing signs` | 需本地保存账号及课程快照；`--force` 仅确认开始，不绕过安全验证或仓库冷却 |
| `chaoxing refresh-signs-preview [--all] [--account ID] [--cached]` | 返回 GUI 同源的确认文案，以及按当前本机快照预计覆盖的教学班键和数量。默认包含当下学期和学期未知的课程；`--all` 包含往期。不检查远端可用性，不表示已更新或获准跳过风控；正式更新仍须另行执行并加 `--force` | 否；只读账号快照，不建立学习通会话、不更新签到 | 需本地保存账号及课程快照 |
| `chaoxing clear-cache-preview --account ID [--cached]` | 核对指定账号的本地快照记录是否存在（含损坏记录），返回与 GUI 确认框同源的影响说明，不读出快照内容或凭据 | 是；不删除快照、不建立会话 | 必须显式指定已保存账号 |
| `chaoxing clear-cache --account ID --force` | 与 GUI 共用内核操作：删除指定账号的本地学习通快照，成功后丢弃本进程同账号的会话；不联网，不影响其他进程、账号、统一认证凭据或线上数据。删除失败返回 `unavailable`，快照已不存在时可安全重试 | 否；会写本机存储，不接受 `--cached` | 必须显式指定已保存账号并以 `--force` 确认，不支持批量清除 |
| `chaoxing sign SIGN_KEY [--class-id ID] [--cached]` | 与 GUI 共用仓库，按需查询单条签到的个人状态并更新共享快照；查到已知状态标记 `ok`，未识别标记 `unconfirmed`，请求失败返回旧记录并标记 `failed`；不执行签到。保留原始 `sign` 字段，增补 `key`、`ongoing` 和与 GUI 弹窗同口径的 `display`（状态、课程、方式、起止/实签时间、时长、当前状态及人数）；弹窗不展示的可选行对应 `null`；加 `--human` 则按同一顺序逐行显示，查询未确认或回退缓存时会注明 | 仅在快照未给出可识别的个人状态时查询；已有结论或传入 `--cached` 仅读快照并标记 `not_requested` | 从签到列表复制 `key`；同键对应多个教学班时，须用 `--class-id` 提供该条的 `classId` |
| `chaoxing sign SIGN_KEY --live --course-key COURSE_KEY [--account ID]` | 先从同账号实时课程清单确认教学班，再在该班签到统计中唯一定位活动，最后读取个人状态和签到时间。复用 GUI 展示；识别不出状态返回 `unconfirmed`，不视为未签到；缺少唯一匹配返回 `unavailable`，不会继续打开详情。遇安全验证按仓库冷却规则处理。只读，不执行签到、不读写快照、不回退旧记录 | 是；`--cached` 返回 `cache_miss` | `COURSE_KEY` 和活动 `key` 来自 `detail COURSE_KEY --section signs --live`；不再另传 `--class-id` |
| `chaoxing check-now [--push-preview \| --record] [--account ID]` | 与桌面设置页“立即检查一次”共用学习通仓库，返回 `checked`、`noticeCount` 和安全投影后的通知；`--push-preview` 按同账号的桌面推送基线和 GUI 同源规则输出 `pushPreview`（首轮、候选数、合并数和文案）。`--record` 单独持久化同账号的本机检查回执，不消耗待推送候选，也不重置或推迟下一次桌面轮询。两种模式都不更新学习通快照、不读取 Android 原生账本、不调用系统投递。未取到通知返回 `network_failed`，显式记录时在 `error.details.pushCheck` 附上失败回执 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；`delivery: not_attempted` 表示未调用平台投递 |
| `chaoxing slides COURSE_KEY SECTION_KEY [--output FILE [--page N]]` / `chaoxing slides COURSE_KEY SECTION_KEY --page N --preview --json` | 按课程进度的小节 `entryKey` 唯一定位并校验完整页序。默认只返回 `title`、`pageCount`，不下载图片。`--output FILE` 导出整份 PDF，另加 `--page N`（从 1 开始）则只导出指定页。`--page N --preview --json` 只下载指定页，返回 `title`、`page`、`pageCount` 和下述 Base64 图片字段，不写输出文件；不接受 `--output` 或 `--human`。页码越界返回 `usage`，不下载图片 | 需要联网；`--cached` 返回 `cache_miss` | `SECTION_KEY` 从 progress 的 `sections[].entryKey` 复制；需要可用 Edge/Chrome（可用 `SJXUFE_BROWSER_PATH` 指定）；输出目录须已存在且不覆盖已有文件；不输出 TGC、enc 或签名地址 |
| `chaoxing detail COURSE_KEY [FOLDER_NAME_OR_KEY ...] --section materials [--file NAME_OR_KEY --output FILE]` | 使用 GUI 共用仓库逐层读取资料目录；列表为可识别条目给出不含平台标识/签名的 `entryKey`；只下载平台允许的指定文件 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从对应 `rows` 复制 `entryKey`；列表重排不影响 key，条目消失则拒绝；已有输出路径不覆盖 |
| `chaoxing notice NOTICE_ID [--cached] [--show-sensitive]` | 与 GUI 共用通知快照、正文拆块、作业关联和详情显示规则；返回 `courseName`（快照中没有则为 `null`）、`senderDisplay` 和 `recipientText`；受信任来源的图片块含 `entryKey`，不输出媒体地址，也不更改已读状态 | 否；始终读快照 | `NOTICE_ID` 来自 `notices[].id`；收件范围默认只显示已读/未读汇总，姓名和班级仅在显式指定 `--show-sensitive` 时输出；`attachments[].senderForbidsDownload` 是 GUI 同源的平台禁下载标记，与 `downloadAllowed` 独立（例如附件只是作业入口） |
| `chaoxing notice NOTICE_ID attachment NAME_OR_KEY (--output FILE 或 --preview --json)` | 与 GUI 共用通知附件下载；附件列表为云盘文件给出不含内部资源标识/签名的 `entryKey`，平台允许下载时才可导出或预览 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从 `attachments` 复制 `entryKey`；不接收任意 URL，导出须使用已存在的目录且不覆盖已有路径 |
| `chaoxing notice NOTICE_ID media ENTRY_KEY (--output FILE 或 --preview --json)` | 通过学习通仓库读取通知正文里指定的位图；仅访问受信任的 HTTPS 域，逐跳校验，不打开 iframe 或包装页，不更改已读状态 | 是；`--cached` 返回 `cache_miss` | 从 `body[].entryKey` 选图片，不接收 URL，不覆盖已有路径，远端返回非位图则不返回正文、不落盘 |

通知快照与实时收件箱两种详情命令均可加 `--human` 阅读正文和附件提示。JSON 保留原字段及正文块形状，新增 `display` 返回与 GUI 同源的标题、标签、时间、阅读说明及按需出现的空正文、嵌入页不可打开提示和关联项标题。`attachments[].display` 说明当前可打开关联作业（`openWork`）、可预览或下载（`previewOrDownload`）、发件人禁止下载（`downloadForbidden`）或不支持（`unsupported`）。实时详情不补作业快照，所以未匹配的作业卡不会被标成可打开。不扩大下载权限，不新增请求，不更改已读状态或收件人披露规则。
| `chaoxing work WORK_KEY [--account ID]` | 与 GUI 共用仓库读取单份作业题干、选项、可见的本人作答、作答统计、附件名称、章节门控及当前题页的暂存/提交资格（`submission.canDraft` / `canSubmit` 以及不可写时的 `reason`）；`gate.answerVisibility` 区分 `visible`、平台要求隐藏的 `hidden_by_platform` 与门控关闭时的 `unavailable`；不返回签名或附件地址，不暂存或提交 | 是；`--cached` 返回 `cache_miss` | 需本地保存账号；`WORK_KEY` 来自快照 `works[].key`，作业及所属教学班必须唯一 |
| `chaoxing work WORK_KEY attachment NAME_OR_KEY (--output FILE 或 --preview --json) [--account ID]` | 与 GUI 共用作业附件下载及题页门控；作业题页列表为可下载附件给出不含签名 URL 的 `entryKey`。导出结果保留名称、路径、MIME 类型与字节数 | 是；`--cached` 返回 `cache_miss` | 名称仍可直接选择，重名时从 `attachments` 复制 `entryKey`；不接收任意 URL，导出须使用已存在的目录且不覆盖已有路径 |
| `chaoxing work WORK_KEY --live --course-key COURSE_KEY [attachment NAME_OR_KEY (--output FILE 或 --preview --json)]` | 从所选账号的实时课程列表核对教学班，再从该班作业列表唯一定位作业。复用现有题页门控、可见作答和附件导出或预览；不读写本机快照，不输出签名，不覆盖文件 | 是；`--cached` 返回 `cache_miss`，作业不在该班列表或不唯一返回 `unavailable` | 需本地保存账号；`COURSE_KEY` 和 `WORK_KEY` 应取自同账号的 `detail --section works --live` 返回 |
| `chaoxing work WORK_KEY draft-preview\|submit-preview --live --course-key COURSE_KEY --values FILE` | 以实时教学班和作业列表定位题页，复用既有表单归属、题号与答案校验；返回同一份确认摘要，不回显答案或签名，不读写快照、不暂存或提交 | 是；`--cached` 返回 `cache_miss` | 不接受 `--force`。真正的 `draft` / `submit` 须另行确认 |
| `chaoxing work WORK_KEY draft\|submit --live --course-key COURSE_KEY --values FILE --force` | 用同账号的实时课程及作业列表定位，每次重新核对教学班、作业、题页门控、表单归属及答案题号；与 GUI 共用暂存／提交逻辑，不读写本机快照。回执不明返回 `outcome_unknown`，不自动重试 | 是；`--cached` 返回 `cache_miss` | 两种写入均须 `--force`；正式提交不可撤回；回执不明先查询线上状态，再决定是否重试 |
| `chaoxing work WORK_KEY draft-preview\|submit-preview --values FILE [--account ID]` | 只读核对最新题页的归属、写入资格及答案文件的完整题号；返回 GUI 同源的确认文案、已答／未答数和正式提交不可撤回标记。空白答案不计入已答；不输出或发送答案、签名，不暂存或提交 | 是；`--cached` 返回 `cache_miss` | 不接受 `--force`；预览不代表平台已接受，正式操作仍需另行确认并重新校验 |
| `chaoxing work WORK_KEY draft\|submit --values FILE --force [--account ID]` | 与 GUI 共用题页写入资格判定、作业请求构造器与仓库。按最新题页读取提交字段；答案文件为 UTF-8 JSON 对象，键为全部题号，值为纯文本，留空显式写空字符串 | 是；`--cached` 返回 `cache_miss` | 两种写入均需 `--force`；正式提交不可撤回；无明确回执返回 `outcome_unknown`，先核对线上状态，不自动重试 |
| `tice [--year YYYY | overall] [--account ID]` | 本人学年实测及分项；GUI 与 CLI 共用按账号核验本人学籍和远端成绩身份的 reader。多学年响应按请求学年精确匹配，不把其它学年的单条成绩误作本年成绩；`yearReport` 叠加已保存估分。`items[].standardBandIndex` 是本人性别、学年段下的 GUI 高亮档（从零起算，不含表头；与 `tice standard` 对应 `bands` 顺序相同，无匹配为 `null`）；`overall` 汇总 GUI 同口径四学年毕业总评、缺项折算和已保存估分 | 实测是；未来测试学年仅本地 | 需本地保存账号及本人学籍 |
| `tice estimate list/preview/put/remove/remove-year` | 读取、预览、写入或删除与 GUI 共用的估分，支持未来测试学年，耐力跑可按分:秒输入。`preview` 只接收 `--raw` 或 `--score` 其中一个，不保存 | 否 | 需本地保存账号及本人学籍 |
| `tice standard --sex male|female [--kind KIND]` | 从 GUI 计分所用的标准表读七项或指定单项：权重、BMI 区间和非 BMI 项两个年级段的得分阈值 | 否 | 否 |
| `tice original [--section intro|weights|scoring|appendix]` | 教育部原文与表格，复用 GUI 的随包原文及分节规则；不传分节则返回全文 | 否 | 否 |
| `calendar [--no-fetch]` | 学年学期、教学周、月历与官方安排；在线返回 GUI 同口径的 `schoolYear`（学年起止、三学段两假期及当前查询学段大事点，按培养层次筛选，未知则不过滤），以及月历每个日期的 `dayMarks`（复用 `CalendarMarkIndex`，含角标、说明、过滤去重后的事件、教务原始标注与判定原因）。`arrangement.events` 仍保留官方原始事件。学籍仅读当前账号本地缓存；显示偏好与 GUI 共用 Hive 设置。离线只提供内置学期安排，不提供教务月历、时间线或逐日标记 | 是 | 否 |
| `calendar day YYYY-MM-DD [--year YYYY] [--term 0\|1\|2] [--cached]` | 按日期读 GUI 同口径的单日角标、事件和判定原因。学年和学段未指定的部分按查询日推定；显式指定可复现 GUI 选中的教务月历（含第二阶段），返回 `queriedTerm` 和实际取得的 `calendarTitle`。离线只用内置安排，不取教务月历；月历未请求、失败、缺少该月或已取得该月分别标为 `calendarCoverage: not_requested / unavailable / month_missing / month_available`，只有对应日期格存在时才可能有教务标注和 `weekNo`。没有该日资料依据时 `dayMark` 为 `null`，不等于无事件。已用仓库公开校历样本验证同日跨学段的标注差异与离线无请求；未新增实时验收。 | 默认在线；`--cached` / `--no-fetch` 离线 | 否 |
| `calendar source [--cached]` | 离线读取与 GUI 数据源弹窗共用的官方安排说明、快照月份及 GUID 隐私提醒；配置仍用 `settings guid`。本命令不读取 GUID，也不探测实时接口。学期及单日查询保留 `meta.arrangementSource`，并补充实际路径 `arrangementSourceReason: live / offline / guidMissing / buildKeyMissing / liveEmpty / liveFailed`。 | 否 | 否 |
| `ehall request [URL] [--max-body-bytes N]` | 复用 GUI 的统一认证登录态，读取智慧江财 HTML / JS / 同域 GET 响应 | 是 | 是 |
| `ehall open` | GUI 的「用系统浏览器打开」兜底：仅打开共用的门户首页，不接收 URL 或账号，不传递应用 Cookie。`launchRequested` 只表示已请求启动，不确认页面加载 | 由系统浏览器联网（不支持 `--cached`） | 不需要应用登录 |
| `ehall-browser [--account ID] [--data-dir PATH] [--allow-actions]` | 启动隔离的无头 Edge/Chrome，通过 JSONL 检查和操作门户 DOM；`snapshot` 只读摘要默认每类最多 200 项，可显式提高到 500，控件摘要包含可见的勾选状态和原生下拉框已选文案；输入值默认不返回，仅显式 snapshot 请求的 includeValues:true 时返回受限的普通文本/日期类输入、textarea 与 contenteditable 文本；`set-file-input` 可在 `--allow-actions` 下将调用者明确指定的本地文件交给唯一启用的原生文件输入框，不回显路径，但网页可能随即上传 | 是 | 是 |
| `chaoxing-browser [--account ID] [--data-dir PATH] [--allow-actions]` | 复用所选账号的学习通内存会话 Cookie，启动隔离无头 Edge/Chrome，以 JSONL 浏览学习通站内页面；`snapshot` 使用同一只读摘要和 200/500 项限制；`set-file-input` 仅在显式授权后将调用者指定的本地文件交给唯一可见的原生文件输入框，不回显路径，但页面可能立即上传，详见浏览器 CLI 安全说明 | 是 | 是 |

学习通章节进度的 `coverage` 为 `returned_chapters`（仅统计本次返回的章节，不代表全课）或 `no_chapters`（没有可解析章节，`progressLabel` 为 `null`）。`notice` 和 `progressLabel` 与 GUI 共用；默认终端输出也显示范围提示。

学习通命令返回的作业对象保留平台原始 `status`、分数与时间字段，并在 `display` 中提供与 GUI 作业行共用的 `statusText`、`overdue`、`dueText` 和 `countdownText`。逾期待做的原始状态仍是 `todo`；已完成的状态文案可带分数。只有待做有倒计时文案（没有截止日期时为「无截止时间」），其余状态的 `countdownText` 为 `null`。逾期与倒计时以本次命令的时钟判定，不改变快照、筛选或排序。

学习通作业的 `submission.reason` 为 `gate_blocked`（章节门控）、`incomplete_form`（表单不足）、`identity_mismatch`（归属不符）或 `unverified_questions`（题号或作答类型未核实）。可写仅表示当前题页可构造请求，不代表平台会接受写入；GUI 与 CLI 仍各自要求明确确认。

`answerProgress` 包含 `questionCount`、`answeredCount`、`unansweredCount`，仅在题页开放、有题目并允许显示上次作答时返回。同一条件下，每题保留原有的 `myAnswer`，并提供 GUI 编辑器同源的 `myAnswerPlainText` 和 `answered`；只有空白或排版的回填不算作答。统计只反映平台回填的答案，不含 GUI 中尚未保存的编辑。

题页未获学习通放行时，共用数据源直接返回空卷，不请求课程入口、作业列表模板或题页，因此也没有题页附件可读。GUI 的附件展示分支不表示被门控的作业能单独下载附件；CLI 保留门控，禁止在这种情况下发起附件下载。

学习通附件、通知位图和课件单页仅在显式指定 `--preview --json` 时返回正文；不能与 `--output` 或 `--human` 混用。响应 `data` 包含 `name`、`mimeType`、`byteCount`、`previewKind`（`pdf` 或 `image`）及 `contentBase64`（原始字节的 Base64，结果可能较大）。预览复用 GUI 同源的格式与权限判定，不创建输出文件，不附带源地址或会话凭据；普通列表和详情不返回正文。格式不可预览时返回 `unavailable`，若平台允许下载，仍可改用 `--output FILE`。

### 校区地图覆盖说明

矢量地图解析由纯 Dart 的 CampusMapRepository 与 CampusMapAssets 共用；GUI provider 只注入 rootBundle.loadString reader，CLI 用 AppKernel.campusMapAssets 注入文件系统 reader。两种前端都经 AppKernel.campusMapRepository 装配 repository，Flutter 依赖不进入内核 import 闭包。

`campus-map vector [CAMPUS_ID]` 在原始随包经纬度字段外增加 `coverage`：建筑数、道路数和标注数按 GUI 实际接受的要素统计，标注数不受视口或绘制优先级影响。少于 8 栋建筑时 `status: sparse`，返回共享说明；其他可读数据为 `available`，不表示地图完整。文件缺失或顶层 JSON 不是对象时仍返回 `unavailable`。

`campus-map list` 中每个矢量校区提供 `officialMapIds` 与 `cardOriginalMapId`：前者含本校区所有官网原图，后者对应 GUI 矢量卡内切换后显示的那一张。将 ID 传给 `campus-map official MAP_ID` 获取本地原件路径。

`campus-map style` 返回 `preference`、`followsTheme`、`themeMode` 及 GUI 同源的 `effectiveStyle`、`nextStyle`、`statusText` 和 `toggleHint`。地图固定风格优先，其次是 App 固定主题；两者均跟随时才使用显式 `--system-brightness`。若未提供，该四个显示字段均为 `null`，不推断另一进程的主题。写偏好仍用 `settings set campus_map_style light|dark|follow-theme`。

### 网站导航计数与空态

`sites list` 的 `summary` 返回 `totalCount`、`favoriteCount`（已保存的全局收藏数）、
`hotCount`、`matchCount` 和 `filtering`。`categories[].count` 与 GUI 筛选胶囊同口径，
不受已选筛选项影响。收藏站点可以同时列在置顶收藏段和分类段，但只计一次命中。
没收藏并选择「我的收藏」时为 `emptyReason: no_favorites`；其余零命中为 `no_match`，
`emptyMessage` 与 GUI 提示同源。有匹配时两字段均为 `null`。

### 畅想之星续读

`cxstar overview-report BOOK_ID [--account ID]` 对应 GUI 阅读记录的「阅读报告」。先读取当前总览，只有个人总览中确实存在该书目才使用同一会话读报告；本机未保存账号时可用手工个人令牌，显式指定未保存的账号仍返回 `not_logged_in`。成功的 `reportStatus` 为 `available` 或 `no_report`；读取失败返回 `network_failed`，公用总览和非当前总览书目返回 `unavailable`，分别附 `details.reason: not_personal` / `not_in_overview`，且不发报告请求。不会开启阅读会话或写进度；原有 `report BOOK_ID` 的账号要求不变。

尚未保存学校账号时，书架分类、热搜、书单/检索、目录和续读位置仍可用本机手工令牌读取，与 GUI 共用内核的个人会话校验。没有令牌返回 `not_logged_in`，令牌被平台识别为公用会话时返回 `auth_failed`；显式账号无效时不退回手工令牌。该路径不启动阅读会话，已通过合成 HTTP 回归，未作真实账号验收。独立报告仍要求本地账号。

单页导出（`cxstar page`）和连续阅读（`cxstar read`）同样支持无本地账号的手工个人令牌；JSON 标为 `personal: true`、`account: null`。两项仍须 `--force`，公用令牌和无效的显式账号仍被拒绝。单页导出不保存进度或发送心跳；连续阅读与 GUI 一样，在翻页成功后保存续读位并维持前台心跳。独立的 `cxstar set-progress` 仍只接受统一认证绑定的个人会话。已用合成 HTTP 验证单页导出、连续翻页、保存回执与心跳，未使用真实账户或产生真实阅读记录。

连续阅读中输入 `status`，可在 stderr 读取与 GUI 底栏一致的当前页码和平台已计时长（未收到样本时为「计时中」，刷新失败保留最近一次成功结果）。这条会话内命令不发起新请求、不保存续读位。退出 JSON 的 `readerStatus` 另外提供相同文案和上一页、下一页可用状态，旧字段不变。

`cxstar read` 和 GUI 共用起始页与导航范围。平台没有返回有效总页数时，从续读页打开（没有有效续读页则打开第 1 页），并以该页作为本次会话的导航上限。CLI 退出 JSON 此时返回 `totalPages: null`，另给出 `navigationLastPage`；不会把这个上限当成全书的末页。单页导出与独立保存续读位仍要求有效总页数。 打开只读取续读位，即使查询失败而回落到第 1 页也不写回。CLI 成功切换到另一页且收到保存回执后，退出结果的 `progressSaved` 才为 `true`；未换页时为 `false`，不表示校方没有续读记录。

打开阅读器时，CLI 退出 JSON 的 `resumeStatus` 区分有续读位置（`available`）、确认没有有效位置（`no_position`）、暂未取到（`unavailable`）。仅第三种附 `resumeWarning` 并在 stderr 提示；GUI 在阅读区显示同一条提示，仍可阅读和翻页。打开第 1 页不自动写回续读位置。独立 `cxstar progress` 仍在请求失败时返回错误。

前台阅读器的目录只展示章及其直接小节，与 GUI 相同；超出本次导航范围的目录项仍显示原页码，但 GUI 不允许点击，CLI 不提示可执行的 `goto`。手动输入无效页码时，GUI 在跳页框提示并保留输入供修正，CLI 提示后继续当前会话；两端都不会擅自跳到边界页。目录读取失败时，两端共用提示且不回显底层错误；GUI 可在原弹层重试，CLI 再输入 `catalog`，不会重新开启阅读会话或写入续读位置。独立 `cxstar catalog` 仍提供完整目录树，不打开阅读会话。

### 校园网上网记录、历史账单与充值汇总

- `network bills` 默认查询本年，`data.availableYears` 返回 GUI 同一组快捷年份（本年与往前三年），不限制 `--year YYYY` 显式指定其它四位年份。仅成功且明确的空明细返回 `emptyReason: no_records` 与 GUI 同源的 `emptyText`；非成功响应、缺少明细或明细结构异常时，两端显示错误，CLI 返回 `network_failed`。
- `network records --range recent-year|this-year|last-year` 对应 GUI 的「近一年／今年／去年」；默认近一年，也可同时指定 `--from` 与 `--to`（自定义日期与预设互斥）。两端都经内核核验本人账号，再查询明细。
- `records` 的 `data.range` 标记实际使用的预设或 `custom`。仅服务端成功返回空明细时，CLI 返回 `emptyReason: no_records` 和 GUI 同源的 `emptyText`；有记录时这两项是 `null`。响应不是成功状态、缺少明细列表或明细结构异常时，两端显示错误，CLI 返回 `network_failed`，不回显上游响应。
- `network sessions|history|records|devices` 默认省略 IP/MAC；联网时可同时指定 `--show-sensitive --force`，内核核验本人后输出相应 IP 和与 GUI 同格式的 MAC。原始会话号、内部 ID、主机名和接入设备 IP 仍不输出；下线/解绑仍只接受列表给出的 `key`。
- `network operations` 和 `network payments` 默认省略受理终端和备注；联网核验本人且同时指定 `--show-sensitive --force` 后，才返回 GUI 展示的 `terminal` 和 `memo`，不返回原始记录行。
- `network operations` 和 `network payments` 分别返回 GUI 同源的 `operatedAtText` / `paidAtText`；原有时间字段不变，例如充值日期无法解析时 `paidAt` 仍为 `null`，原文在 `paidAtText` 中保留。
- 两个命令的 `items[].display` 和 `--human` 共用 GUI 的明细标题及副标题规则，充值明细另有逐笔金额和非空时的 `data.display` 合计文案。摘要中的受理终端和备注同样只在联网核验本人且双重确认后显示。
- 两端只有成功响应携带明确的空 `rows`（若带 `total` 则必须为 0）才显示无记录。CLI 返回 `emptyReason: no_records` 和 GUI 同源的 `emptyText`，`--human` 显示同一提示；缺少列表、记录行结构错误、计数矛盾或 HTTP 失败均走错误态，CLI 返回 `network_failed`，不回显上游正文。已用合成回包验证，尚未做真实账号取数验收。
- `network profile` 保留原有字段，`display.accountRows` 与 GUI 账号设置共用行标签、顺序和显示值。`billingCycleText` 在起止日期都缺失时为 `null`，对应显示行省略。`display.contact` 只列字段标识、标签和留空规则，`display.password` 只列修改提示，不含实际联系方式或密码。`--human` 显示同一页摘要，只有同时传入 `--show-password --force` 才额外显示密码。读取资料不提交改动。
- `records` 的 `data.summary` 包含 `count`、`minutes`、`flowMb`、`costYuan`；`payments` 的 `data.summary.totalYuan` 为充值合计。两端都统计本次返回的明细，空列表合计为零。CLI 将非有限的合计转换为 `null`。

- `network bills --human` 显示所查年份、与 GUI 共用的四个快捷年份，以及指定年份的命令。没有账单时同时显示 GUI 同源的空态文案。

### 教室别名撤销

`classroom-aliases remember` 返回 `data.undoToken`（登记没有改变任何键时为 `null`）。在同一数据目录调用 `classroom-aliases undo TOKEN`，不联网、不需要账号；返回 `changed: true, status: "undone"` 表示已撤销，`changed: false, status: "conflict"` 表示至少一个受影响的键已不再匹配登记结果，整次不写入。凭据格式无效返回 `usage`。GUI 和 CLI 共用按键比较、回滚的领域规则，不恢复整表，也不回退无关改动。`forget ALIAS` 仍只删除一个键，不等同于撤销。凭据包含受影响的本地别名及教室快照，不应上传或跨数据目录使用。

### 入馆教育考试与学习进度

- `library-edu screen` 的 `batchPass.startArgv` 对应 GUI 首页（`tsgxs_home_screen.dart`）的「开始全部通过」。仅当共用的批量入口判定为启用时返回 `library-edu exam-pass-all --force`，否则为 `null`。查看首页不会启动该操作。
- `library-edu exam-finish` 对齐 GUI 交卷结果页（`tsgxs_exam_screen.dart`）。通过时，`gradesArgv` 指向 `library-edu grades`（「查看我的成绩」）；通过且回执有下一章时，`nextChapterArgv` 指向 `library-edu chapter CHAPTER_ID`（「下一章」）。不可用的入口为 `null`。参数仅供发现，显式选账号时请为后续命令附上相同的 `--account`。CLI 回归用合成回执和首页数据核对这些入口及其出现条件。

- 成绩成功读取时，`library-edu grades`、`summary` 和 `screen` 的成绩区返回与 GUI 首页共用的 `gradeCard`：`status` 为 `current`（有本次成绩）、`history_only`（仅历史）或 `empty`（无记录）。没有本次成绩时 `message` 为 GUI 提示；只有前两种状态提供 `detailsArgv`，用同一账号调用。读取失败不提供成绩卡，不误报为空。
  `library-edu grades` 另有与 GUI「我的成绩」详情共用的 `display`，包含显示的分区、表头和最高分保留说明。只有历史记录时，本次分区显示「暂无本次成绩」，历史分区仍可读；两区都没有记录时只显示「暂无成绩记录」。`--human` 同样展示详情，原始成绩字段和首页成绩卡字段保持兼容。
- `summary`、`screen`、`chapters` 和 `chapter` 都返回章节的 `statusLabel`（与 GUI 共用：未解锁、可闯关、学习中、待学习）和 `previousChapterId`（依首页顺序，首章为 `null`）。章节的 `entryPoints` 还与 GUI 共用入口规则：`showClues` 表示显示线索，`showPassChapter` 表示显示「通过此章节」，`canOpenExamIfNotPassed` 表示在尚未通过的前提下，GUI 是否会进入答题页；锁定章三项均为 false。`canStartExam` 仍只表示平台地图是否满足闯关条件；这些字段都不读取实际考试状态、不打开考试，也不保证平台接受开考。后门模式隐藏线索入口，但仍返回地图里的线索数据。
- `library-edu summary` 与 GUI 一样分别读取成绩和章节进度。单项失败时仍返回另一项，`unavailableSources` 列出没取到的 `grades` 或 `chapters`，对应数据字段省略；两项都失败时返回错误。`summary`、`grades` 和 `screen` 的成绩分区共用 GUI 的校方成绩页解析：`currentGrade` 只取「本次成绩」区，没有则为 `null`；`examHistory` 独立保留「考试记录」，即使和本次成绩相同；原 `grades` 列表仍提供去重合并视图。不按分数重新排序，也不拿历史代替本次。无法识别且未明确提示无记录的页面按读取失败处理，不冒充空记录。
- `library-edu ranking` 与 GUI 共用榜单响应判定：明确的空榜提示或含平台表头的空榜可正常读取；无法识别的页面、榜单有内容但没有可读行时返回 `network_failed`，GUI 显示可重试的错误，不报「暂无排行数据」。正常榜单仍使用原有排序和返回字段。
- `exam-pass CHAPTER_ID --force` 是 GUI「通过此章节」的 CLI 编排：仅后门模式可用；先补全并复核线索，再开考、题库优先自动探底，遇到明确失败最多自动重开 10 轮。若本地已有本章检查点则续跑，不覆盖其他章节的检查点。`exam-pass-all --force` 按服务端章节顺序串行运行上述流程，首个非 `passed` 结果即停止；若有本地检查点，从对应章节恢复。重跑时可能重新打开已通过章节的线索，但服务器已通过状态会阻止再次消耗其考试机会。仍保留每个开考/答题操作的写前检查点；回执不明即停且不重放。该命令会消耗答题机会并改变平台学习/考试记录，只有显式 `--force` 执行。
- 批量 JSON 的 `startedAtChapter` 是本轮从第几章开始，`completedCount` 只计本轮确认通过的章，不把检查点之前的章节算进来。`stoppedAtChapter` / `stoppedAtChapterId` 标明停止位置，`notAttemptedChapterIds` 只列停止点之后未尝试的章节。单章抛出可识别错误（例如交卷回执不明）时，原错误码、退出码、提示和已有详情不变，批量进度放在 `error.details.batchProgress`，`results` 保留本轮已确认的结果，不将中断章标为未通过。外层命令超时和内部异常仍走通用错误契约。
- `exam-start CHAPTER_ID --force` → `exam-question CHAPTER_ID` → `exam-answer CHAPTER_ID --question ID --answer VALUE --force` → `exam-finish CHAPTER_ID --force`。选择题传选项代号，多选使用逗号分隔；文本题传原文。也可对当前本地考试运行 `exam-probe CHAPTER_ID --force`：逐题优先使用 GUI 共用题库答案，未命中时以首个选项或固定文本试探，并把平台回执的正确答案写回共享题库；normal 模式失败即停，backdoor 模式遇到平台明确失败回执时最多重开 10 轮，成功后交卷。开考前仍需线索已放行；也可单独运行 `clue-sweep CHAPTER_ID --force`。CLI 本地每账号只保留一场；不要同时在 GUI 或网页打开同账号考试。
- `exam-status` 与开考访问同一入口，可能建立考试记录；现在也必须带 `--force`。若平台返回可答题会话，继续用 `exam-question`，勿再次开考。仅想了解章节是否满足可考条件，先查 `library-edu chapters`。
- 考试结算与重开：`exam-finish` 返回平台文案、下一章 ID 和获得的道具（标题、路径），对应 GUI 的结果卡。`exam-probe` 在作答或交卷得到明确的需重开回执时，统一按当前模式处理：普通模式停止，后门模式共用最多 10 次重开预算。未知回执仍停在原检查点，绝不触发重开。探底结果含可用的 `nextChapterId`；若因模式或次数上限停止，非空的平台原因保留在 `receiptMessage`。已通过的章节不再答题或交卷；CLI 用 `nextChapterId` 衔接下一章，批量命令按平台章节顺序继续。
- 首题恢复：与 GUI 一样，显式确认的 `exam-start CHAPTER_ID --force` 如收到首题非 JSON 响应，会在本次命令内最多尝试重开一次。已有同章场次但尚未作答时，可显式调用 `exam-reopen CHAPTER_ID --force`；先重读首题，仅仍返回非 JSON 才尝试重开。普通 `exam-question` 不发重开请求；重开被明确拒绝时保留旧检查点，回执不明时保留待确认状态。合成平台通过公开命令验证自动与显式恢复、首题仍可读则不重开、明确拒绝保留旧记录、回执不明不再发请求，以及重开后仍读不到题时不再自动重开。未在真实平台写入验证。
- 探底重开后的补扫不是 `exam-reopen` 的首题恢复。GUI 和 CLI 复用 `TsgxsRepository.prepareExamReopenAfterRefusal`：仅在重开明确被拒绝后查章节地图，只补扫已解锁、考试类型受支持且仍缺线索的章节；服务端复核可开考才额外尝试一次。回执不明不查地图、不补扫、不重放；章节锁定或线索已全不补扫，复核未放行或再次拒绝时不再重开。上述分支已用合成平台响应验证，未实机开考。
- 阅读学分的入馆教育卡不再用该入口探测通过数。两端共用内核：对受支持的章节考试类型，用按序解锁的章节地图确认已有通过数；全部解锁仍需「本次成绩」确认最后一章，不用历史成绩冒充。证据不足时，实际通过状态为 `null`，不把未知当成零或未通过；阅读学分平台自己的汇总状态仍照常展示。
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

- 该命令会启动独立的无头 Edge/Chrome 实例和临时 profile；内核为 GUI 与 CLI 组装相同的门户登录入口与 CAS Cookie，CLI 不发起交互式多因素认证。浏览器自行完成门户登录跳转；TGC 不进入 stdout/stderr，也不写入应用持久化数据。可用 `SJXUFE_BROWSER_PATH` 指定浏览器可执行文件；未指定时按平台查找 Edge/Chrome。
- 首次导航确认落到门户主文档后才输出 `{"ok":true,"event":"ready","data":{"browser":"headless","allowActions":false,"url":"http://ehall.jxufe.edu.cn/new/index.html"}}`；其中 `data.url` 是实际落点，不含查询参数或片段。之后 stdin 每行接收一个 JSON 对象、stdout 每行返回一个 JSON envelope。操作为 `{"op":"navigate","url":"..."}`、`{"op":"source"}`、`{"op":"dom"}`、`{"op":"back"}`、`{"op":"forward"}`、`{"op":"reload"}`、`{"op":"screenshot","path":"...png"}`、`{"op":"eval","script":"..."}`、`{"op":"click","selector":"..."}`、`{"op":"close"}`。
- `{"op":"home"}` 对应 GUI 内嵌网页的「回到首页」。智慧江财和学习通都从各自的 GUI 同源入口重新导航，不使用 `ready` 中的跳转落点，也不需要 `--allow-actions`。该操作不接受额外字段，沿用 `navigate` 的目标和认证落点校验；只返回经核验的落点，不含查询参数或片段。两个命令入口已用合成浏览器驱动验证；不代表真实登录或网页子服务已验收。
- `back` / `forward` 使用浏览器原生历史；核对目标条目和实际门户主文档后才返回 `data: true`，历史到边界或相邻条目非门户／为认证页时返回 `data: false`，不发起导航。`reload` 只允许浏览器确认当前主文档是 GET 时发起，完成并确认新门户主文档后才返回 `data: true`；请求发出后无法确认落点统一返回 `session_error`。这三个操作与学习通浏览器共用 Chromium 的完成判定，不以浏览器收到请求作为成功。
- `screenshot` 将当前页面 PNG 写到指定路径，成功只返回绝对路径、格式和字节数，不把图片数据写进 stdout；目标已存在时返回 `output_exists` 且不覆盖。`click-text` 按可见链接/按钮的规范化文案唯一精确匹配后点击；未找到、重复或候选超过 2,000 分别返回 `not_found`、`ambiguous`、`scan_limit`（均不误点）。`close` 回答后结束会话；EOF 也会关闭会话。
- `navigate` 仅接受智慧江财门户同源的 HTTP(S) 标准端口 URL；门户自身的 CAS 跳转由浏览器处理。成功时返回实际门户落点，不含查询参数或片段；新文档只等待本次主文档加载，未落到门户或停在认证回调时不报成功。`source` 返回当前 document 的 `outerHTML`；`dom` 返回带节点数/深度限制的树快照，避免单次响应无限膨胀。
- 源码、DOM 和截图与学习通浏览器共用主文档校验：读取前后核对主框架、文档加载标识和 URL，必须均为同一非认证门户主文档，否则返回 `session_error`，不输出此次抓取结果，也不保存截图。
- 门户专有只读操作 `{"op":"portal-entries"}` 同样核对读取前后的主文档，保留三个已知名称的观察状态及类别计数，并增加当前主文档可见链接/按钮/菜单项的 `navigation` 标签与 `portal_link` / `other_link` / `control` 类别。最多扫描 1,000 项、返回 200 项，每个标签最多 200 字符；扫描或输出受限由 `truncated` / `navigationTruncated` 标记。结果可能包含当前页面可见的个人相关文字，调用方应按敏感页面数据保护，只返回标签和粗分类，不返回 URL 或票据，也不点击、不导航；未观察到不代表入口不存在。此操作用合成结果验证，不代表真实会话或子服务已经验收。
- 默认只允许导航和读取。`eval`、`click`、`click-text`、`fill-text`、`select-option`、`set-checkbox` 与 `select-radio` 可触发页面脚本或业务副作用，只有启动时显式加 `--allow-actions` 才开放；`click-text` 只在可见链接/按钮文案空白归一后唯一精确匹配时点击。`fill-text` 只在当前主文档最多 2,000 个可见 `input`/`textarea` 中，按关联 label、`aria-label`、placeholder 或 title 唯一精确匹配；仅接受 text/search/email/url/tel/number/date/datetime-local/month/week/time 和 textarea，禁用、只读、密码、文件及选择类控件不处理，值最多 10,000 字符。它触发 input/change 事件以兼容受控表单，但不读取旧值、不回显标签或输入值、不提交表单。`select-option` 仅操作唯一匹配的可见、启用、单选 `<select>`，控件按关联 label、`aria-label` 或 title 匹配，选项按规范化文案唯一匹配；不支持自定义弹层下拉框，也不回显选项值。`set-checkbox` 仅操作唯一匹配的可见、启用原生 `input[type=checkbox]`，按关联 label、`aria-label` 或 title 匹配；`checked` 必须为布尔值，已处于目标状态时不重复触发事件，不回传状态或主动提交表单。`select-radio` 仅通过唯一匹配的可见、启用原生 `input[type=radio]` 标签操作单选项，已选中时不重复点击，不回传选择状态或主动提交表单。以上操作触发的页面事件处理器仍可能产生副作用。匹配失败返回 `not_found` / `ambiguous` / `scan_limit`；填写超长返回 `value_too_long`，选项匹配失败返回 `option_not_found` / `option_ambiguous`，均不猜测目标。即便启用，错误、超时或关闭浏览器也不保证撤销已发生的页面副作用。不要把不可信脚本交给该会话。
- 任意页面正文、HTML 和 DOM 属性都可能含个人信息；stdout 是 agent 可见的数据通道，调用方应按敏感数据保护。浏览器 profile 在关闭时递归删除，不用于保存登录态。
- `scroll`、`press-key`、`select-options` 与 `set-file-input` 也属于需显式 `--allow-actions` 的页面操作。滚动仅接受受限偏移量和可选 CSS 选择器；按键限白名单；多选仅支持原生 `<select multiple>`；文件操作只接受调用方提供的本地路径、唯一可见且启用的原生文件输入框，并受其 `multiple` 属性约束。文件路径不写入响应，但页面可能在设置文件后立即触发上传；浏览器级网页操作可能引发的副作用不由 CLI 回滚。
- 命令需要本机可启动的 Edge/Chrome。自动发现路径不覆盖所有自定义安装位置；找不到时配置 `SJXUFE_BROWSER_PATH`。当前真实浏览器启动、WebView 登录态迁移及门户页面行为仍需在有浏览器和校园网/CAS 的环境验收。

两个浏览器命令共用 `{"op":"history-state"}`：不接受额外字段，不需要 `--allow-actions`，只返回 `canGoBack` 和 `canGoForward`，不导航、不暴露历史地址或条目 ID。与历史移动共用相邻项目标检查；认证、站外或缺失项为 false，发现主文档变化或历史数据无效时拒绝结果。覆盖合成 CDP 历史和两个 CLI 入口协议，不等于真实门户子服务验收。

### `chaoxing-browser` 的边界与 JSONL 协议

`ehall-browser` 与 `chaoxing-browser` 的 `snapshot` 共用安全语义投影：控件包含角色、可见标签、禁用状态、可判定的勾选状态，以及原生下拉框最多 20 条已选项文案。默认不返回输入值；请求可显式带布尔字段 includeValues:true 开启普通文本/搜索/邮箱/URL/电话/数字/日期时间等输入、textarea 和 contenteditable 的文本值，单值截断至 500 字符。密码、隐藏、文件、复选框、单选框及下拉选项内部 value 始终不返回；原生下拉框另列 `multiple`、`required`、`options`（文案、选中及禁用状态）和 `optionsTruncated`，每控件最多 50 项、每文档合计最多 200 项。省略 includeValues 或 false 保持默认，非布尔值为 invalid_request。投影保留 valuesIncluded 与控件 valueKind / value 字段，未授权或不适用时 value 为 null。可见文案及显式请求的普通输入值仍可能包含页面个人信息，调用方应按敏感数据保护；不返回 DOM 属性转储。

两端也共用嵌入页读取：在经核验的主文档里运行一次隔离探针，只从浏览器原生 `contentDocument` 读取布局中可见且可访问的同源 HTTP(S) 嵌入页，跳过隐藏、跨源、沙箱不透明和可识别的登录文档。扁平 `frames` 最多 10 项，每项最多 5,000 字符及 `min(limit, 50)` 个同类条目；`framesTruncated` 标明数量或 100 个候选的扫描上限。框架地址和 ID 不输出，无嵌入页动作；可编辑正文不会混入通用文本、标题或标签。已用本机 Edge 与合成页面验证同源及嵌套读取、排除条件、值开关和限额，不代表已验证校园账户或结构化子服务。

JSONL 网页操作补充：两个浏览器命令共用 `scroll`（视口或指定容器滚动，增量限于 -2000..2000）和 `press-key`（当前焦点的受限单键按下/释放；仅 Enter、Tab、Escape、方向键、Home/End、PageUp/PageDown、Backspace、Delete、Space）。两者都需启动时显式启用 `--allow-actions`；按键不支持文本或组合键，页面事件仍可能造成业务副作用。

JSONL 浏览器交互支持 `select-options`：在显式 `--allow-actions` 后，按唯一可访问标签和选项可见文案整体替换原生多选下拉框，最多 200 项；重复或缺失文案不猜测，空列表不清空 `required` 控件，结果不回显选择状态。
该操作同时适用于智慧江财与学习通浏览器，并受两者相同的 `--allow-actions` 启动闸门约束。
JSONL 浏览器另提供受限的 `scroll` 操作：可滚动视口或指定 CSS 容器，单轴范围 -2000..2000；需显式启用 `--allow-actions`，只返回滚动位置与范围，不读取页面内容。

- 学习通换票复用统一认证已知失败原因：`chaoxing-browser` 与 `chaoxing space [inbox|courses]` 在可辨时均用 `auth_failed` 和 `error.details.reason`（`missing_session`、`missing_credentials`、`mfa_required`、`renewed_session_rejected`）；浏览器启动仍退出 3，普通命令退出 4。学习通认证链上识别到站方安全验证时中止本次换票，不发 `ready`，两端 CLI 均返回 `network_failed`（退出 4）并提示冷却。仅输出固定文案，不带票据、页面或挑战数据。合成测试验证该语义，不代表真实登录已恢复。
- 该命令通过 `AppKernel` 获取与 GUI 学习空间相同的账号会话，只把学习通站点 Cookie 注入独立临时浏览器 profile；Cookie 不写入应用数据，也不输出到 stdout/stderr。默认选择本机当前账号，可用 `--account` 指定已保存账号。
- 启动后打开与 GUI 相同的学习空间首页，等待本次导航的主文档加载并核对实际落点；确认站内落点后才输出 `ready`，其中 `data.url` 不含查询参数或片段。若导航失败、落到站外或仍停在已知的学习通认证主机，不发 `ready`，并关闭临时会话。
- JSONL 与 `ehall-browser` 共用导航、源码、DOM、语义 `snapshot`、截图、前进/后退、刷新、点击和脚本执行；另支持 `click-text`、`fill-text`、`select-option`、`set-checkbox` 与 `select-radio`，分别按唯一可见文案操作链接/按钮、按唯一可访问标签填写普通文本/日期/时间输入框、按唯一可访问标签和选项文案选择原生单选下拉框、按唯一可访问标签设置原生复选框、按唯一可访问标签选择原生单选项。操作范围、错误、不回显及不主动提交保证同 `ehall-browser`。`snapshot` 主文档和嵌入页范围与智慧江财相同，不返回链接目标；输入值默认不返回，可显式 includeValues:true 查看有限类型的普通表单文本（完整字段与敏感类型排除规则见上文），不返回属性转储；可见文本仍可能含个人信息。不提供门户专有的 `portal-entries`。只允许 HTTPS `chaoxing.com` 主域及其子域，默认只读，点击、填写、选择、勾选和脚本需启动时显式指定 `--allow-actions`。页面自身的认证或业务结果仍由平台决定。
- 前进/后退跳过 Chromium 初始空页并拒绝站外或认证历史条目；需确认主文档落点才返回成功。刷新与智慧江财共用同一规则：只有已知为 GET 的当前主文档才允许刷新，不重放 POST 或来源不明的页面。源码、DOM、截图只在读取前后均为同一站内非认证主文档时返回；读取过程中跳转会丢弃结果。
- 命令需要本机可启动的 Edge/Chrome，浏览器选择规则与 `ehall-browser` 共用 `SJXUFE_BROWSER_PATH`。真实登录态、页面跳转和浏览器可用性仍需在目标设备上验收。
- 已用合成浏览器驱动，从学习通 CLI 入口验证 `ready`、默认只读模式下的 `snapshot`、拒绝额外参数、拒绝门户专有操作和会话关闭。此验证不读取真实学习空间，也不改变该功能域的部分支持状态。

首页入口的覆盖以 `sjxufe capabilities --json` 和代码中的 `cliFeatureCoverage` 为准；
不要在本文固定入口总数或各覆盖状态数量，以免新增命令后统计过期。`supported` 不表示复制界面绘制或平台交互；`partial` 附有欠缺说明。

GUI 内置 AI 的本人课表与 CLI 共用内核的账号级缓存读取：只读所选账号，优先使用经学籍核验的教务序号，再查登录号；不扫描其他账号。GUI 未命中时仍可在线读取；查询中发现账号已切换时不返回旧结果。已用独立 Hive 目录及两个合成账号回归验证，不算真实教务验收。

毕业学分的 `requirementsStatus` 来自 GUI、CLI 共用的报告：`available`（有选修要求）、`empty`（成功读取但无选修要求）、`fetch_failed`（教务读取失败）、`cache_miss`（该账号无快照）、`cache_unreadable`（快照无法读取或校验）。空表和读取失败都不会把差额算为零；要求表失败不清空必修和实践进度。离线不联网，在线失败不覆盖上次成功快照；CLI 和 AI 工具不输出要求表的底层异常详情。已用合成响应及账号级 Hive 快照回归验证。

核对业务覆盖时，以应用实际可读、可执行的行为为准。宿舍电费的微信支付仅作为不可用选项展示，GUI 和 CLI 都只发起校园卡扣款；选课的扩容页在原生 GUI 中也只读，正式申请要去教务网页。上述两项不算 CLI 独有缺口。智慧江财可通过 CLI 读取页面与 DOM，但嵌入的校方子服务没有逐项结构化契约；访问门户不等于验证了每项子服务。

验收记录与能力清单分别维护。例如「我的」即使已列出全部对应命令，仍需用真实账号核对学籍归属。查看当前版本的覆盖状态请用 `capabilities --json`。

- **窗口、托盘与页面过渡**。离线运行 `settings sections appearance --cached` 可发现窗口和历史命令。带 `requiresRunningWindowsGui: true` 的条目要在同一数据目录下有运行中的 Windows 应用才能执行。标题栏和 CLI 都优先使用当前网页的前进后退，网页不能继续时才使用应用历史。组件测试覆盖了两个方向和旧网页延迟销毁的情况。导航回执只确认宿主收到请求，页面切换结果仍需在实际窗口核对。
- **设置**。`settings sections publicQuery` 列出直接写入默认教学楼的参数。`settings sections cloudSync` 列出 `library-sync clear --cached [--account ID]`，这条预览命令不会清理云端数据。
- **校园网**。`net-fee campus-card --with-reading` 的合成测试覆盖了扣款成功后余额无效、缺少充值记录列表和记录损坏。CLI 保留 `paymentStatus: paid`，不会再次扣款。若回退到缓存，查看 `reading.source` 和 `reading.refreshError`。无可用结果时 `reading.recordsStatus` 为 `unconfirmed`，成功读到空列表才可判定当次查询没有记录。

#### 部分支持入口：剩余工作按动作验收

下面列的是当前有证据的差异和下一项核对，不是入口完整性证明。「待核对」不能当作已实现，也不能当作已确认缺实现。真实环境验收默认只读；支付、选退课、答题、云端清理等提交路径用合成响应验证，不为验收执行真实写入。

`chaoxing courses --cached` 与 GUI「全部课程」共用学期选项、课程筛选、显示计数和空态。JSON 保留原字段，并提供 `allTermsLabel`、`matchedCount`、`summary`、`emptyReason` / `emptyText`；`--human` 展示同源摘要及作业扫描提示。显式指定快照中不存在的学期时仍返回空列表（`unknown_term`），不会扩大范围；GUI 在快照更新后可回退到「全部」，保留关键词。命令只读同账号快照，不联网。

学习通 `notices`、`space inbox`、「今天」预览及课程通知列表的 JSON 保留原始通知字段，并附 `rowDisplay`：与 GUI 共用标题及发件人兜底、相对时间、置顶与未读标签，以及清理后的单行摘要。完整列表摘要上限为 120 字符，「今天」与课程通知为 80 字符；缓存和实时列表的 `--human` 同样采用该投影。`space inbox` 仍只覆盖当前可取页，不标已读，也不写本地快照。

学习通全部作业及单课作业（缓存与实时）的 `--human` 列表按 GUI 同源规则展示「已过期」、已完成成绩、截止时刻以及适用的倒计时，而不是直接打印平台原始状态。JSON 仍分开保留平台 `status` 与展示 `display`；不改变请求、快照或排序规则。

`library-edu screen` 的 `readCredit.data` 返回与 GUI 入馆教育首页学分卡同源的标题及 `detailsArgv`（`read-credit detail libraryEdu`），只在卡片可读时提供。该参数只供发现；不增加原有进度聚合的请求，不附带平台身份信息。后续命令使用同一账号（如显式选择，原样追加 `--account`）。

学习通课程资料页的原生业务动作是进入资料夹和下载站方允许的文件，没有独立的站内预览；CLI 已覆盖这两项。两端共用资料页校验，只在识别到合法空目录时显示空态：CLI 返回 `rows: []` 和与 GUI 同源的 `emptyState.message`。非资料页、缺少列表结构的空响应和读取失败返回 `network_failed`，不输出底层回包；GUI 根目录显示读取失败并允许重试。以上已用合成响应验证，不代表真实账号验收。

课程资料目录的 `displayTitle`、`accessNotice` 和 `rows[].displaySubtitle` 与 GUI 共用，`--human` 直接展示。`openAllowed` 和 `downloadAllowed` 分别表示能否打开资料夹、下载文件；缺少有效标识的资料夹仍显示，但不能打开，也不发起下一层请求。`folderTrail` 返回本次实际进入的每层名称和 `entryKey`，可按顺序传入以精确回到重名目录；旧的 `folderPath` 仍只返回名称。这些键只用于重新核对目录条目，不包含站方标识或签名。

学习通单课签到按教学班保存取数结果。GUI「更新本课签到」和 CLI `chaoxing detail COURSE_KEY --section signs` 都会记录清单是否成功读取；之后 GUI 签到页和 `chaoxing signs COURSE_KEY --cached` 仅在有成功凭据时把空清单认作 `no_records`。失败保留旧记录，未尝试不改原结论，同课其他班及作业扫描标记不受影响。合成 HTTP 回归覆盖往期课成功查空、离线读回和截断响应；不代表真实学习空间已验收。

单课签到的 CLI 刷新回执（含 `--live`）与 `chaoxing signs` 使用同一份 GUI 签到列表投影，返回状态文案、进行中与历史分组、空态及覆盖提示。普通刷新失败时仍能展示此前保存的记录和覆盖警告；`--live` 仅用本次可信读取结果构建回执，不读写签到快照。合成回归验证了成功查空、失败保留旧记录和实时结果的分组。

首页电费卡、电费详情、Android 小组件前台同步与 CLI 共用 AppKernel 的本机宿舍记忆读取；损坏记录或无效房间按无有效绑定处理，不误报余额读取失败。已用合成损坏记录回归验证首页与内核的行为一致；本地存储格式及 CLI 字段不变。

电费 `screen` 与 `check` 的余额请求遇到传输或解析异常时，返回 `network_failed`（退出码 4），不输出底层异常内容；`screen` 此时不再查充值记录。校方明确要求绑定时，`screen` 仍返回 `unavailable`（退出码 6）与 `binding_required`；余额成功但记录读取失败时，仍保留余额并标记记录区失败。以上为合成响应回归，不代表真实账号验收。

网费 `docs faq|notice` 保留原始文档字段和 Hive 格式，JSON 另提供 `reading`（页面短标题、原文标题、FAQ 问答文案、来源和更新时间提示）；`--human` 按 GUI 相同的分节展示内容。主动离线读缓存不提示刷新失败，联网失败回退保留失败提醒。无缓存时沿用原有错误码，终端错误提示也给出校方原页地址。已用合成公开页响应与 GUI 回归核对。

`net-fee` 的 `liveSourceSetup` 返回与 GUI 共用的实时源按钮文案和未配置提示，并提供 `statusArgv` 与 `guideArgv` 两个只读指引；`--human` 会显示未配置提示及指引命令。有门户余额时说明其非实时，无余额时不声称正在展示门户数据。该字段不返回平台标识、不写设置，也不增加网络请求。

充值记录读取失败时，`screen` 保留余额、返回 GUI 同源的错误标题和 `recordsRetry`（按钮文案、参数和同账号要求），`--human` 展示重试参数。沿用相同账号（如用了 `--account`，重试时原样追加），执行 `recordsRetry` 中的 `argv`；参数已按实际查询来源带上 `--expect-room ROOM_ID`，校方充值房间另带 `--recharge-room`。不重查余额；两次调用间房间变更时明确停止，不查另一个房间。成功空页不提供重试入口。已用合成回归核对同房间恢复和变更后的拒绝路径。

`electricity screen` 返回 `binding_required` 时，`error.details.bindingTarget` 提供与 GUI 相同的待绑定宿舍 ID（`roomId`）、宿舍标签（`displayName`）和操作文案（`actionLabel`）。它始终指向该账号本机记住房间，不一定等于余额查询用的 `error.details.roomId`。可用 `bind-preview --remembered-room ROOM_ID` 重核目标；读取和预览都不会绑定。

选课 `optional` 的成功空列表沿用 GUI 的原因与建议文案。JSON 的 `emptyState` 保留 `reason` / `suggestedAction`，并返回 `message` / `actionLabel`（无建议时为 `null`）；`--human` 还会给出对应的重试参数。窗口关闭时不会建议解除余量限制。这只改变展示，不增加教务请求。

| 入口 | 尚未等价或待验收 | 不计作 CLI 单边缺口 |
|---|---|---|
| 智慧江财 | **缺逐项结构化契约**：门户内校方子服务尚未盘点。现有浏览器入口先恢复真实认证、核对落点，再对照 GUI 逐项登记字段及可执行动作。 | 浏览器窗口和控件的视觉布局。 |
| 学习通 | **待验收**：学习空间真实登录、菜单落点与当前页可取范围。收件箱和课程已有结构化命令；`snapshot` 的隔离读取与主文档校验已用合成响应验证，不代表其余网页入口已有业务契约。 | 原生讨论区未提供可读话题；只读签到统计不等于执行签到。 |
| 校园网 | **待真实只读验收**：微信充值的实时比对已复用 GUI 网络服务账号卡，另有 GUI 余额卡同源快照及显式提供账号两种方式。已用合成响应验证本人、代充和核验失败的行为；真实环境只核对账号卡与充值预览，不创建订单。均省略时兼容旧调用、不判定本人。 | 取消套餐预约在原生两端都没有入口；不接管其他进程的收银台会话。 |
| 宿舍电费 | **待验收**：真人只读核对所选宿舍与充值绑定房间是否一致或需区分、记录及可用渠道；绑定和扣款沿用合成回执验证。 | 微信渠道在两端都只展示为不可用。 |
| 选课 | **待验收**：在可读教务窗口核对同轮次、教学班、已选状态和扩容审核；写操作只用合成回执。 | 原生扩容页只读，申请由教务网页处理。 |
| 我的 | **待验收**：已保存账号认证切换、学籍身份及数据来源归属；证件照片字段不是照片附件，不承诺取图。`student --profile-cards` 的卡片分组、行标签和值复用 GUI 投影；敏感行须 `--show-sensitive --force`，且数据中心字段先做身份归属核验，已用合成资料测试字段范围与脱敏。 | 系统拍照／相册选择，CLI 已可从本地文件更换头像；独立扫码不在任一端建立账号会话。 |
| 设置 | **部分验收**：已在隔离数据目录用独立进程验证 `settings set` 全部 54 项的持久化及 5 项外观重置（见 §55.2）。另核对底栏停用状态、校历过滤状态、无账号时不误报零门课、预警历史按账号隔离。背景图片状态区分 `present` / `unavailable` / `not_set`，摘要不泄露文件名。真实同账号数据与 GUI 实际呈现仍待核对。Android 已放置小组件数量不从 CLI 的预览推断。 | Android 固定小组件、系统权限页和原生通知投递；CLI 可查询偏好与预览数据。 |
| 图书馆云同步 | **待验收**：真实环境只读对照云端快照及本机状态；不要把本机无变更当成云端仍一致。手动和单次自动上传已有入口。 | GUI 变更防抖及回前台触发属于应用生命周期，不要求短命令常驻模拟。 |
| AI 助手 | **本地与合成已验，真实链路待验**：覆盖配置档及生效档回退、账号与游客历史隔离、流式正文和工具进度、能力降级、设置提案的预览与确认；轻量快照的学籍字段已按显式授权、白名单和账号归属核对。工具名称守卫只证明发现范围，合成响应也不代表真实供应商或各校园数据链路已验收。 | 浮窗、编辑器动效；CLI 用 stderr 事件报告进度，默认不在快照中附带学籍。 |
| 蛟湖阅读 | **待验收**：逐区核对平台个人学分、入馆教育成绩及进度，区分未取到和真实空；不以开考试探学分进度。 | 本地题库条目管理没有原生 GUI 入口。 |
| 阅读学分 | **待验收**：逐区核对平台明细、个人/公用会话和报告归属；阅读可能记时，不列入真实只读验收。 | 阅读器的手势与布局；按页查看及续读位由结构化命令和阅读会话提供。 |

**智慧江财验收口径（2026-12-09）**：本机 Chrome 运行合成站点测试，验证 `portal-entries` 与 `snapshot` 能区分主文档和可读的同源嵌入页。仓库现有三个固定名称只是导航探针的匹配标签，网站导航的公开链接也不提供子服务目录。认证恢复后，先只读核对 GUI 与 CLI 的登录落点及可见入口，再逐项登记同源可读业务、不可读或外部页面，以及需要明确确认的办理动作。只将对照 GUI 验证过的业务字段、查询和动作计入结构化覆盖；页面标签或点击不算业务验收。

校园百科离线免登录。`wiki search QUERY` 保留标题及正文命中，并用 `bodySearch.status` 区分 `not_requested`（只搜标题）、`complete`、`partial` 和 `unavailable`；`unavailablePageIds` 是未读到的正文页，不含目录页或成功读取的空正文。缺页不丢弃已有命中。`wiki read PAGE_ID` 保留 Markdown 与面包屑，并返回文章出处及与 GUI 共用的正文块（标题、段落、列表项、表格、图片）。`wiki image PAGE_ID INDEX` 按正文块的 `imageIndex`（从 1 开始）返回选中图片的本地文件路径，不联网、不复制文件；未收录或越界的资产返回 `unavailable`，无效序号返回 `usage`。

如需直接取得图片内容，用 `wiki image PAGE_ID INDEX --preview --json`。它通过内核打开同一正文选中的单张随包 WebP，校验容器头与文件长度，最多读取 4 MiB 的图片；结果用 `mimeType` 和 `base64` 代替本机路径，不解码像素、不联网、不写文件。缺图、越界、文件头异常或超限返回 `unavailable`；原路径查询行为不变。

规章制度离线免登录。`rules list [--query 关键词] [--group 分类]` 保留平铺文档目录，同时提供与 GUI 同源的版本家族、默认文档和版本标签；`--query` 按 GUI 目录规则筛选家族。`rules read DOC_ID` 保留 Markdown，并返回同一解析器的有序正文块、章索引（`blockIndex` 从 0 开始）、表格及合并锚（行列从 0 开始，行 0 为表头）、版本家族、上级通知和附件。`rules original DOC_ID` 默认只返回随包 PDF 路径，不启动查看器、不复制文件；原件不存在时返回 `unavailable`。加 `--open` 才把目录指定、通过 PDF 扩展名和文件头检查、且解析链接后仍位于校规 PDF 资产目录内的原件交给系统查看器。不接受任意文件路径，不复制原件；`launchRequested` 只表示已交给系统，不保证查看器已加载。`rules search QUERY` 的 `meta.scanned` 是实际检查数；`coverage.status` 为 `complete` 或 `partial`，后者分别列出正文未能读取的 ID 和因结果上限未检查的数量。所有候选均未能读取且没有目录命中时返回 `unavailable`。`--assets-dir` 只影响当前调用，不改变共用内核的默认库。

`course-selection optional --reconcile-filters` 允许在换关键词或课程范围后传回上次的类别与属性。CLI 与 GUI 共用 `reconcileOptionalCourseFilters`：逐项保留仍在当前结果字典中的条件，其他清空；`appliedFilters.categoryKey` 和 `appliedFilters.attribute` 返回实际应用的值，未应用为 `null`。不加该参数仍将无效条件报为 `usage`，不会静默扩大脚本结果。该选项只影响本地过滤，不额外发请求。

`optional` 的 `listTitle` 与 GUI 共用计数口径：未隐藏课程时显示教务总数，未提供总数则取返回条数；本地筛选隐藏了部分课程时显示「可见数/总数」。没有可见课程时 `listTitle` 为 `null`，由 `emptyState` 说明原因。`total`、`returnedCount` 和 `count` 仍分别保留教务总数、实际返回数和可见数。

`course-selection optional` 与 GUI 共用年级/专业默认规则：未显式选择时默认教务返回的首项，GUI 的下拉显示、检索按钮与键盘搜索都使用同一个有效值；CLI 返回实际发送的 `njzy`，仍拒绝不在当前选项中的显式值。跨学期（`zxknj`）没有可用年级/专业时，两端均不查询可选课程，CLI 保持 `usage`（退出码 2）。此处仅对齐只读查询，不改选课或退选流程。

首页宫格之外的覆盖要单独核对，不能用首页入口统计代替：

- `platforms [ims|comprehensive|data-center] --cached` 离线列出 GUI 原生平台选择器及教务、综合管理子菜单，两端共用条目顺序与文案。返回的 `argv` 是可另行执行的命令参数，不自动登录或取数；数据中心在 GUI 直达首页，所以标记 `destination: dashboard`，并指向 `data-center screen`，不伪造子菜单。此目录不包含智慧江财 WebView 中的校方门户子服务。
- `data-center screen` 与 GUI 共用内核仓库，不自动读取子页正文。至少一区可读时正常返回，整体 `status` 为 `ok` 或 `partial`；分区 `partial` 标示已知缺失的补充模块（`unavailableModules`）或关系聚合来源（`unavailableSources`），`error` 只给稳定错误码。分区 `ok` 意味着仓库返回了可用结果，不保证每个字段都存在；四区全失败返回非零退出码。概览沿用默认电话脱敏，关系区只输出计数。已使用合成响应验证，不代表真实账号验收。
- `campus list --cached` 返回的 `campuses[].copyText` 与「学校地址」卡片复制的内容完全相同，包含校区全名、地址和邮编；读取不触碰系统剪贴板。
- 「我的」可用 `student`、`accounts`、`avatar` 等读取资料、切换账号或管理本地头像。学籍证件照片的两个 GUI 文本字段可由 `student --show-sensitive --force` 在学籍归属核验后读取；这与导出用户本人手动设置的头像是两件事。
- `settings show --cached` 的 `myCampusOptions` 与 GUI 校区选择器使用相同的顺序、显示名和电费提示；`settings --help` 从同一目录生成可用校区 ID。青山园 `qingshan` 可像其他校区一样保存并作为学校地址置顶项和地图默认校区，只是不提供宿舍电费预选；`none` 清除偏好。已离线用独立 CLI 调用验证保存、读取和清除。
- 课前提醒：隔离 Hive 目录上的独立 CLI 进程先预览默认值（`no_account`、提前 30 分钟、`reminders: null`），再分别写入提前 45 分钟和关闭提醒；新进程执行 `settings class-reminder-plan --cached` 得到 `disabled`、提前 45 分钟、`reminders: []`。这证明设置在重启后被共享内核的预览实际使用；账号课表与触发时间另有固定时间的合成数据测试，未验证真实账号或系统通知投递。
- 设置中的「上课实况窗」有 `live-class` 读取同源课次和通知预览；「在通知栏常驻」只控制当前 GUI 页面驱动的 Android 通知，不保存为共享偏好。普通预警测试通知可用 `settings alerts-test-preview` 查看，Windows 可用 `settings alerts-test-send` 委托运行中的 GUI 发送。常规预警投递、Android 测试通知、通知栏常驻及已放置小组件仍是平台操作。
- `settings sections platformGuid` 区分离线指引、状态掩码、显式导入和清除，与 Windows GUI 一键获取／系统剪贴板导入；CLI 不代为获取标识或读取剪贴板。
- `settings guid status --cached` 的 `display` 返回与 GUI 平台标识卡共用的状态标签、脱敏提示和操作标签；未配置时显示回退说明。有效标识仍只显示前 8 位，过短的旧存档值显示省略号而不回显原值。操作标签仅描述 GUI 入口，不启动获取向导。
- `settings sections alerts --cached` 返回与 GUI 共用的电费判断方式、电费余量与时间阈值、网费提前天数的选择器标题、说明与候选（`entries[].choices`）。候选是 GUI 预设，不限制 CLI 原有的自定义值。`platformGuidance.android` / `.desktop` 分列两端的静态说明，不读取设备状态，也不调度或投递通知；`--human` 同样可读。当前保存值仍通过 `settings show` 查询。
- `settings sections alerts|chaoxingNotice` 对两类通知的测试投递和立即检查并投递命令标明 `requiresRunningWindowsGui: true`；人读输出也标明需要运行中的 Windows 应用。离线预览不标此要求。后台调度、系统通知权限和 Android 通知投递仍不由 CLI 提供；列目录不会探测宿主或触发投递。
- `settings alerts-check` 与 Windows GUI 共用预警取数和判定。`unavailableReadings` 列出已开启但缺少必要读数的分项，键与 `statuses` 相同。停机、未绑定、明确无记录不计入；有可用的手动网费到期日也不计入。局部取数失败不丢弃其余候选，`checkStatus: checked` 不等于所有分项成功。默认只预览、不投递、不写账；显式加 `--record` 才把检查结果和候选提醒写入同账号桌面账本，仍不尝试系统通知投递。`delivery: not_attempted` 明确表示 CLI 没有调用平台投递。
- `settings home-widgets [catalog]` 无需登录，列出与设置页同源的三种指标和八档尺寸；`pinnedCounts: null`、`pinnedCountsStatus: platform_only` 表示启动器数量未知，不等于零。
- 2026-12-09 通过独立 CLI 进程实跑 Android 验收用的四个离线入口：小组件目录返回三个指标及未知放置数；`class-reminder-test-preview` 返回测试课程、测试教室、5 秒延迟和 15 秒显示时长；`alerts-test-preview` 及 `notice-push-test-preview` 返回测试文案并明确 `sent: false`。这些结果是与隔离 Android 模拟器对照的基线，不是启动器或通知投递回执。
- 同日将实跑 CLI 目录的 24 个「指标 × 尺寸」组合逐一与 Android 源码清单比对：每项恰有一份组件声明，`targetCellWidth` / `targetCellHeight` 与目录一致，初始布局资源存在。隔离模拟器的 Pixel Launcher 可解析固定组件确认页；这只核对了目录、静态声明与模拟器能力，未证明应用已安装、系统确认框已出现或组件已放置。
- Android 验收分两层：调试冷启动核对 §10 的 24 档布局、数据桥与深色模式日志；再从设置页请求固定，确认启动器后只在 `dumpsys appwidget` 的 `Widgets:` 实例区计数，不用 `Providers:` 声明代替。测试通知先记录空基线，再点击对应测试按钮，仅匹配本应用预期通知 ID、标题和正文在 `Notification List:` 活动区的新记录；测试课程额外核对常驻、倒计时与随后消失。隔离 API 36 模拟器已确认点按前无已放置实例、无匹配的课程测试通知；活动记录读取用同一模拟器的系统测试记录核对了解析。尚未安装本轮 APK，也未证明本应用投递或启动器呈现。
- 同日对当前工作树串行运行课前提醒设置/偏好/排期、小组件快照、通知与预警和学习通推送、Windows CLI 宿主及 CLI 内核纯度的 9 个测试文件，174 项均通过。这里的快照、共享数据和宿主回执仍不等于系统实际放置或送达。
- `settings home-widgets (dashboard|electricity|grades) [--size TAG] [--account ID] [--cached]` 为本机已保存账号预览前台小组件。仪表盘和 GUI 共用短值、顺序与逐格容错：缺失为「—」、已取得的课表当日零节为「无课」、五格全部缺失时 `state: error`。传 `--size`（八档：`2x1` / `3x1` / `4x1` / `5x1` / `2x2` / `3x2` / `4x2` / `5x2`）时增加 `data.display`。仪表盘投影包含该档实际显示的 `visibleCells` 和被裁掉的 `hiddenCellCount`；原始五格 `cells` 保持不变。非 `ok` 状态按原生行为显示整卡消息，不显示格子。未传 `--size` 的结果保持兼容。电费和成绩的 `data.display` 返回 `size`、`label`、`value`、`unit`、`sub1`、`sub2`，`null` 代表该副行不显示；`2x1` 显示短标题和短值。单值卡与 GUI 共用完整值、短值、单位、房间/专业排名及状态文案；未绑定宿舍是 `empty`，已绑定却无余额缓存、无加权缓存或读取失败是 `error`。`--cached` 严格离线；在线模式可更新正常业务缓存，但不读写启动器、Android 快照或后台任务。所有输出都是预览，不代表小组件已放置；实际放置和计数仍由 Android 启动器提供。
- `settings notice-push-status` 返回 `enabled`、`intervalMinutes` 和与 GUI 同源的 `statusText`。`status` 按优先级为 `disabled`、`challenge_cooldown`、`session_blocked`，或无活跃冷却时的 `not_checked` / `checked`。`checked` 代表有检查记录，不代表取数或投递成功；同账号的桌面轮询结果与 CLI 手动检查回执取较新者显示，冷却和去重仍以轮询账本为准。无检查记录或最新 CLI 回执取数失败时 `lastNewCount` 为 null。CLI 手动检查不受桌面推送开关控制，不读取 Android 状态。
- `jh-read screen` 和 `read-credit progress` 在 `parts[].open` 返回 GUI 进度卡同源的目的地及 CLI 参数 `argv`：经典阅读进入 `cxstar screen` 双源页面，入馆教育进入 `library-edu screen`，普通阅读和信息素养分别进入 `read-credit detail ordinary` 和 `read-credit detail infoLiteracy`。文化活动没有入口，`open` 为 null。命令仅供发现，不自动执行；显式选账号时，后续命令也须带相同的 `--account`。
- 蛟湖阅读整页的学工平台区仅在成功读取且无本人记录时返回 `ssp.data.emptyState`（标题和解释与 GUI 共用）；离线、未登录和取数失败不返回空态，也不据此判断阅读学分未达标。
- 「云同步」的本机状态、手动同步、恢复预览与确认、清除均有 `library-sync` 对应。CLI 可单次执行自动上传判定，但不驻留监听设置变化或应用回前台事件。
  GUI 防抖监听会跟随当前账号重绑，监听白名单偏好与该账号的分数估计、综测；单纯监听不会认领旧数据。账号切换会取消旧防抖，尚未发出的云端写请求会在发送前被阻止；已发出的请求不能撤回。

`network overview` 保留原有账号状态、计费方式代码与计费周期起止时间，并返回与 GUI 共用的 `statusLabel`、`billingModeLabel` 和 `billingCycleText`。周期只取到一头时按 GUI 口径显示已知起点或终点，两头都未取得时返回 `null`。

近期上网、业务办理记录、资费、报停记录、复通记录、套餐记录和可选套餐，GUI 与 CLI 均使用 AppKernel 的同一查询。每一项在读明细前先用所选账号核对校园网账户；平台标识指向其他账号时不请求该明细。各区依旧可独立加载和失败。

`network services` 复用 GUI 的账号卡片和账号服务入口清单。已保存账号缺平台标识时，`account.error.code` 为 `unavailable`；显式 `--cached` 时为 `cache_miss`（账号卡片没有离线快照，不用流量快照冒充）。两种情况都保留 `actions` 且不发起网络请求。入口的 `enabled` 只代表 GUI 能否进入该操作，不代表所选账号已获得办理资格；联网发现账号不匹配时仍整条拒绝。

`network plans --human` 可直接阅读资费名称、说明及办理指引；JSON 保留既有条目字段，新增与 GUI 同源的 `guidanceText`（非空时）和 `emptyText`（合法空表时）。CLI 仍不返回套餐内部 ID。HTTP 失败、维护页、坏行或总数与明细矛盾时，两端均提示读取失败；CLI 返回 `network_failed`。

报停、复通、套餐变更记录共用数据源校验：HTTP 失败、维护页、结构异常或声明有记录但首页返回零条均视为读取失败。只有有效的空记录列表才显示「暂无」。套餐预约的记录回查与读列表使用同一校验。

`network reopen-logs` 对已识别的余额不足停机后复通记录返回与 GUI 共用的固定 `reasonLabel`；其他记录省略此字段。不会输出原始状态值、备注或内部标识。

校园网预约套餐弹窗与 `network package-options` 共用候选项、套餐名、说明和生效规则；CLI 返回 `effectText` 及 `effectiveTiming: end_of_billing_cycle`（本计费周期结束后自动换套餐）。它描述成功预约后的规则，不表示已经预约，也不预测准确生效时间。可明确核对的候选带 `planRef`，绑定本人账号、平台标识、套餐身份及展示说明；它不是上游套餐 ID 或提交凭据。重名或重复 ID 的候选仍可查看，但引用为 `null`，GUI 也不允许点选。两端提交前都重读候选并核对原引用；套餐同名换 ID 或说明变更时，拒绝写入并要求重新查看。CLI 未提供 `--plan-ref` 时在联网前拒绝。

套餐预览的 `items[].canReserve` 与 GUI 共用候选可选判定。名称或 ID 无法唯一核对时保留 `planRef: null`，附 `disabledReason: ambiguous_plan`；有此类候选时，JSON 的 `warningText` 和 `--human` 返回 GUI 同源警示。两种预览都不会提交；真实账号的预约不在本次验证范围。取消预约虽有底层请求方法，原生账号服务页没有对应按钮，不按 CLI 独有缺口处理。

`cxstar books` 不传分类 ID 时，用与 GUI 书架相同的默认选择：优先中图法，否则选返回的第一组，再取该组首个根分类；没有根分类时查询全库（`categoryId` 为字符串 `0`）。`books CATEGORY_ID` 仍直接查询指定分类，不先取分类字典；`books 0` 显式查全库。两端默认每页 20 本，CLI 返回实际查询的 `categoryId`。
书单和检索的 `books[].displaySubtitle` 与 GUI 书卡一致：优先作者，没有作者时用出版日期。首页无结果时，`emptyReason` 区分 `no_books_in_category` 与 `no_search_matches`，`emptyText` 给出 GUI 同源文案；两端遇到空页都停止翻页，后续空页不代表整个查询为空，两个空态字段仍为 `null`。

`cxstar books/search/hot-search/catalog` 与 GUI 共用响应校验：合法的空列表仍成功；缺少列表或列表结构异常时视为读取失败，CLI 返回 `network_failed`。逐书报告仅在平台明确返回 `data: null` 时视为没有报告；缺少 `data` 或格式异常时，单独查询返回 `network_failed`，总览仍保留原记录并标为 `unavailable`。

`cxstar hot-search` 保留 `keywords`，另返回与 GUI 共用的 `title`、`guidance`、`emptyText`，并在 `suggestions[].argv` 提供对应的全库检索参数 `["cxstar", "search", "--", keyword]`。`--account` 等选项须放在 `--` 前，热门词即使以连字符开头也只作检索文字。列热门词不触发检索、不打开阅读器；`--human` 可读同源提示。GUI 读取失败可重试，不会显示成「暂无热门词」。

`cxstar overview --with-reports` 为当前总览的阅读记录按书去重，只用取得总览的同一个人会话查询报告，不开启阅读会话、不记时长。`records[].finished` 与 GUI 一致：有报告时以报告为准（包括明确未读完），否则回退列表标记。`reportStatus` 区分 `available`、`no_report`、`unavailable`、`not_personal` 和 `not_applicable`。不带选项时不请求报告；公用账号不查询逐书报告。

`overview` 与 `screen` 均在保留原始字段的基础上增加 `summary.display` 与 `records[].display`：共用 GUI 的读完本数、累计/今日时长、笔记/书评、书名为空时的兜底、副标题及完成状态标签。GUI 本次页面的刷新时间不冒充平台的统计结算时间。

没有本地账号时，两者和 GUI 一样尝试本机手工令牌，再回退到校园网公用会话；公用数据返回 `personal: false` 与公用数据提示。`screen` 的 `classicCredit` 区只返回 `not_logged_in`，不请求学分平台。显式指定未保存的账号不会降级为无账号总览；这两条命令仍不支持离线模式。

`cxstar screen` 的 `overview` 与 `classicCredit` 分别返回区块状态与数据或稳定错误码；哪一侧失败都不会丢弃另一侧。前者使用 `overview --with-reports` 的同一查询路径，后者使用 GUI 所调用的阅读学分仓库和 `read-credit detail classic` 的同一 JSON 投影（统计、按秒的记录及非身份原始列）；空明细标记 `empty`，默认不输出身份卡。仅同时传入 `--show-sensitive --force`，且回包读者号匹配所选账号时才返回身份；无法核实则该区块标记 `unavailable`。数据源不合并，公用账号仍不拉取逐书报告。

三个入口中的逐书报告保留原有数字、日期与完成标记，新增 `report.display`，与 GUI 共用记录卡摘要、报告文案及时长说明。天数、次数和日期缺省用「—」；未显示的最长单次阅读和笔记数用 `null`；`durationPrecision: "minute"` 表示畅想之星的分钟精度，与学分平台的秒数独立。

阅读学分四类明细共用业务表头校验：成功响应缺少该类表头时视为取数失败，CLI 返回 `network_failed`，不当作零条；有业务表头但无记录时仍是合法空明细，返回 GUI 同源的 `emptyState`（`title`、`message`）。`read-credit detail KIND --human` 显示同源的记录条数、摘要及逐条格式化字段，空表时显示空态提示；身份卡须同时传入 `--show-sensitive --force`，且响应的本人读者号必须与所选账号相符。缺失或不匹配时返回 `unavailable`，不披露回包身份。

`read-credit progress` 的 `completedCount / creditPartCount` 对应 GUI 阅读学分圆环。`parts[].completed` 采用同一规则：有实时判定就用实时结果（包括明确未完成），没有才回退平台状态；两者皆缺时为 `false`。不计入圆环的蛟湖文化活动为 `null`，仍单独保留 `remoteMet`。

`read-credit progress` 和 `jh-read screen` 的进度区返回 GUI 总卡同源的 `creditStatusLabel` 与 `cultureStatusLabel`。总学分状态取不到但还有分项时，保留分项，`creditStatusKnown: false`、标签为「学分状态未取得」；兼容保留 `creditGranted: false`，此时不能解释为平台确认未获得。平台明确返回「未获得学分」时，`creditStatusKnown` 为 true。文化活动标签区分「通过」「未通过」「未提供」，该项不存在时为 null。独立 `read-credit score` 也提供 `creditStatusKnown`；HTTP 成功但未返回可识别的总览时，视为读取失败。总览和所有平台明细均失败时，独立进度返回 `network_failed`，蛟湖阅读整页仅进度区返回错误。

`read-credit progress` 和 `jh-read screen` 的四张进度卡还返回与 GUI 共用的 `actualBadge` 和 `platformBadge`，明确区分未达标和没有数据；原有布尔值和平台状态原文不变。人类可读输出也显示同源徽标和每条进度的实际计数来源说明。蛟湖文化活动仍单列，不使用四部分徽标。

实际计数未取得时，GUI 不绘制实际进度填充并显示「未取得」；CLI 进度条的 `actual`、`actualRatio`、`actualReached` 返回 `null`，合法空表仍返回 `0`、`0`、`false`。普通阅读仅拿到数据中心纸质册数时照常列出该分项，但累计册数仍未知；已知纸质册数单独达标时仍可确认 `actualMet: true`。入馆教育平台明细未取得与合法无记录分别提示，不影响独立的章节进度。

畅想之星总览的 `source` 保留会话来源，`personal` 独立标记数据是否属于个人。即便凭据来自统一认证或手工令牌，只要服务端返回公用账号，CLI 与 GUI 均标为公用；其汇总不计入个人阅读学分进度。已用合成公用账号响应回归验证 CLI 分类和不请求逐书报告；未作真实账号验收。

GUI 记录行与 CLI 的 `overview --with-reports` / `screen` 都用内核绑定到该次总览会话的惰性报告读取；公用数据不查报告，非法书号不发请求。GUI 总览不等报告，刷新后不沿用旧会话的报告；普通 CLI `overview` 仍不查报告。

`cxstar overview` 和 `cxstar screen` 的总览数据均返回 `sessionPanel`，与 GUI「阅读会话」面板共用账号标签、来源说明、公用数据和续期提示，以及操作标签。只有通过统一认证取得个人账号时才显示个人会话续期说明；手工令牌是当前取数来源时才显示「清除令牌」。这与离线命令 `cxstar session status` 不同：后者只检查本安装是否配置了手工令牌，不验证是否有效或正在使用。两者均不输出令牌。

`chaoxing signs` 无匹配时，`emptyReason` 区分 `filtered_out`（缓存有记录，但筛选没命中）、`unavailable`（本轮没取到清单）、`unconfirmed`（覆盖尚未确认）和 `no_records`（仅指定教学班且快照无未扫或失败标记时）；有匹配时 `emptyReason` 和 `emptyText` 均为 null。独立的 `coverageWarning` 与 GUI 提示一致，可与筛选空态或旧记录并存：`reason` 按 `failed`、`skipped`、`pending` 的顺序取；全局列表仅展示失败告警，未扫/跳过仍由课程键报告。没有账号快照时仍返回 `cache_miss`。JSON 另返回 GUI 同源的 `summary`、`filterOptions` 和单条 `statusText`；`--human` 展示摘要、覆盖提示、进行中的活动和历史分组。两种输出都仅读快照，不会补查个人状态。

签到列表保留原有平铺 `signs`，同时返回 GUI 同源的 `ongoingSigns`（进行中记录）和 `historyGroups`（按课程分组的历史签到，包含标题、小结和记录）。分区在筛选之后计算，不为分组或统计发起任何请求。

`mail` 与 GUI 共用 `AppKernel.myMailbox`。设备级平台标识不会随所选账号切换；内核在返回邮箱或初始密码前，按登录账号（学号，不是教务序号）核对 `<学号>@stu.jxufe.edu.cn`，忽略大小写。不匹配返回 `unavailable`（6）及 `error.details.reason=account_mismatch`，不回显任何远端返回值；远端读取失败返回 `network_failed`，不转发可能含凭据的服务提示。`mail --cached` 仍返回 `cache_miss`，只有 `mail info --cached` 可离线读取说明。

#### 嵌入网页逐项验收

2026-12-02 本机复核：离线状态显示本地有 CAS 票，但默认账号启动 `ehall-browser` 和 `chaoxing-browser` 均返回 `auth_failed`（退出码 3），未发出 `ready`，未进入页面。须先恢复认证再核对下表。本次未发起业务写入，未采集页面内容或凭据。

2026-12-05 本机复核：用默认账号执行只读的 `ehall request` 与 `chaoxing space`，均返回 `auth_failed`（退出码 4），且 `error.details.reason=mfa_required`。两条命令都未取得已登录页面；未发起短信、扫码或业务写入，也未记录账号、页面或凭据。此次明确了当前阻塞，不能据此回推 12 月 2 日浏览器启动失败的原因。用户完成应用的显式登录与二次验证后，再复测两条只读命令及浏览器落点。

智慧江财的 `ehall request` 和 `ehall-browser` 在 CAS 层能明确识别原因时，均返回 `error.details.reason`（`missing_session`、`missing_credentials`、`mfa_required` 或 `renewed_session_rejected`）及后续操作提示。不输出票据、CAS 响应或 MFA 挑战状态，不在无交互取票时发起二次验证。原 `auth_failed` 与退出码不变（普通命令 4、浏览器启动 3）。这些原因用合成会话验证，不能据此推定上次真实账号失败的原因。

| GUI 入口或可见内容 | 已有 CLI 对应 | 仍需核对 |
|---|---|---|
| 智慧江财 · 门户首页、网页返回、加载失败时用系统浏览器打开 | `ehall-browser`、`ehall request`、`ehall open`；JSONL `history-state` 预读可达方向，学习通浏览器同样支持 | 门户首页登录态有 §40 的历史实测；当前 CLI 仍需真实会话验收。历史前进/后退和 GET 刷新均校验完成后的落点，前进/后退还核对历史条目；源码、DOM 和截图在读取前后均核对门户主文档。 |
| 智慧江财 ·「网上办事大厅」「个人中心」 | §40 的已登录首页正文曾出现这两个名称；`sites` 有独立的网上办事大厅站点，`student` 可读本应用的学籍资料 | 这些证据只确认门户上的名称或独立站点存在，不确认入口落点、会话、字段或操作等价。仍需在已登录门户核对实际入口，不能把 `sites` 或 `student` 算作该门户子服务的替代。 |
| 智慧江财 ·「网络教学」→ 江财教学网 → 学习空间 | `chaoxing space`、`chaoxing space inbox`、`chaoxing space courses` 和 `chaoxing-browser` 从学习通侧访问，不经智慧江财 | 门户入口链见 §30 的用户记录；当前落点和认证需现场核对。其他门户服务需先通过已登录页面盘点，不能从应用首页服务目录反推。 |
| 学习通 ·「打开学习空间」 | `chaoxing-browser` 对应首页 WebView；`chaoxing space [inbox\|courses]` 提供首页菜单、收件箱和课程的结构化读取。`space` 的 `menuEntries` 根据会话落地页的已知字面路由标注相关命令，未知或有歧义时不猜；命令提示不代表点击后的落点、权限或网页全部功能等价。`space inbox NOTICE_ID` 可读当前可取页的通知详情和导出允许下载的内容，已用合成响应验证 | 当前真实账号的首页登录态，以及其余学习空间菜单项和实际跳转边界，尚未逐项验收。 |
| 学习通 · 课程章节「查看任务点」的课件预览 | `chaoxing detail COURSE_KEY --section progress` 提供可用小节；`chaoxing slides COURSE_KEY SECTION_KEY` 查询页数，可用 `--page N --preview --json` 预览单页，也可导出单页图片或整份 PDF；两端共用内核的课件认证、页序校验和下载 | 此处页面用于采集课件，不是另一个任意任务点浏览器；不能据此声称已覆盖所有视频或其他任务点。原生课程讨论区也没有可读话题，不算 CLI 独有缺口。 |

共享 CAS 自动续期在确需 MFA、但前端未注册交互处理器时，直接返回 `mfa_required`，不进入 MFA 验证回调或提交登录。学习通结构化命令用合成的过期会话和真实内核装配验证该分支：返回 `auth_failed` / `error.details.reason: mfa_required`，不回显旧票、口令或挑战参数。GUI 仍可使用已安装的二次验证处理器；CLI 的显式 MFA 登录流程不变。

真实会话验收只记录入口名称、已核对的业务能力、脱敏落点和 CLI 对应项。未经单独确认，不点击提交、支付等会改变校方数据的操作，也不保存整页 HTML、DOM、截图或认证参数。遇到已存在的原生命令，按结果和行为验证等价后才认定覆盖；不能用网页能打开来代替这一步。

微信充值的 `--own-network-account` 采用调用者提供的账号（`basis: provided`）；`--use-cached-network-account` 采用 GUI 余额卡同源快照（`basis: billing_cache`），只接受当前账号与 GUID 对应的有效快照里由计费源明确返回的上网账号。缓存沿用余额卡时效；无快照返回 `cache_miss`，门户兜底、旧快照或接口未报账号返回 `unavailable`，不猜学号、不联网补取。

`--verify-network-account` 则实时读取与 GUI「网络服务」账号卡共用的 `AppKernel.networkAccount`（`basis: network_service`），要求已保存账号与本人平台标识，不可与离线选项同用。缺标识或账号不符报 `unavailable`（原因分别为 `missing_guid`、`account_mismatch`），校方读取失败报 `network_failed`；不会回退到其他依据，不回显他人账号或响应内容。

三种依据互斥；均不提供仍兼容旧命令，但不判断是否为本人。微信预览的 `recipient` 返回目标账号、比对账号、`isOwn` 和依据；不一致时另返回与 GUI 同源的 `confirmation`。正式 `checkout` 在访问收银台或创建文件前检查，已知代充只给 `--force` 会返回 `usage` 和同源的 `error.details.confirmation`，须另给 `--confirm-other-recipient`。选择实时核验时，已创建订单的回执也带 `recipient`。

校园卡预览可显式加 `--use-cached-network-account --cached`，只读当前账号与平台标识对应的网费计费快照。匹配时返回本人充值确认说明，已知不匹配返回 `usage` 和 `error.details.recipient`，无有效快照返回 `cache_miss`。该预览不联系学校、不开订单，正式扣款仍独立实时核验本人。

`net-fee checkout --interactive` 从 stdin 逐行接收 `check`（查同一笔订单）、`qr [PATH]`（补导同一笔订单的二维码，省略路径则尝试最初指定的路径）、`quit`（结束）。确认已付款、stdin EOF 或超时也会结束。只创建一笔订单，补导不会覆盖已存在的文件。`--interactive` 和 `--wait-seconds` 互斥；总时限包括发起下单、操作和等待 stdin，较长时可显式增加 `--timeout`。提示和中间查单状态走 stderr，stdout 只输出最终结果（`--json` 下为一个 JSON 信封）。查单不可读标记 `unknown`，不代表未付款；已知订单在超时或 stdin 出错时随 `error.details` 返回。校方收银台会话只保留在当前进程中，不能恢复旧进程或接管 GUI 中已打开的订单。

调用方只需要拿到付款码图片时，用 `--qr-inline --json` 代替 `--qr-out`。与 GUI 共用取码及 JPEG 校验，结果为 `data.qr.mimeType`（`image/jpeg`）与 `data.qr.base64`，`paymentStatus` 为 `not_checked`。付款码不进入诊断输出；已建单但取码失败时，`error.details` 保留订单号和金额，不重新下单。内联模式与 `--human`、`--output`、`--qr-out`、`--interactive` 和 `--wait-seconds` 互斥：需要扫码后在同一会话查单时，继续使用文件模式，调用方可在 CLI 结束前读取文件。

内联且显式确认下单时，可另加 `--with-wechat-link`：`data.qr.wechatLink` 来自 GUI 与 CLI 共用的 `AppKernel` 解码器。仅返回含有效 `pr` 参数的微信付款目标；解不开或并非付款链接时该字段为 `null`，原图和订单号仍可使用。未指定此选项时字段省略。CLI 不打开微信、不额外联网，付款码与付款链接均不应写入日志或分享。

校园网 GUI 的「保存资料」与 `network update-profile` 共用 `AppKernel.updateNetworkProfile`：校方返回的账号必须匹配所选账号，再取页面校验码并单次提交；GUI 另在发送前检查当前账号未切换。CLI 和 GUI 均可在完整表单中提交空字段；CLI 须显式输入 `""`，不推断缺省值或部分更新。合成响应已验证两端使用的请求可发送空字段；accepted 只代表校方返回成功回执，尚未用真实账号验证校方如何保存空值。

公共查询的 `free-time` 返回 GUI 同口径的最长连续空档 `longestFreePeriods`（没有空档为 0、课表不全为 null）；空教室按时间查询返回每间的 `allFree` 及汇总 `allFreeCount`，按教室查则返回 `weeklyLongestFreePeriods`。
`volunteer` 的 `score` 和 `milestones[]` 与志愿时长页共用累计认定进度，不是综测学年志愿分；记录保留原有数字 `hours`，并提供页面原样展示的 `recognizedHours`。成功但为空的活动列表附 `emptyState: {reason: no_activities, message: 暂无志愿活动数据}`；仅在读取成功后判定空态，列表页缺失或有无法识别的数据行会返回稳定的 `network_failed`，不会用空数组掩盖故障。导出对已确认空列表返回 `unavailable` 与 GUI 同源提示，其余仍下载学校原始文件并遵守不覆盖保护。
项目 GUI 展示的借阅计数已由 `data-center overview` 和 `read-credit` 覆盖，未发现独立的原生借阅历史或续借页。

`data-center overview` 保留原始 `borrowCounts`，并通过 `borrowStatistics.rows` 返回 GUI 同源的本周、本月、本年。`count: null` 表示该周期缺项，`count: 0` 表示来源明确返回零，`displayCount` 对两者都显示为零。借阅来源失败时返回 `borrowStatistics.status: error` 和 `network_failed`，省略三行并保留其他概览数据。

GUI 阅读学分、`read-credit detail` 和 `cxstar screen` 的经典阅读学分区块共用明细归属核验。读取所有行及重复身份列，优先使用一卡通号，其次为读者学号、学号。所选身份列中的任一非空值明确属于其他账号时，整份明细均不提供。身份依据不足时保留 CLI 默认的脱敏结果，显式请求身份卡仍须全部匹配。CXStar 的独立阅读统计可照常返回。

电费充值记录保留原有的 `remark` 与完整时间 `paidAt`，并返回和 GUI 共用的 `title`（备注为空时是「电费充值」）、`detailText`（支付方式及时间）、`amountText`（格式化金额）及分钟级时间 `paidAtText`（无时间时为 `null`）。独立记录列表和查询房间时附带的充值记录使用同一投影。
GUI 与 CLI 共用内核的充值记录分页查询与失败分类；按电量查询的同一账号、同一房间读取记录。成功空页附上 `emptyText`（附带记录时为 `recordsEmptyText`）：首页为空且总数为零时为 GUI 同源的「暂无充值记录」，其他空页为「本页没有充值记录」。读取失败不输出空态，也不隐藏已查到的电量；GUI 可单独重试记录，换房后不再应用旧查询结果。

`electricity recharge-options` 保留完整的 `quickAmountsYuan`，并用 `validQuickAmountsYuan` 单列符合房间金额限制的档位；支付方式仍需单独检查。`defaultQuickAmountYuan` 与 GUI 共用预选规则：房间允许 10 元时预选 10 元，否则返回 `null`，不自动改选更高金额。选项、充值预览和 GUI 确认共用校方目标名称；无房名时只显示校方绑定编号，不借用本机记住的宿舍名。

`electricity select --with-room-reading` 对齐电费页手动选房：先记住完整目录路径，再查所选房的电量与最近 20 条充值记录，不改线上绑定、不改首页余额快照。与 `screen` 不同，它不把目标替换成校方充值绑定房间。查询失败保留刚保存的选房，检查 `data.query.status`（`ok`、`binding_required`、`unavailable`、`network_failed`）；余额失败时不查充值记录，余额成功但记录失败时保留电量并通过 `recordsStatus` 标明失败。

`electricity bind --force --with-room-reading` 对齐电费页的「绑定到当前房间并查询」：先绑定目录房间，确认后才读回。未配置平台标识时查刚绑定的房间；已配置时核对同一账号，再查校方充值绑定房间，身份或房间核验失败不回退。`data.room` 是绑定目标，`data.query.roomId / roomSource` 是已确认的查询目标。后续查询失败或超时仍保留 `remoteBindingChanged: true` 与退出码 0，以 `data.query` 报告读回结果，无需重新绑定。不带选项时保持只绑定、不读回的行为。

只想绑定 GUI 或 CLI 已记住的宿舍时，可改传 `--remembered-room ROOM_ID`，不能同时传目录路径。仅匹配该账号本机记忆，缺失为 `no_remembered_room`，ID 不符为 `remembered_room_changed`；两种情况都不会联系校方。匹配后调用同一绑定操作；`remembered: true` 表示该房间来自已有本机记忆，不表示重新保存过。可加 `--with-room-reading`，回执不明时仍先核对、不要重试。

`electricity campus-card --with-room-reading` 与 GUI 共用充值后读回规则：只在明确受理后查询刚核验并充值的同账号、同房间，电量查询失败仍尝试读最近 20 条充值记录。GUI 保留受理提示，记录区可单独重试。CLI 查询失败或超时时仍返回 `paymentStatus: accepted` 与退出码 0，另用 `data.query` 报告读回结果（命令时限耗尽时 `status: timed_out`、`recordsStatus: unconfirmed`）。受理不表示已到账，记录为空也不表示扣款失败；需要时单独查余额与记录，不要重新充值。不带选项时保持原回执格式且不读回。

选房、绑定或充值后读到电量时，`data.query.balanceCard` 与 GUI 电费详情页共用卡片口径：优先显示本机记住的宿舍名称，否则显示电量响应里的房间号。`data.query.balance` 仍保留原始读数；`data.query.roomId` 是实际查询目标，可能与卡片显示的宿舍不同。

`data-center peer-list RELATION [--query TEXT]` 读取 GUI 关系名单：`class` 和 `dorm` 合并两份名单并标注每行来源，其他关系只读一份。`listedCount` 是已取回的去重人数，`matchedCount` 是按姓名、学号或副标题本地筛选后的数量；`sources[].total` 是各来源报告的总数，不可相加当作合并总人数。`truncated: null` 表示无法确认名单是否完整。旧的 `peers DIMENSION` 仍只返回指定维度，返回结构不变。
`data-center relations` 按 GUI 关系卡的顺序返回人数。`countSource` 为 `merged-roster` 时是两份已取名单合并去重后的人数（`rosterTruncated: true` 时不是完整人数，`null` 表示无法确认名单是否完整）；名单失败则标为 `aggregate-fallback`，其他关系直接用聚合数 `aggregate`。`gradeRatio` 为 0 到 1 的比例；不适用或分母不可用时为 `null`。`unavailableSources` 标注未取得的整组聚合来源。既有 `related-counts` 的原始计数结构不变。
`data-center relogin` 复用 GUI 的操作：先清除当前所选账号的旧数据中心会话，再通过统一认证换取新会话；成功返回 `renewed: true`。若统一认证需要交互式验证，先运行 `sjxufe login --user <学号>`，再重试；CLI 不在换会话时启动 MFA 交互。结束后按需重新执行数据读取命令。

`aa members editor [ID] [--cached]` 只读返回 GUI 成员表单同源的姓名、学号、班级和 `canSave`；新建表单三项为空，姓名非空才可保存。传 ID 返回所选账号的现有成员预填，不存在则返回 `unavailable`。不会联网或改动账本。

`aa expenses editor [ID] [--cached]` 只读返回与 GUI 开销编辑器同源的预填字段及候选成员，不联网、不修改账本。新建时标题和金额文本为空、`amountCents` 为 `null`，默认账本首位垫付、全员参与、日期为今天；空账本没有垫付人和分摊人。编辑时保留已存标题、金额和日期；垫付人已不在名单则回退首位，分摊人只保留仍在名单的成员（按名单顺序），没有剩余分摊人也不会回退为全选。不存在的开销 ID 返回 `unavailable`。

`aa expenses preview --cents N --payer MEMBER_ID --participants ID,ID --cached` 离线预览一笔开销，不创建或修改记录。与保存共用垫付人、分摊成员校验与账本排序。`message` 是 GUI 编辑器同源的约数提示；`shares` 列出每人精确分摊的整数分，余分按账本成员顺序分配，而不是按命令行输入顺序。垫付人不必参与分摊。

`aa members delete-preview ID` 与 GUI 删除确认共用只读计算。垫付成员返回 `canDelete: false` 和 `payerExpenseIds`；可删除时，`resplitExpenseIds` 是移出后重分摊的开销，`unsettledExpenseIds` 是仍留在账本、移出后不计入结算的开销（例如删除唯一分摊人）。`aa expenses delete-preview ID` 返回该笔名称、金额和删除后重算说明。两者都支持 `--cached` 和 `--human`，不会执行删除；正式删除重新检查当前账本。

- `weighted` 的类型 1 在 `rankings.class/major/grade` 返回 `total`、`percent`（同 GUI 保留一位小数）、`totalSource`（`data-center` 或 `fallback`）。班级与专业沿用数据中心的关系计数，年级取同年级同学院人数；不可用时沿用成绩页的回退值。其他加权类型没有核实的分母，不返回该字段；`overview` 与 GUI 首页一致，只取名次。
- `weighted --cached` 只读 GUI/CLI 共用的同账号、同类型、24 小时内的成功结果，返回 `meta.source: cache` 与 `meta.fetchedAt`；无有效排名快照时返回 `cache_miss`。类型 1 的三项分母独立读取 24 小时内成功取得的正整数，缺项才标记 `fallback`；失败刷新不覆盖有效快照。不会保存上游 HTML、姓名或会话凭据。
- `transcript info --cached` 无需账号或平台 GUID，返回与 GUI 同源的签章 PDF 邮箱投递、补考及重修计分口径和学信网验证地址；不查询申请类型、不投递。`transcript types` 仍返回可申请类型与同一 `verifyUrl`，两项都不会打开浏览器。
- `transcript open-verify` 对应 GUI 的「学信网成绩单验证」按钮，只把同一个固定公开入口交给系统浏览器。不接受网址、账号或申请参数，不携带应用会话、不读取成绩或投递成绩单。`launchRequested` 只表示已交给系统；`--cached` 拒绝打开，可用 `transcript info --cached` 只读地址。
- `transcript prefill --cached` 与 GUI 按所选登录学号离线计算 `defaultEmail`，不读取教务学籍序号、不请求邮箱接口，也不验证该邮箱是否已开通。未选账号返回 `null`；显式指定未保存账号返回 `not_logged_in`。预览不会投递；发送仍须显式指定邮箱与成绩单类型。
- `transcript send` 与 GUI 共用投递回执判断：明确受理才返回 `sent: true`（不保证邮件已到账），明确拒绝仍报失败。投递开始后发生网络错误、超时或缺少可信回执时，CLI 返回 `outcome_unknown`（退出码 7），两端均提示先查收目标邮箱，不要直接重发。CLI 若在准备阶段就超时，返回 `network_failed` 且不会继续投递。以上由合成响应验证，不发送真实成绩单。
材料库已支持读取、增删改、附件导入/移除、AI 识图预填及图片拼 PDF。综测另支持按学年局部更新手动项；学习通支持显式刷新、单课程和单作业在线详情、逐层浏览课程资料、缓存通知详情和作业关联、导出平台允许的课程资料与通知/作业附件（含通过列表 entryKey 精确选择同名项）、导出通知正文里受信任来源的位图、查询课件页数及导出整份 PDF 或单页图，以及显式确认的作业暂存和正式提交。GUI 与 CLI 经同一内核完成课件认证、阅读入口组装、完整页序校验和有序下载，共用 PDF 生成逻辑；GUI 仍使用内嵌 WebView 采集，CLI 使用隔离 Edge/Chrome，两端保留各自既有阅读器入口路径。GUI 和 CLI 对通知 iframe 均只提示，CLI 不导出外域图片。首页各卡仍可单独调用；`overview` 另提供一次读取并逐项报告状态的聚合结果。

- `materials` 保留平铺的 `items`，另返回 GUI 同序的 `groups`（类型、标题、数量及组内有序的 `materialIds`），不重复输出材料条目。
- `materials add` 至少要在 JSON 中指定 `typeId`；可用类型和档位见 `materials types`。示例：`{"typeId":"eduPart","name":"示例活动","qty":2}`。`materials edit` 只修改给出的字段。允许的字段为 `typeId`、`name`、`dateIso`、`org`、`cat`、`note`、`level`、`opt`、`qty`、`manualScore`、`isTeam`、`teamSize`、`rank`；ID 和附件不接受 JSON 直写。日期可空，非空须为有效 `YYYY-MM-DD`。新增竞赛未显式指定类别时尝试匹配目录。
- `materials activities TYPE_ID [KEYWORD]` 离线读取 GUI 添加向导的二级候选，复用排序、分组和别名搜索。例如“大数据挑战赛”命中“中国高校计算机大赛”。候选返回 `title`、`group`、`other` 和 `draft`；后者含类型及适用的预填名称、档位、竞赛类别，补齐其他字段后可传给 `materials add --record-json`。无需账号；接受 `--cached`。
- `materials attach` 将本地文件复制到账本附件目录，失败时清理本次已复制文件，不改动源文件；`materials detach` 使用 `attachments` 列表中从 0 开始的索引。移除材料或附件时仅清理不再被账本引用的附件。常规列表不输出附件路径。
- `materials attachment ID INDEX --output PATH` 从附件目录读取已登记附件并写到新目标文件；索引从 0 开始，缺失记录、索引或文件返回 `unavailable`。使用独占创建，不覆盖已有文件（包括空文件）；成功回执含绝对输出路径与字节数。该本地文件写入操作不接受 `--cached` / `--no-refresh`。
- `materials images-to-pdf IMAGE... --output PATH` 不需要账号、不联网；与 GUI 共用图片校验、方向校正、透明底铺白及一图一页的生成逻辑。按参数顺序合成，页面保留图片比例且适配 A4 范围；只创建新文件，返回绝对路径、页数、字节数。作为文件写入命令，不接受 `--cached` / `--no-refresh`。
- `materials scan IMAGE` 与 GUI 共用图片压缩、视觉模型请求和预填规则。使用设置中当前启用的 AI 配置，不需要校园账号；只把显式选中的图片发送到该 AI 端点，不接受 `--cached` / `--no-refresh`。返回 `draft`（可核对后交给 `materials add --record-json`）、模型自评和识别到的档位索引，不会自动保存或附加图片。

`zongce` 的 `contributingMaterialIds` 报告 GUI 同样高亮的德育材料和智育竞赛材料，可与 `materials` 的条目 ID 对照；不表示其他分项没有材料参与。`options` 中测评学年以结束年编码，占比预设可作为 `manual set --values` 的 `weights` 对象。

`zongce` 的 `data.volunteer` 优先使用手填值（`manual`）；否则默认只读同账号、同测评学年且 24 小时内的自动快照（`cache`，附 `fetchedAt`）。首页和综测由同一内核按校历生成主学年快照，不把首页的对照学年当成综测数据。`--refresh-volunteer` 只在未手填时联网（`live`）；刷新失败可使用仍有效的快照，并标注 `refresh: unavailable`。没有可按学年归集的数据返回 `unavailable` 和 `null`，不会将其记为零小时。`--cached` / `--no-refresh` 不得与刷新选项同用。

`zongce --refresh-tice` 通过 AppKernel 中 GUI 共用的学籍 reader 按账号解析本人学号，只查询综测学年开始年（`year-end - 1`）的秋季体测结果；多学年响应须精确匹配目标学年。返回 `data.tice.source` 为 `live`、`local` 或 `exempt`。实时值覆盖本次测算的体育基分，但不会保存到账本；无本人学籍缓存、查无有效分数或网络失败时保留本地手填值，并用 `refresh: unavailable` 标注。严格离线读取不联网，不能与该选项同用。

需要写入时显式调用 `zongce tice save`。GUI 与 CLI 均经 AppKernel 按账号解析并核验本人学籍；远端只接受目标学年的成绩，不以其它学年的单条结果回填。成功返回 `status: saved` 和 `score`，离线综测随后读取同一分数。已标记免测或在查询期间勾选免测则返回 `status: exempt`，不改账本；没有有效成绩返回 `unavailable`，请求失败返回 `network`，均不改账本。该命令可能覆盖此前保存的非免测分数，GUI 仍保护当前页面会话中已手改的体测输入。

`zongce --refresh-curriculum` 按 GUI 的缓存优先口径补取综测学年加权所需的本专业实践环节，用于排除不计入加权的课程。它不刷新教务成绩、不取理论课程表；已有手填加权值时不会补取。未指定该选项时只用本地缓存。`zongce` 返回计入的德育及智育竞赛材料 ID；完整账本、材料类别和附件由 `materials` 读取或维护。

AI 配置档的 `--stdin` 只接受管道或重定向的一行 UTF-8 JSON；不要把密钥写进命令行。新建时默认采用 GUI 的首个供应商预设，也可传 `presetId`（如 `ollama` 或 `custom`；自定义需给 `baseUrl`）。编辑是局部更新，未传字段保持原值；显式传空 `apiKey` 清除已保存的密钥时须加 `--force`。删除须加 `--force`，删除当前配置后按 GUI 规则回落到第一套。三个写操作都不用网络，不接受 `--cached` / `--no-refresh`。

`ai profile PROFILE_ID --show-sensitive [--cached]` 离线读取单个已保存配置档的编辑字段。JSON 的 `endpoint` 保留 HTTP(S) 地址的路径，省略 URL 用户信息、查询参数和片段。`extraSystemPrompt` 保留存档中的换行和空白。输出排除已配置的 API Key，`--human` 只显示摘要。

要应用供应商默认值，用 `ai edit PROFILE_ID --stdin --apply-preset`，并在 JSON 中给 `presetId`。它与 GUI 共用同一条切换规则：重置名称和端点，有默认主模型时替换主模型，清空视觉模型，然后叠加显式输入字段。自定义没有默认主模型，且须提供 `baseUrl`。旧密钥不随供应商或请求地址迁移；不提供新密钥且会清除已保存密钥时，须加 `--force`。应用预设不联网，连接测试仍须另起命令。

- `ai models` 与 GUI 一样把实时模型放在前面、供应商预设补在后面并去重。`connected` 为 `true`（请求成功）、`false`（请求失败，回落预设）或 `null`（离线或缺地址/密钥，未发请求）。
- `modelOptions.sourceByModel` 区分实时项（`live`）与预设建议（`preset`），`liveCount` 是限量展示前通过 CLI 隐私筛选的非空去重模型数；`message` 与 GUI 共用，人读模式也显示此说明。请求成功但没有可用模型名时，仍可能只显示预设建议。
- `ai test` 只请求该配置档的模型列表，不发送对话；连接成功即返回 `connected: true`，即使模型列表为空。缺配置返回 `unavailable`，连接失败返回 `network_failed`，离线参数返回 `cache_miss`。
- 草稿探测与 `create --stdin` 使用同一输入字段和预设默认值，不能同时给配置档 ID；会把草稿提供的密钥发送给草稿选定的端点。输出用 `draft: true` 代替 `profileId`，不回显私有端点或密钥。离线草稿候选只用预设，不发请求。

窗口与托盘偏好使用 GUI 原有的本地存储。`settings show` 的 `windowBar` 包含风格、交换开关、推导出的三键实际位置和关闭行为；`windowBarOptions` 返回 GUI 同源的风格候选（`id`、`label`、`description`、`defaultButtonsOnLeft`）。`settings set` 支持 `window_buttons_style windows|mac`、`window_swap_sides true|false`、`window_close_to_tray true|false`。Windows GUI 运行时可委托给 GUI 内核，见 §55.4 的运行中设置例外；GUI 未运行时只落盘，启动时加载。

主页外观与 GUI 共用原有存储及读取口径。`settings show --json` 保留 `homeLayout`，并在 `homeAppearance` 下返回侧栏位置、窄窗自动收起、区域卡片形态、间距、圆角、各自的阴影与毛玻璃开关，以及两块共用的毛玻璃强度。通过 `settings set` 写入，完整键名和值域见 `settings --help`。例如 `settings set home_card_style both`。设置可在 GUI 下次加载偏好时读回；不要求 GUI 同时运行。

`settings show --json --cached` 的 `homeLayoutOptions` 按 GUI 顺序列出宫格与导航栏（`{id, label, description}`）。`homeAppearanceOptions.sidebarLayout` 给出桌面最小宽度 `desktopMinWidth`（600 逻辑像素）；`sidebarSide.choices` 按上、下、左、右返回方向及 `mobilePresentation`（上下为 `inline`，左右为 `drawer`）。`autoCollapseSidebar.desktopWidthLessThan` 是桌面自动收起的严格上界（900 逻辑像素，需打开该偏好且无手动覆盖）；移动端默认收起，不受该偏好影响。方向与自动收起的 `visibleInSettings` 只由已保存的布局决定，不表示 GUI 窗口当前呈现形态，也不改变 CLI 可写范围。

入馆教育当前模式仍在 `libraryEducationAnswerMode`，`libraryEducationAnswerModeOptions` 返回 GUI 同源、同顺序的 `{id, label, description}`。查看模式与候选不启动答题、不联网。

`settings show` 的 `bottomNavOptionsBySlot` 按 `center` / `left` / `right` 返回 GUI 底栏选择器的候选项，沿用 `{id, label}` 和原显示顺序。中央有 6 项，两侧各有全目录 8 项；`bottomNavOptions` 仍返回完整目录。分槽候选只描述 GUI 选择器，不改变 `bottom_nav_items` 接受已登记 ID 的兼容规则，也不会重写旧存档。

`settings show --cached` 的 `bottomNav` 仍是已保存的配置；`bottomNavAvailability.status=disabled` 表示当前版本不显示底栏，配置可保存但暂不生效。JSON 的 `description`、`--human` 和 GUI 设置页共用说明，实际显示也受同一状态控制。用隔离 Hive 目录的独立 CLI 进程验证过中央排序、隐藏左圆钮、保留右圆钮及停用状态；未恢复底栏或改变存储格式。

`settings show --json --cached` 的 `backgroundOptions` 返回遮罩和背景模糊滑杆的范围、步长、默认档，以及是否已设置至少一张背景图。`homeAppearanceOptions` 返回区域卡片样式的 `{id, label, description}`，间距与圆角的 `stops` 和默认档，以及共用毛玻璃滑杆的范围、步长及默认档。`enabledInSettings` 表示 GUI 控件是否可调，不代表当前画面一定应用了该效果，也不改变现有 `settings set` 的校验。当前配置仍分别在 `background` 与 `homeAppearance`，不输出本机图片路径。

`settings show --cached` 的 `alertOptions` 返回 GUI 同源的电费判断方式（`{id, label}`）、电费余量档位（度）和时间档位（天）、网费提前提醒档位（天），以及手动网费到期日选择器的 `firstDate` / `lastDate` / `initialDate`（本地日历日期）。范围外的存档日期仍作为实际配置返回，只有选择器初始日期夹在范围内；查看不改写存档，也不限制原有 `settings set` 可接受的自定义值。

`settings show --json` 亦可离线读取 `classReminderOptions`（课前提前量）和 `chaoxingNoticePushOptions`（学习通检查间隔）。两者按 GUI 档位顺序返回 `{minutes, label}`，与当前已选的 `classReminder` / `chaoxingNoticePush` 分开；只读查看不排期、不发送通知。

主题偏好和 GUI 共用存档及解析规则：读到缺失或无法识别的值时，模式回落到 `system`，强调色回落到 `campusRed`，互不影响。读取不修写存档；显式设置仍拒绝无效值。

`settings show --json --cached` 按 GUI 顺序返回 `themeModeOptionDetails`（`{id, label, description}`）与 `themeAccentOptionDetails`（`{id, label}`）；两端共用纯 Dart 的选项文案。原 `themeModeOptions`、`themeAccentOptions` 继续返回 ID 数组。已用隔离数据目录及独立 CLI 进程验证默认档、详情字段、旧字段兼容，以及写入后跨进程读回。

`settings show --json --cached` 的 `homeworkDeadlineOptions` 返回首页作业倒计时的整数天阈值范围（`thresholdDays: {min, max}`，含两端），以及阈值前后共用、按 GUI 顺序排列的 `formats`（`{id, label}`）。实际选值仍在 `homeworkDeadline` 中；选项查询不修改存档。

### 首页宫格聚合布局

布局沿用 GUI 的独立本地 Hive box/key，不参与云同步。

- `settings home-grid show [--cols 1..6]` 返回 `savedLayout`（无自定义存档时为 `null`）和服务目录；仅指定列数时才返回 `displayLayout`，按 GUI 的 `forDisplay → reconcile → fitTo` 计算。
- `settings home-grid apply --stdin` 严格校验一行 v1 JSON。允许省略当前服务，但拒绝未知标题；非法输入不会覆盖存档。
- `settings home-grid reset --force` 删除自定义布局。离线模式拒绝写入；GUI 重新加载或重启后读取变更。
- `settings home-grid edit --stdin` 读取一行 JSON：expectedSavedLayout（当前存档对象或默认布局 null）、cols（GUI 显示列数）及操作。拖动用零基 from / to 坐标，可选 single:true 抽出单格、edge:left|right|top|bottom 在目标外露边合并；cuts 用相邻坐标对列表沿内部缝拆卡。移动、碰撞挤开、合并、抽格及有效缝拆分均调用 GUI 同一套纯 Dart 领域逻辑；非法落点不写入，合并必须落到指定外露边。
- edit 对存档做乐观比较；存档与 expectedSavedLayout 不符时返回稳定 usage 错误及 error.details.reason=home_grid_conflict，不覆盖新值。撤销时，把 edit 返回的 savedLayout 作为 settings home-grid undo --stdin 的 expectedSavedLayout，previousSavedLayout 原名传入（null 表示恢复默认）。撤销时再次比较当前存档。CLI 与 GUI 共用 Hive 存档但不是跨进程实时同步，操作前应退出 GUI。

GUI 编辑模式、拿起和拖动的视觉反馈属于 GUI 临时状态，不要求持久化为 CLI 设置。业务动作由两端共用的纯 Dart 领域编辑器处理；`show --cols` 是按 GUI 规则生成的只读显示布局，不会保存。


`reconcile` 会剔除当前 GUI 服务目录中已删除的旧入口，再把当前目录缺失的服务补到空位；这与导入校验不同，导入只接受当前已知标题。窄列预览按阅读序填充空位，因此未自定义位置的服务可能排在原有聚合卡前面。

校区地图风格复用 GUI 的 campusMapPrefs Hive box 与 style key。风格身份、显示名、副标题、other 切换和存档解析位于纯 Dart 的 campus_map_preference.dart，供 GUI store 与内核共同使用；Flutter presentation 层只补图标和渲染色板适配。settings show 返回 campusMapStyle（light / dark；null 表示跟随主题）以及 campusMapStyleOptions（跟随系统、浅色/日间、深色/夜间）；settings set campus_map_style light|dark|follow-theme 可修改或清除该偏好。

`settings show` 的 `campusEffects` 与 GUI「生效范围」共用校区领域投影：`electricityBinding.status` 分为 `unset`（未设校区）、`unsupported`（该校区没有宿舍电费服务）和 `available`（有 `defaultCampusId` / `defaultCampusLabel`）；此默认值仅是没有已选或已绑校区时的回退。`pinnedAddress` 是置顶的学校地址条目名（无则为 null），`pinnedMapEntries` 是置顶地图条目名列表（无则为空）。`display` 返回 GUI 同源的 `title` 与三条 `lines`，`--human` 显示同一说明。

`campus hint` 返回本地 `myCampus`、`source` 和当前账号的数据中心 `centerCampus`。两边都有可识别的校区且不同才返回 `conflict: true`，与 GUI 并列提示同口径；取不到可识别校区时 `centerCampus` 为 `null`，不返回原始个人表单。`hint` 不写校区偏好、不接受离线参数；要补空请显式用 `campus sync`，另以 `filledFromCenter` 表示是否补齐。`settings show` 仍不联网。

`campus hint` 与 `campus sync` 另返回 `display.subtitle`。已保存时，副标题与设置页共用领域规则：标注「数据中心」或「手动设置」，与数据中心不一致时并列显示对方校区；旧存档没有来源也按手动设置展示。未保存时，CLI 显示「未设置」并在有值时注明数据中心校区，不使用 GUI 的「正在采用」交互文案。`hint --human` 显示同一副标题。补空、冲突和旧存档已用合成资料回归，不代表真实账号或数据中心验收。

应用背景复用 GUI 原有的存储和默认值。`settings set background_app_image PATH` / `background_splash_image PATH` 只保存指向已存在文件的绝对路径，不复制或删除原文件；设为 `none` 清除引用。遮罩键 `background_overlay_alpha` 接受 0.65–1.0 或 `default`（浅色 0.85、深色 0.88）；`background_blur` 接受 0–30 的整数。`settings show` 和 AI 的设置摘要均不返回图片路径，只有显式的 `settings background` 会返回；历史开屏图仍可维护，但启动直接进主页，不使用该图。

`settings reset KEY` 对应 GUI 的五个单项「恢复默认」按钮：`background_overlay_alpha` 清除覆盖（浅色 0.85、深色 0.88），`background_blur` 恢复为 0，`home_card_gap` 和 `home_card_radius` 恢复为 8，`home_card_glass_blur` 恢复为 12。仅写指定项，返回 `settings show` 同款摘要；不接受 `--cached`，不重置其他偏好、历史图片或宫格布局。原有 `settings set background_overlay_alpha default` 可继续使用。

`settings background` 的 `appImageStatus` / `splashImageStatus` 分别返回 `not_set`（未配置路径）、`present`（文件存在）或 `unavailable`（有配置但查不到文件），与 GUI 的背景图行共用判定。`--human` 同样提示「读不到这个文件」。检查只查文件是否存在，不验证图片能否解码，不改偏好；文件移走时仍保留之前的路径。

`settings ims-session` 的 `display` 和 `--human` 复用 GUI 的会话卡标题、签发时间文案和刷新说明；在线刷新成功时还返回同源的 `display.refreshOutcome`，仅查询本地状态时为 `null`。刷新失败的稳定错误详情包含 `probe`、同源 `probeLabel` 与失败版 `refreshOutcome`，对应 GUI 卡片的最近探活文案及 SnackBar 结果，不输出令牌、令牌掩码、原始异常或 GUI 页内的临时历史。`issuedAt` 仍是供脚本使用的原始时间字段。

`settings ims-session` 默认执行 `status`，支持 `--cached`，返回 `account`、`hasSession`、`phase`、`issuedAt` 和与 GUI 共用的本地状态标签 `statusLabel`。未选账号时仍返回状态：`account: null`、`hasSession: false`、`phase: empty`（未就绪）；不联网、不认领旧版无账号令牌。显式指定未保存的账号仍报 `not_logged_in`。`hasSession` 只表示本地有票，不代表服务器已验证；重启后 `issuedAt` 可以为空。`refresh` 需要已保存账号，不支持离线参数，和设置页共用先探活、按需换票的流程，成功时额外返回 `probe`（`alive` / `expired` / `noSession` / `unknown`）、GUI 同源的 `probeLabel` 及 `renewed`。两个标签只用于展示，脚本仍按 `phase` 和 `probe` 分流。续期失败时 `error.details.probe` 保留探活结论；CLI 不输出令牌（含掩码）、回跳地址或远端原始错误，也不把 GUI 页内的最近探活记录当作跨进程状态。`--account` 仅选定操作对象，不切换当前账号。

`grades` 默认查入学以来的有效成绩，主修、辅修和微专全选。指定学年用起始年份，例如 `grades --term semester --academic-year 2025 --semester 2 --programs minor --raw`。学年、学期、修读类型、原始/有效成绩和不及格筛选共用 GUI 的教务查询与缓存键。离线时只要显式传入学年、具体学期、修读类型、`--raw` 或 `--only-failed`，必须精确命中，否则返回 `cache_miss`；只传 `--term` 或使用默认参数仍保留历史兼容回退。JSON 的 `meta` 筛选值表示请求；离线的 `cacheExactMatch` 与 `cacheKey` 标注实际命中，回退结果不代表请求范围。

`grades --sort contribution:desc` 等排序与界面共用 `GradesReport`；不传排序时保持教务顺序，同值保持原顺序，按贡献排序时实践课恒在最后。`data.overview` 是成绩页的课程数、总学分、课程加权与 GPA；实践课仍在明细里，其 `contribution` 为 `null`。`meta.practiceExclusions` 标注使用本专业培养方案（`curriculum`）还是历史名单（`fallback`），离线不会为补培养方案而联网。`data.summary` 保留旧 CLI 算法供已有脚本使用，不能视为成绩页总览；行级 `failed` 使用统一的挂科判据。

`data.recommendation` 是按成绩页原成绩计算的推免加权与主干/非主干明细；没有课程地位表或没有可计入课程时为 `null`。行级 `courseImportance` 为 `core`、`general`、`unknown` 或 `null`（未匹配到培养方案条目）。`grades --cached --retake-json '{"DEMO-CORE":95}'` 按课程代码设置本次模拟分数，离线要求精确命中，未知课程代码返回 `usage`。模拟值仅反映在 `simulatedScore`、课程加权、GPA、贡献值和对应排序中，不写回、不改变教务原成绩、绩点、挂科口径或推免加权。省略该参数即按原成绩计算。

`grades` 联网刷新发现新增或撤回课程时，`changeNotice` 与 GUI 共用标题和摘要，`--human` 也显示提示。`changes.new` 和 `changes.removed` 仍提供原始名单。首次查询、成绩无变动和离线读缓存时，`changeNotice` 为 `null`。

选课命令读取教务「本学期选课结果」「入学以来正选结果」「被取消课程」及 GUI 已使用的轮次、额度、筛选项查询；JSON 业务数据仅输出解析后的学期、学分统计与课程字段，
取消课程含原因，不输出原始 HTML、表格格子、内部备注、学号或轮次内部标识。

`optional` 和 `submit-preview` 的课程对象保留教务原始 `status`，另返回与 GUI「已选」标签同源的布尔值 `alreadySelected`；「未选中」不算已选。该字段只是列表状态，不代表教务已批准选课，不替代预检和写前核验。默认课程范围与年级/专业适用范围也由两端共享。

`optional` 的 `courses[].display` 和 `--human` 共用 GUI 的课程名、课程代码／学分／学时／属性／类别／选课方式摘要，以及「已选／选择」文案。原始状态和数字字段仍保留；「选择」是界面入口，不代表该轮次或教学班已获提交许可，也不产生额外请求。

`optional --with-credit-targets` 在依据齐全时，除原有归类字段外，另返回 `creditTarget.displayText`：与 GUI 同源地说明抵扣哪项、该项已修满不抵扣别项，或无法识别。依据不齐时保留课程列表，不生成逐门标签。

`session` 的 `window.label`、`window.dailyLabel` 和 `scopeLabel` 对应 GUI 选课状态卡。无有效轮次时保留 `ok:false` 和 `unavailableReason:session_not_available`，另附两端共用的 `availabilityNotice`（`code`、`message`）；仅当教务提示完整匹配「不在选课时间内」时返回 `outside_selection_time`，其他情况回退为 `session_not_available`，不透传原始诊断。GUI 与 `session`、`scopes`、`optional` 共用同一份轮次范围配对规则：缺名回退到同位置的范围码；没有轮次范围时，范围选择回退到教务下拉。
`quota` 保留教务原字段，另返回和 GUI 共用的 `creditSummary`；`requiredCredits` 是应修学分，不是选课上限。`progress` 为 0–1 的比例，没有有效分母时为 `null`。`display` 和 `--human` 使用 GUI 同源的已选学分、门数、应修学分及费用文案。GUI 不显示额度摘要时 `creditSummary` 与 `display` 均为 `null`；明确的零学分仍显示为「已选 0 学分」。

历史结果优先使用选课轮次提供的学号，否则只回退到能确认归属的本人学籍缓存。取不到时不请求历史报表：GUI 提示同步学籍，CLI 返回 `unavailable`；教务正常返回空表才是空结果。
`timetable` 与 `expansion` 支持 `--channel plan|cross-grade`，返回 `total`（教务总数）、当前页 `count` 和结构化 `rows`；分页时 `total` 可大于 `count`。缺有效轮次或本人学号时，GUI 展示失败原因，CLI 返回 `unavailable`。两端共用可显示字段；CLI 保留原有数字字段，另在 `rows[].displayValues` 返回非空的学分、已选/可选/限选人数原文（例如「2（待审核）」）；无法转换的数字为 `null`，不猜数值，也不输出整行原始表格。

`cancelled`、`timetable`、`expansion` 也共用空态校验。取消报表只有在报表区域明确显示「没有相关数据」时才算空；课表和扩容需要各自列表编号的总数回调，零条且无课程行才算空。维护页、缺少或错误的列表编号、总数与课程行不符时，GUI 展示错误，CLI 返回 `network_failed`（退出码 4），不透传原始页面。

三个只读报表的行对象另提供与 GUI 共用的 `display`（`title`、`subtitle`、`trailing` 和有序的 `details[{label,value}]`）。`--human` 直接使用这些文字，以及同源的空态和扩容办理说明。原有数值、报表文字和取消原因字段保持不变；不增加请求或写操作。
选课结果的 `remainingCredits` 复用 GUI 的剩余可选学分算法。除 `credit-gap` 外，选课子命令使用 `--cached` 会返回 `cache_miss`。

`course-selection credit-gap --human` 按 GUI 缺口明细逐项显示要求、已修、课程池与已选未考说明；未识别的项明确提示口径未知，不把占位值当成已修学分。待修必修逐门显示课程号、分类、学分及在修／挂科状态（有分数才显示）。JSON 字段、学分计算及离线读取范围不变。

`course-selection result` 和 `all` 与 GUI 共用报表校验：有总门数时必须与解析出的课程数一致；没有门数的历史报表需要可识别的课程行或明确空态。教务单独返回「没有相关数据」也表示空列表。维护页或无法确认完整性的结果返回 `network_failed`（退出码 4），不返回空课程列表或原始 HTML。写后对账仍要求报表、学期及可核对的总门数，不能只靠空态提示。

`result` 与 `all` 的 `display` 返回 GUI 同源的选课统计标签及文案值（`metrics`）、分类学分文案（`categoryLabels`）与已选课程标题（`coursesTitle`，无课程时为 `null`）。`courses[].display` 提供同源的 `subtitle`（课程代码、学分、教师、状态）和 `classLabel`（班号缺失时为 `null`）；课程名、时间地点及原有数值字段仍在原位置。只有成功且确认无课程才返回 `emptyMessage`。没有额外请求，不影响选课或退选。

`course-selection optional` 使用本次查询的轮次状态返回 `windowOpen`。列表非空时 `emptyState` 为 `null`；列表为空时与 GUI 共用判定：`filtered_out`（原始列表有课程，被本地类别/属性筛光，可清空两项，`suggestedAction: "clear_category_attribute"`）、`no_matches`（窗口开放，服务端未返回课程；仅在已限制余量时建议用 `--vacancy false` 重查，`suggestedAction: "include_full_courses"`）、`window_closed`（有效轮次未开放且服务端未返回课程）。无建议时 `suggestedAction` 为 `null`；建议不保证重查会有结果。不额外请求；轮次或查询失败仍按原错误路径返回。

`result --with-drop-status` 和 `all --with-drop-status` 附带当前正选窗口 `dropWindow`（`state` 为 `open`、`closed` 或 `unknown`，另有 `label` 和 `notice`），以及与 GUI 共用条件的逐门 `showsDropMenu`。这是菜单展示状态，不代表教务已批准退选；不会执行退选，也不替代写前核验。未加参数时输出不变；`all` 复用历史结果本来就需要的正选会话，`result` 的附加窗口查询失败时保留课程数据，窗口标为 `unknown`，不透传教务诊断。

`result --with-credit-gap` 和 `all --with-credit-gap` 在原有选课报表中附带 GUI 同源的 `creditGap`，结构与独立 `credit-gap` 命令相同；`--human` 同时显示缺口卡摘要和课程。依据不足时保留课程，缺口为 `ready:false`、`remaining:null`，不当作零学分。可与 `--with-drop-status` 同用；不加参数不额外获取毕业学分报告。
`sjxufe course-selection drop-preview --item-code CODE --course-name NAME` 与 GUI 退选确认弹窗共用只读核对：从最新结果唯一匹配退选码和课程名，返回课程详情、学期及 `writeAttempted:false`。`--human` 同样显示逐门核对文案「我已核对：要退选的是《课程名》」。预览不检查当前退选窗口，不接受 `--force`，也不等于获准退选。结果缺失或不完整返回 `network_failed`；目标找不到、重码或名称不符返回 `unavailable`。

选课和退选预览的 JSON 新增 `confirmation`，与 GUI 确认弹窗共用纯 Dart 核对内容：`title`（标题）、`courseLabel`（课程名与代码）、`details`（有序明细）、`notices`（有序提示，选课为空数组）、`acknowledgement`（勾选文案，不是授权凭据）。明细包含教师和时间地点（有值才显示）；选课附教学班、教材选项；退选附学期、学分、退选码，以及「退选后需要重新选课才能恢复」的提示。既有 JSON 字段与 `--human` 输出不变。合成教务回归验证两种预览均不提交，选课预览也不调用教务预检。
`sjxufe course-selection drop --item-code CODE --course-name NAME --term LABEL --force` 可退选；确认参数取自 `result` 或 `drop-preview`。GUI 和 CLI 共用退选用例：写前重新读取结果，核对课程码唯一、课程名、学期和当前退选窗口；核对失败不发写请求。请求只发一次，即使回执丢失也会重新读取同学期结果对账。若无法验证或发现非目标课程被退，返回 `outcome_unknown`；发现非目标课程被退时附带 `verdict`、`droppedNames` 和 `extraDroppedNames`。
从 `optional` 的结果打开教学班时，可把同一次结果的 `channel`、`scope` 和该课程的 `internalCode` 分别交给 `sections --channel CHANNEL --scope CODE --internal-code CODE`。两端都把课程范围传给内核的教学班查询。CLI 会校验显式范围属于当前选课轮次；省略时与 `optional` 一样取首个范围，无选项时回退 `zxbnj`。响应中的 `scope` 是本次实际查询的范围。

`sections` 保留原有结构化字段，另返回每个教学班与 GUI 共用的 `display.title`（班号和班名）及 `display.details`（教师、时间地点、校区、已选/待定及限选人数）；`--human` 直接显示。只有教务教学班表（6142）明确报告零条且无数据行才返回 GUI 同源的 `emptyMessage`；缺轮次或学号是 `unavailable`，维护页、错表及无法识别的记录是 `network_failed`。教学班报表校验也用于选课预览与提交的读阶段；校验失败不进入教务预检，也不发送选课请求。

`sections` 同时返回此次教学班查询使用的学期 `term`、轮次名称 `round` 和窗口状态 `windowOpen`。窗口关闭仍可返回可读的教学班；这些值只是查询时的状态，不授予写入权限。`form.status` 区分窗口关闭（`window_closed`）、无教学班（`no_sections`）和待填写（`awaiting_input`），并提供与 GUI 共用的按钮文案、必填项、教材选项和三个可选开关；CLI 附带对应的参数名。共享的 `formDefaults` 中 `buyBook:null` 表示必须明确选择，不等于不买教材；`retake`、`recommendSelection`、`allowTimeConflict` 默认均为 `false`。轮次引用仍只从 `submit-preview` 获取。

`sjxufe course-selection submit-preview --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false` 只读核对拟选课程、教学班、学期及当前窗口，返回 `course`、`section`、`options`、轮次名称 `round`、轮次引用 `roundRef` 和 `writeAttempted:false`。接受与 `submit` 相同的范围和布尔选项，但不接受 `--force` 或 `--round-ref`，不调用教务预检或提交接口。轮次引用不直接输出校方内部轮次 ID，也不是授权凭据。`sections` 列表与 `submit-preview` 的教学班对象都保留独立 `time`、`place`，并返回 GUI 同源的上课时间地点文案 `timePlace`。
`sjxufe course-selection submit --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false --round-ref REF --force` 可提交选课。`REF` 取自同一选课入口的预览 `roundRef`；旧脚本需先增加预览步骤。命令要求显式给教材选项和确认，其他布尔选项也须明确为 `true|false`。GUI 与 CLI 共用 `CourseSelectionApplication.submitChecked`：刷新并核对学期、轮次、课程与教学班，读取提交前结果并执行教务预检。即使仍在同一学期且轮次同名，只要轮次实际已换，就在预检和提交前拒绝旧引用，请重新预览。提交仅发送一次，再刷新结果并按课程代码及教学班精确对账；无法确认时返回 `outcome_unknown`，先用同账号运行 `course-selection result` 核对，不要直接重试。扩容审核列表可读，但申请仍须在教务网页操作。

- `competition` 读取本人申请、全校公示（可按学号/姓名/班级筛选）及比赛目录；`publicity-detail ID --type individual|team` 返回公示详情字段、附件地址以及 GUI 同源的 `awardLevel`（赛别 `level`、奖项 `award`、展示文案 `label`，缺项为 `null`）。`publicity --with-awards` 按每行个人/团队类型逐条读取当页等级，不扩展其他详情字段；`competition [applications] --with-awards` 同样按当页实际类型补齐 GUI 行内的 `award`（`score`、是否已评定的 `scored` 及同源显示文案 `label`）。两种列表均用 `awardStatus` 区分 `ok`、`empty`（无可显示值）和 `unavailable`（读取失败）；保留原行序和失败行。不带开关时不追加请求。`application-detail ID` 和 `application-award ID` 先在本人申请列表的指定页唯一确认记录（沿用 `--page`、`--year`、`--name`），再按实际个人/团队类型读取详情或加分明细；未确认则返回 `unavailable`。`awards GAME_ID` 用比赛目录返回的 ID 查询可选奖项及分值。共用 GUI 的 `CompetitionRepository` 与 SSP 会话；无离线数据。
- `competition applications`（也是默认视图）和 `competition publicity` 仅在成功读取的当页没有记录时返回 `items: []` 和 `emptyState: {title, subtitle}`，文案与 GUI 共用。无法识别的列表响应或坏行返回 `network_failed`，不输出上游页面正文；GUI 显示失败及重试。带 `--with-awards` 时行为相同，空页不查详情。已用合成回归验证，未访问真实账号。
- `competition application-award` 保留原有的数字、奖项和服务端 `tiers[].selected`，另在 `display` 返回与 GUI 加分详情共用的分数、评定状态、申报/最终奖项、个人得分文案和分值来源说明。`tiers[].highlighted` 对应 GUI 高亮：优先标记最终奖项，未评定时可标记申报奖项，不代表平台已选定。
- `competition application-detail ID --open-attachment N` 和 `competition publicity-detail ID --open-attachment N` 显式打开本次详情 `attachments` 的第 N 项（从 1 开始，不接受自定义 URL）。本人申请沿用 `--page`、`--year`、`--name`；公示沿用 `--page`、`--student-id`、`--name`、`--class`，`--type` 如指定则用于核对，否则从该页唯一记录识别类型。GUI 与 CLI 共用证书地址校验，只接受 SSP 证书目录下的标准图片链接或站内绝对路径。CLI 不携带 Cookie、不访问附件、不跟踪浏览器跳转；`opened: true` 仅表示已交给系统浏览器，不保证浏览器已加载图片。普通详情的 JSON 不变，也不启动浏览器。
- `competition members` 至少需要 `--name` 或 `--student-id`，也可同时指定；`memberId` 是平台的内部成员 ID，`studentId` 才是学号。
- `competition applicant` 与 GUI「加自己」共用查询：从所选账号已核验归属的学籍缓存取实际学号（不是登录一卡通号），再精确匹配平台成员目录。返回 `member`，字段与 `competition members` 单条一致。学籍缺失或不属本人、目录无法唯一核实或成员 ID 无效时返回 `unavailable`；不接受成员筛选条件，不写入申请。
- `competition apply` 接受 UTF-8 JSON（至多 64 KiB）：`gameId` 为比赛目录的整数 ID，`year`、`gameName` 为目录中的原样文本，`award` 为 `competition awards GAME_ID` 返回的奖项名称，`type` 为 `individual` 或 `team`；可用 `page` 指定比赛目录页（默认 1）。`attachments` 是 1–10 个 JPG/JPEG/PNG 图片路径（单张至多 3 MiB，相对路径从命令当前目录解析）。团队还须提供按排名排序的学号字符串数组 `memberStudentIds`，包含申请人本人；个人申请不填成员。
- 预检示例：`sjxufe competition apply-preview --values application.json --json`。与 `apply` 接收同一份草稿，返回已核对的比赛、奖项、参考分、团队排名顺序及附件数；不上传证书、不提交申请，也不接受 `--force`。参考分不代表审批结果。
- 提交示例：`sjxufe competition apply --values application.json --force --json`。共用 GUI 的检查和写入用例：每次提交都会重新校验草稿，不使用之前的预检结果；确认比赛、奖项和申请人身份后才上传、提交。只在本人申请列表唯一出现新增记录且其申报奖项匹配时返回 `submitted: true`。读回不逐一核验附件或成员。若返回 `outcome_unknown`，先查询本人申请，勿直接重试。
- `competition delete` 的 ID、年份、完整比赛名来自 `competition applications`；须加 `--force`，不接受 `--page`。`competition delete-preview` 用相同参数做只读核对，返回 GUI 同源的标题和后果，不发送删除请求、不接受 `--force`。GUI 与 CLI 共用删除用例，正式删除会重新读取完整筛选列表核对目标（最多 20 页）；目标无法确认时不写。只发一次删除请求，刷新后只有记录 ID 集合恰好少了目标才返回 `deleted: true`。若收到 `outcome_unknown`，先用同账号查询本人申请，不要直接重试。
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
- `tice` 以已保存账号和教务学籍归属确认本人学号，不接受任意学号，成绩响应也需匹配本人。
  在线读取缺少已核验学籍时，与 GUI 共用同账号学籍刷新，核验失败则停止查询体测。省略 `--year` 时选当前学年，
  已超过最后一次测试学年的账号选最后一次测试学年。`tice overall` 与 GUI
  共用四个测试学年的选择、分项权重归一、官方成绩/折算/估分覆盖及毕业总评算法，并读取 GUI
  保存的本人估分。`tice --year YYYY` 保留原来的 `years` 实测字段，另在 `yearReport` 返回
  指定学年同口径总分、七项有效成绩与对应实测值。实测无离线缓存；未来测试学年仅读取本地估分。
  用 `tice estimate list --cached` 离线查看估分；`preview --kind KIND (--raw VALUE 或 --score VALUE) --cached`
  只用本人学籍缓存换算，不联网或写入。`put` 可按同一规则换算并保存；预览、保存和 GUI 都把手填分数限制在 0–100，不改实测分数。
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
- `accounts list --cached` 与「我的 → 账户」用内核的 `readSavedAccountCards` 读同一份账号记录，保留存储顺序和旧 JSON 字段。账号卡增加 `canSignIn`（是否显示登录动作，不代表 CAS 认证能成功）、`avatarKind`（`initial` / `placeholder`）、`avatarInitial`（无首字为 `null`）。这里不使用本地图片头像，不返回路径、口令或令牌。CLI 的 `isCurrent` 以持久化选择为准，不受单次 `--account` 影响；GUI 使用当前进程的响应式账号状态。无账号返回空列表，读取失败返回 `internal`（1）及固定文案，不回显底层数据。已用合成 Hive 数据核对 CLI 结果及 GUI 错误、重试和账号切换显示。
- 本地账号头像也共用：`avatar show --cached` 返回 `kind`（`image` / `initial` / `placeholder`）、
  图片不可用时的 `fallbackKind`，以及本机显示名的 `initial`（无首字为 `null`）。
  与 GUI 首页顶栏共用三档判定，不联网、不读教务学籍；`image` 只表示本机有该账号的文件，
  不验证 GUI 是否能解码。保留 `hasImage` 和图片的 `format`，不返回私有路径。
  `avatar export --output PATH` 显式导出且不覆盖，`avatar set --file PATH` 更换，
  `avatar clear --force` 移除。
  文件位于共享数据目录的 `avatars/`，输出不带头像路径或图片内容。
  升级后由新版 GUI 启动时复制旧版账号仍引用的头像，CLI 不猜旧路径。
  这与学籍证件照不同；`avatar` 不访问学籍证件照。
- `student` 分开返回 `cardNumber`（一卡通号，与 GUI 共用当前账号优先规则）、
  `serialNo`（教务序号）和 `registeredStudentId`（真实学号，缺失为 `null`）。
  历史字段 `studentId` 仍保留缺学号时回填序号的行为；人读输出不把序号显示为学号，AI 投影不增加新字段。
  基础人读输出也显示非空性别和宿舍信息，不需要加 `--full`。
- `student --profile-cards --cached` 返回 `profileHeader` 和 `profileCards`。头部使用 GUI 同源的教务姓名、学院、班级、用户号和学号，缺值留空，不拿当前账号或教务序号补位。头像报告本地图片、姓名首字或通用图标；这里用教务姓名（即使为空），不是首页的本机显示名。不返回图片内容或文件路径。
  10 张卡按 GUI 窄屏顺序排列，
  `column` 标明宽屏时的左右列。行使用 GUI 名称，普通空行的 `value` 为 `''`，
  `displayText` 为「（无）」；宿舍评分、班主任和班主任电话仅有可披露值时才出现。
  也可改用 `--with-data-center` 联网补充；补充源缺失时不会覆盖教务学籍，未取得的来源见
  `dataCenter.unavailableSources`。两种模式均先过滤受控值，再计算行状态、冲突与来源。
  加 `--human` 按头部和卡片输出；未指定 `--profile-cards` 的 JSON 和人读输出不变，AI 工具不请求此视图。
- `student --full` 包含教务学籍中的录取专业和培养对象；入学号、学籍卡编号、入党团时间及
  生源与招生分类须另加 `--show-sensitive --force`，不会进入 AI 工具结果。
  加 `--human` 时同样显示所选分组中的非空学籍字段；账号核验和双确认规则与 JSON 相同。
- GUI 和 CLI 共用的学籍仓库拒绝读取明确属于其他账号的缓存，也不将归属不符的教务响应写入缓存。
  没有账号标记的旧记录可按原口径读取普通信息；显式输出敏感字段前必须核对学籍用户号，
  核对失败返回 `unavailable`，不输出记录。证件照片相关两行在 GUI 中是文本字段，并非可下载的图片附件。
  本人学籍核验且双确认后，`documentPhotos.idPhotoPath` 和 `documentPhotos.idPhotoFront`
  返回 GUI 同源的文本值；兼容字段 `documentPhotoStatus.hasIdPhoto` 和 `documentPhotoStatus.hasIdPhotoFront`
  仍仅表示文本字段是否非空，不验证照片存在或能下载，也不返回图片附件。
  默认、`--full` 单独使用和 AI 工具均不返回此状态。
- `student --with-data-center` 复用 GUI「我的」页的合并规则，学籍优先，不覆盖既有输出。
  `dataCenter.fields` 按字段名返回 `value`、`local`、`remote`、`source`、`state`；未取得或未核实的来源列在
  `unavailableSources`（`basicInfo` 或 `myFields`），不影响其他已取数据。基本信息表单必须返回匹配账号的一卡通号。
  `valueSource` 标明最终展示的值来自 `local` 还是 `dataCenter`；旧字段 `source` 仍是远端补充值的出处。
  人读输出只有采用数据中心的值时才标注远端来源；冲突仍保留学籍值并列出远端值，等值不标为数据中心。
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
  测试通知的 `accepted: true, deliveryConfirmed: false` 表示托盘接受了请求，不保证显示。无匹配宿主与明确拒绝均返回 `unavailable`（退出码 6），`error.details.reason` 分别为 `no_desktop_host` 与 `host_rejected`。请求可能已发出但未收到有效回执时返回 `outcome_unknown`（退出码 7，`receipt_unconfirmed`），不自动重试。
  Windows 桌面宿主用扩展长度路径监听请求目录；数据目录作用域、所有者锁、认领及超时规则不变。
  2026-12-08 用空数据目录和正常 GUI 入口复测：短、长两种本机应用数据路径均可查询窗口和显式退出（进程退出码 0）；
  两类测试通知均获 Windows 接受，未确认实际显示；两类正式检查均返回 `noAccount`，未尝试投递或写账。
  `settings window status` 从运行中的 Windows GUI 读取原生右键托盘菜单的 `trayMenu`，按顺序返回 `id`、`label`、`enabled`、`default`（旧宿主可能不返回此字段）。最小化仍算可见，不等于隐藏；默认项仍可能禁用。窗口 `show` / `hide` 与菜单共用原生操作；`show` 仍可恢复最小化窗口，Windows 决定是否授予前台焦点，`hide` 走托盘首次隐藏提示但不确认气泡是否显示。
  `minimize` / `maximize` / `restore` / `hide` / `show` 的回执将 `accepted`（宿主接收）与 `executionConfirmed`（回执中的原生状态已达到该动作的目标）分开。`maximize` 要求可见、最大化且未最小化；`restore` 要求可见且既未最大化也未最小化；`show` 要求可见且未最小化，可保留最大化。`minimize` 看最小化，`hide` 看不可见。`accepted: true` 与 `executionConfirmed: false` 可以同时出现，此时可用 `status` 再读，不应把回执当作焦点、动画、气泡或动作因果的证明。只读 `status` 不返回 `executionConfirmed`；关闭、退出和导航不因此获得完成确认。
  2026-12-09 用当前工作树构建调试版，使用空账号和独立数据目录：独立 CLI 回读正常显示、最小化、从最小化显示、最大化、隐藏、显示后保留最大化、还原及默认关闭收托盘 8 个状态，与按进程核对的 Win32 窗口状态一致；同时核对原生菜单数据的名称、顺序、默认项及可用状态。显式退出使隐藏进程以 0 退出。未实际打开 Explorer 托盘菜单，也未验证气泡是否显示或焦点是否授予。
  同日另用空账号和隔离数据目录启动调试宿主：`settings window status` 成功，两类测试通知均返回 `unavailable`（退出码 6），显式退出后进程退出码为 0。这次只记录了错误码，不能区分通知请求未找到宿主、宿主明确未接受和回执丢失；未重发，也不能据此判断系统通知是否出现。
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
| 图书馆订阅同步 | libsp_sync_provider.dart | 同步服务与本机存储均由 AppKernel 统一装配；偏好 box 走内核缓存入口，账号级分数估计/综测数据通过内核按原迁移策略打开。GUI / CLI 共用白名单、账号隔离和云端同步服务；本地变更比较不触发旧数据认领 |
| 成绩 / 成绩单 | `grades_repository_provider.dart`、`transcript_providers.dart` | ✅ 成绩仓库、成绩单默认邮箱预览、类型查询及投递均由 GUI / CLI 共用 `AppKernel`；发送前复核邮箱与当前可申请类型 |
| 加权/排名 | `weighted_grade_repository_provider.dart` | ✅ 已上收 |
| 学籍 | `student_info_repository_provider.dart`、`student_info_screen.dart` | 仓库装配与缓存/刷新读取策略由 AppKernel 统一提供；GUI provider 仅跟踪当前账号并适配页面错误，CLI 使用同一读取契约并可显式离线或强制刷新。成绩与培养方案的 CLI 年级推断只走内核的离线学籍读取。数据中心补充字段的远端读取由内核按来源独立处理；GUI 可走 MFA 交互，CLI 不触发 MFA。 |
| 本地账号 | `account_repository_provider.dart`、`account_local_datasource_provider.dart` | GUI、桌面小组件与 CLI 通过 AppKernel 共用账号 box、数据源与仓库装配；账号格式和选中规则不变。 |
| 学院 / 专业目录 | `college_box_provider.dart`、`major_box_provider.dart` | GUI 兼容 provider 的类型化 Hive box 打开统一委托给 AppKernel，与 CLI 使用同一数据目录及锁冲突处理；仓库装配见下方培养方案行。 |
| 培养方案 | `curriculum_repository_provider.dart`、培养方案本地 box providers | ✅ 仓库装配与所有相关 Hive box 打开均经 AppKernel（生成物 hash 偏旧，见文件内注） |
| 毕业学分 | `graduation_requirements_repository_provider.dart`、`credit_progress_provider.dart` | 已共享仓库和报告计算；在线成功后保存同账号要求表结构化快照，CLI 离线可读，快照缺失和损坏分别标记且不影响其他分区 |
| CAS / IMS / SSP | 按账号认证、教务全局会话、综合管理平台各域 provider | 已共享按账号认证仓库及其唯一 `AuthLocalDataSource`、IMS 会话、SSP 仓库、MFA 数据源和独立扫码仓库的装配；GUI 小组件读取认证本地数据也经 `AppKernel.authLocalDataSource()`，不再单独开 box/建实例。口令登录支持短信和扫码二次验证；独立 CAS／微信扫码只观察手机扫码结果，两端均未接入后续账号会话。 |
| 课表 | `schedule_repository_provider.dart`、`dashboard_providers.dart`、`schedule_screen.dart` | CLI、首页今日课程与主课表刷新共用 `ScheduleApplication` 的账号级缓存键优先级和刷新失败回退；GUI / CLI 共用调课记录校验与读写用例，CLI 支持按账号/学期隔离的 list/add/edit/delete；`CachedSchedule` 结果契约位于 domain，CLI 不直接依赖 `schedule/data`；主课表将已加载的学籍号作为首选身份。课表导出目前 GUI 与 CLI 均未实现，不作为 CLI 单边缺口 |
| 电费余额 | `dashboardElectricityProvider` | ✅ GUI 首页与 CLI 共用电量刷新用例、校验/差值规则和同一 24 小时、账号/房间隔离快照；`meta.fetchedAt` 返回读数时间。`overview` 刷新失败但有有效快照时，卡片仍可读（`status: ok`），并返回 `meta.source: cache` 和 `meta.refreshError`；无有效快照时仍是错误。独立 `electricity` 在线失败仍返回错误；`--cached` 严格离线读取 |
| 教务校历 / 节次 | `school_calendar_providers.dart`、`live_class_providers.dart`、`wxcal_providers.dart` | 教务校历仓库与小程序实时/离线安排均由 AppKernel 装配；GUI provider 只保留 GUID 变更失效与生命周期适配；CLI calendar 默认取相同实时优先仓库，`--no-fetch` 严格用快照 |
| 教务公共查询 | `public_query_providers.dart` | GUI provider 与 CLI 共用 `PublicQueryService` / `PublicQueryOptionsService`、IMS 会话及课表解析；CLI 的 `public-options` 覆盖 GUI 使用的 10 类候选项，`account-defaults` 与公共查询页复用年级、学院、专业和跨校区班级匹配；只在不限校区列表找到班级时校区返回 null；输出 `term/grade/campus/college/major/class`，不输出原始学籍。空闲教室和共同空闲输出结构化结果并复用领域算法。`classroom-aliases` 与 GUI 共用 `classroomAliases` / `table`、名称归一、两键登记和实体快照；表是本机全局偏好，不按账号拆分。`free-classroom --room` 支持码、GUI 同源名称和已登记别名，但最终要求实时清单确认教室身份 |
| 综合服务 | 志愿、第二课堂、蛟湖阅读、竞赛各自 provider | SSP 域已共享仓库与会话；首页志愿统计 GUI provider 与 CLI overview 共用 `AppKernel.dashboardVolunteerHours()`；阅读学分平台、畅想之星、入馆教育和数据中心借阅聚合由 AppKernel 统一装配；入馆教育两端共用本地已浏览节点存储和会话重建；阅读学分两端共用实时进度与静态规则；畅想之星两端共用个人会话、数据源及续读位置保存逻辑，均可在前台阅读时发送心跳，两端共用加密页打开逻辑：GUI 内嵌显示，CLI 可按页导出 PNG；竞赛开放本人申请和比赛目录 |
| AA 算账 | `aaDataProvider`、`aaApplicationProvider`、`aaDirectoryApplicationProvider` | GUI / CLI 共用内核按账号装配的 `AaApplication.readLedger()`；CLI 经 `AppKernel.aaLedger()`，GUI 经可注入的应用用例 provider，两端列表均不直接读 store。成员与开销用例同样由 AppKernel 按账号装配。self 只读原账号的本地资料，import-roommates / backfill 始终使用发起时的账号。GUI 名单缓存与数据中心共用，切号后不保留旧账号名单 |
| 推免成绩 | `recommendationStoreProvider`、`recommendationWeightedResultProvider`、`bonusCatalogProvider` | 共用账号级账本、规则解析、加权和 `RecommendationReport`；CLI 报告来自缓存和随包资料，手填记录通过同一账本维护。`failedGrades` 读取 GUI 同源、按账号隔离的成绩缓存并复用挂科判定；`status=available` 且 `records=[]` 才表示已确认无挂科，`status=unavailable` / `records=null` 表示没有可用缓存，不能推断为无挂科 |
| 体测 | `ticeAccountReaderProvider` | GUI 经 provider、CLI 经内核取得同一账号级 reader；按账号核验本人学籍和成功响应的学生身份，不接受调用方传学号。多学年响应按精确学年匹配，不把其他学年的单条成绩当作查询结果；四学年选择、总评和分项估分覆盖共用领域实现，计分标准与官方原文分节共用。CLI 仅查询本人实测，可维护本地估分 |
| 选课 | `courseSelectionRepositoryProvider`、`CourseSelectionApplication` | 仓库与用例由 `AppKernel` 按账号装配；GUI provider 与 CLI 共用会话、学号解析、额度、选项、结果、可选课程、教学班、列表查询、选课/退选的写前核验及写后对账；CLI 与 GUI 共用的查询值类型位于纯 Dart domain（`selection_queries.dart`），不再由 CLI 或 GUI 查询页依赖 repository；CLI 不输出学号或轮次内部标识；扩容申请仍由教务网页处理 |
| 校园网 | `wxcourseDioProvider`、`networkServiceDataSourceProvider`、`networkUsageCardStateProvider`、账单和网络服务 providers | 共用 Dio、自助服务会话、平台标识存储及用量快照；报停、复通、套餐预约、会话下线、设备解绑、修改上网密码和个人资料更新共用内核的本人账号核验与单次提交。个人资料更新要求调用方明确提供四个字段，避免把遗漏值猜成空值；缺页面校验码时不发请求。省略密码、证件号、MAC/IP、设备会话标识、备注、内部 ID 与 csrfToken 等敏感字段。网费 GUI / CLI 通过 AppKernel 获取同一 `NetFeeCheckout` 契约执行微信下单/取码/查单；CLI 不直接依赖收银台 datasource。充值答疑、须知、金额预览与校园卡扣款共用内核；回执不明返回 `outcome_unknown`，取码失败时返回已知订单号，不要重下单。取消预约未接入 GUI 或 CLI |
| 网费余额 | `netFeeSummaryProvider` | ✅ GUI / CLI 共用 `AppKernel` 的双源余额与充值记录汇总、门户回退及账号/GUID 隔离快照；`balanceCard` 返回 GUI 同源的来源、余额变化、更新时间和回退提示，`net-fee --cached` 只读快照、不触发远端请求，也不误报刷新失败 |
| 我的邮箱 | `myMailboxProvider` | ✅ 走 `AppKernel.myMailbox()`；两端共用校园网 Dio 与所选账号校验，CLI 默认掩码密码 |
| 数据中心 | `data_center_providers.dart` | ✅ Dio、按账号会话和仓库由 `AppKernel.dataCenterRepository()` 集中装配；CLI 读取个人视图，并复用 GUI「重新登录」的会话更换路径 |
| 请假 | `leave_providers.dart`、`leave_application_providers.dart`、`leave_flowchart_screen.dart` | 请假流程 gateway、Dio、来源校验拦截器与签名数据源由 `AppKernel` 集中装配；GUI 与 CLI 的草稿 / 预览 / 上传 / 提交统一经账号绑定的 `LeaveApplicationFlow`，不直接操作草稿 store 或 gateway；两端共用按账号草稿存储、校方默认值、材料上传/读取及申请提交。GUI provider 只负责账号/GUID 失效与 Riverpod 生命周期，远程 gateway 在 workflow 首次远程动作时惰性构造。详情时间线共用 `AppKernel.leaveDetailWithApprovals()` 与 `LeaveApprovalTimeline`；证明导出共用 `AppKernel.leaveOfficialProof()` / `AppKernel.buildLeaveProofExport()`，内置图共用 `AppKernel.leaveFlowchart`。两端都不提供撤回。 |
| 校区、站点、随包资料 | 我的校区和网站收藏 provider、地图与百科仓库 | CLI 通过内核偏好能力读取/写入我的校区，不再了解 Hive 键与存储适配器；站点共用收藏存储；GUI 与 CLI 均由 `AppKernel.campusMapRepository()` 装配同一地图仓库，GUI 注入 Flutter asset reader、CLI 使用随包文件；百科 CLI 读文件，GUI 通过 Flutter 资产读取 |
| 学习通 | `chaoxing_dependencies.dart` | 快照存储、HTTP 客户端、CAS 取票与学习通仓库由 `AppKernel` 按账号统一装配；GUI provider 与 CLI 共用仓库；CLI 支持显式刷新与单课程详情，遵守仓库限流及风控策略 |
| 填表助手 | `fillFormDataProvider` | provider 只负责 Riverpod 生命周期、缓存刷新依赖和 GUI 可选数据注入；字段扫描、自动填值和 DOCX 导出统一走 `AppKernel` |

迁移一个域时**别改 provider 名**（`test/cas_login_redirect_test.dart` 用源码文本钉着
`scheduleRepositoryProvider` 这个名字），只改函数体。

### 填表助手的 CLI 契约

- `sjxufe fill-form years --cached` 无需模板或账号，离线列出 GUI 同源的学年候选与 `defaultYearEnd`。候选项的 `yearEnd` 可直接传给其他填表子命令的 `--year`；省略 `--year` 时采用 GUI 同源默认学年，`--refresh-volunteer` 仍必须显式指定 `--year`。

- `sjxufe fill-form inspect --file PATH` 扫描 DOCX 字段，并按 GUI 同源默认学年（可用 `--year YYYY` 覆盖）
  通过 `AppKernel.fillFormData()` 从已解析账号的本地缓存生成建议值，不联网。显式指定学年时须有已保存的当前账号或传入 `--account`；
  省略学年时使用当前已解析账号。无账号仍能给出填表日期等公共建议，姓名等个人字段留空。`sections` 与 GUI 共用分组：正文在前，随后按表在文档中的顺序列出；
  `tableIndex` 从 0 开始，正文为 `null`。`fieldIds` 引用原有 `fields`，`filledCount` 仅统计本次非空建议值，
  不代表建议已写入模板。省略学年也会统计默认学年的非空建议值。
- `inspect` / `preview` 返回源文件名 `fileName`、与 GUI 相同的 `displayTitle`（没有正文标题时回落到文件名）和 `suggestedFileName`。有效 DOCX 未识别到待填项时，`fields: []`，`emptyState.reason: no_fillable_fields`，并提供 GUI 同源的说明与换模板建议；无效 DOCX 返回 `usage`。
- `sjxufe fill-form preview --file PATH [--values JSON_PATH 或 --values-stdin]` 使用与导出相同的字段 ID 校验和合并规则，分别返回 `suggestedValue`、`effectiveValue` 和 `overridden`，并按合并后的非空值计算 `sections[].filledCount` 和 `filledFieldIds`。`canRestore` 与 GUI 的「还原」按钮共用判定；移除该字段的覆盖值后重跑即可还原。空字符串可覆盖自动建议；不接受 `--output`、不生成文件。结果可能含学籍资料和手填内容，应按个人数据保护。
- `inspect`、`preview` 与 `export` 均可在指定学年时加 `--refresh-volunteer`，走 GUI 共用的志愿仓库与校历学年口径；
  不得与 `--cached` / `--no-refresh` 同用。若刷新失败或活动日期不可判定，使用仍有效的同账号同学年快照；
  没有快照则志愿字段留空，其他建议照常生成。JSON 的 `meta.volunteer` 标明 `live` / `cache` / `unavailable`、
  缓存原始时间，以及未能刷新的状态。
- `sjxufe fill-form export --file PATH --output PATH` 从干净模板生成新文件；
  `--values JSON_PATH` 可用字段 id 到文本的 JSON 对象覆盖自动建议值。空字符串表示清除该字段，
  未知字段 id、坏 JSON、非字符串值都返回 `usage`。
- 导出永远不覆盖源模板或已有输出文件；输出文件创建失败也不会把已有文件截断。
  回执同时提供实际保存的 `path` 和 GUI 使用的 `suggestedFileName`；推荐名不会替代显式的 `--output`。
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

- `score-estimate course add --name NAME` 创建课程；`course update COURSE_ID` 编辑；用 `--clear-final-score` 清除期末分。
- `part add COURSE_ID --name NAME` 和 `deadline add COURSE_ID --title TITLE --due-at ISO-8601` 创建子项；`update`、`delete` 以及截止事项的 `done` / `undone` 需要依次提供课程和子项 ID。详细选项见 `sjxufe score-estimate --help`。
- `score-estimate deadline reminders [--course-id ID] [--cached]` 与 GUI 共用提醒计划，返回通知 id、课程 id、截止事项 id、标题、正文及触发时间。先计算全账本的编号、排序和上限，再按课程过滤。`scheduled: false` 表示本次调用没有执行系统排期，不代表系统当前排期状态。
- CLI 的 `deadline add/update/done/undone` 与截止事项删除均返回 `systemRemindersUpdated: false`。Android GUI 在相关页面加载和数据变更时从账本重建并对账系统通知。外部 CLI 写入不会即时触发页面刷新或排期。Windows GUI 当前使用空通知服务，估分截止提醒无系统排期。
- 课程查询的 `deadlines` 沿用 GUI 排序，待办按实际截止时间升序排列，已完成或已过期事项排在后面。每条保留规则锚点 `dueAt` 和上次完成时间 `doneAt`，另返回 `effectiveDueAt`（实际截止）、`doneThisPeriod` 和 `status`，重复事项跨期会重新计算完成状态。
- `part presets --cached` 不需账号，列出 GUI 共用的分项预设及稳定 ID。`part add COURSE_ID --preset ID` 使用预设，显式字段覆盖默认值；`custom` 仍需 `--name`。负计数默认从有效目标值起步；作业预设写学习通来源标记，不发请求。`part bump COURSE_ID PART_ID --delta=-1` 在账本写队列内按最新计数增减，直接分数项返回 `unavailable`。
- `score-estimate memo show|set-text|clear-text|add-images|image-path|image-preview|remove-image` 读写 GUI 共用的本地备忘录。`image-path` 返回本机路径；显式运行 `score-estimate memo image-preview COURSE_ID FILE_NAME --json [--cached]` 可离线读取所选账号与课程中已登记的单张图片，最多 4 MiB，返回按内容识别的 `mimeType` 和原始字节 `base64`，不返回本机路径或备忘录正文，也不修改文件。文件缺失或不可读返回 `cache_miss`，格式不支持或超过上限返回 `unavailable`。
- `course delete-preview COURSE_ID`、`deadline delete-preview COURSE_ID DEADLINE_ID`、`memo remove-image-preview COURSE_ID FILE_NAME` 从当前账号账本只读目标与 GUI 同源的确认说明。实际执行对应 `delete` / `remove-image` 必须显式传 `--force`，并重新校验目标；不存在返回 `unavailable`。课程删除连带平时分项、截止事项和备忘录，图片文件只做尽力清理。备忘录图片预览不找文件，不返回路径或正文。课程和截止事项的结果返回 `systemRemindersUpdated: false`，与截止事项编辑相同。
- `score-estimate sync-credits preview [--cached]` 预览本专业培养方案学分差异；`sync-credits apply [--from-cache]` 写入仍与预览时课程身份及旧学分匹配的课程，避免覆盖预览期间的修改。
- `import-schedule preview` 和 `sync-credits preview` 的 `confirmation` 与 GUI 共用，包含标题、摘要、影响及确认按钮文案；补学分有未匹配课程时另含说明，未匹配课程仍保留原学分。没有待改课程时 `confirmation` 为 `null`。预览不写估分账本，`apply` 的结果和写入规则不变。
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
$dart run --verbosity=error bin\sjxufe.dart status
$dart run --verbosity=error bin\sjxufe.dart grades --cached
$dart run --verbosity=error bin\sjxufe.dart calendar --no-fetch --human

# 给 agent 的稳定形态：编译成独立 exe（不依赖 Dart SDK，受限沙箱里也能跑）
$dart build cli --target=bin/sjxufe.dart
# 产物：build/cli/windows_x64/bundle/bin/sjxufe.exe

# CLI 契约与守卫（假签名密钥仅用于合成 HTTP 夹具）
$dart $snap test test\cli_test.dart test\cli_ai_tool_coverage_test.dart test\cli_kernel_purity_test.dart --concurrency=1 --dart-define=BN_APP_SECRET=synthetic-test-signing-secret

# 从进程入口请求浏览命令帮助：不登录、不启动浏览器
# 依赖已解析时直接运行入口，避免 dart run 的构建钩子提示混入 JSON。
$dart --packages=.dart_tool/package_config.json bin\sjxufe.dart ehall-browser --help --json
$dart --packages=.dart_tool/package_config.json bin\sjxufe.dart chaoxing-browser --help --json
```

⚠ **`dart run` 在受限沙箱里会失败**（`CreateFile failed 5` / `ProcessException`）：
dart 的 native-assets hook 要起子进程、还要走命名管道，被沙箱拦掉。
这不是本项目的 bug —— 受限环境请改用**编译好的 exe**（`dart build cli` 的产物），
它是个普通进程，不受该限制。

`leave detail INSTANCE_ID --with-approvals` 附带 `data.approvals`，不加开关仍不查审批。`items` 是原有审批记录，`trailingNode` 是 GUI 根据最后一条记录的操作显示的「下一步」或「流程已结束」，不是对处理人或后续流程的预测。末条操作缺失时该节点为 `null`。`status` 为 `available`、`empty`（校方成功返回空列表）或 `unavailable`（审批读取失败，保留基本详情）；单独的 `leave approvals` 在读取失败时返回 `network_failed`。

GUI 与 CLI 的列表、详情、审批及签章证明都通过 `AppKernel` 读取。详情的 `hasMaterial` 表示平台记录有上传材料，不返回材料引用；`hasOfficialProof` 表示 GUI 会显示证明入口，不代表 PDF 已生成。CLI 默认省略申请人学号、宿舍、性别及本人/家长电话；只有同时指定 `--show-sensitive --force`，且校方回包的申请人和实例 ID 均与所选账号和所查记录一致才返回。无法核验则返回 `unavailable`，也不继续请求审批记录。

`leave proof-link` 同样必须核验申请人和实例 ID，失败时不请求 PDF、不输出地址。仅在校方响应通过与 GUI 共用的 PDF 检查后才输出链接；普通 `leave proof` 导出仍不回显链接。请勿将 `proof-link` 结果写入共享日志。

请假证明仅在显式指定 `--format png` 时加载 PDFium。将 `PDFIUM_PATH` 指向可信、与程序架构相符的动态库；未设置时，独立 CLI 在 Windows 查找同目录的 `pdfium.dll`，在 Linux 查找可执行文件旁的 `lib/libpdfium.so`。找不到可用库时，在请求学校前返回 `unavailable`，不会自动下载。默认 PDF 导出不依赖 PDFium。
测试时用两次独立运行覆盖两条路径：一次将 `PDFIUM_PATH` 指向可用库以验证 PNG 渲染，另一次显式指向不存在的文件以验证缺库处理；未设置时这两组有条件用例都可能跳过。

请假 `--prefill FILE` 是本次操作使用的 UTF-8 JSON 对象，可覆盖 `sex`、`className`、`dormitory`、`phone`、`parentPhone`；这些字段不会写入草稿。附件必须满足校方格式和大小要求。图片超限时，可从 `leave draft preview` 读取 `materialRequirements.maxBytes`，将该值传给 `leave compress`。压缩不联网、不上传，也不改原图；检查导出图后，另用 `leave draft upload --file IMAGE.jpg --force` 明确上传。上传只接受显式指定的本地文件，不接受校方内部材料引用。若提交返回 `outcome_unknown`，先用 `sjxufe leave list` 核对，不要自动重试。成功结果的 `draftCleared` 表示是否同时清除了本地草稿，不影响已经收到的提交回执。

畅想之星逐书查询不会开启阅读会话、拉取正文或上报页码。`catalog` 的 `entries` 保留完整目录树，`display.rows` 返回与 GUI 同源的章及直接小节、页码文案与条目可跳标记，`display.emptyNote` 和 `--human` 共用合法空目录提示；目录查询不取阅读页数，实际跳转仍受前台阅读器的页数范围约束。`progress` 和 GUI 阅读器共用续读位置解析：有效页码是正整数，缺失、空值或非正整数表示没有续读位置（`page: null`）；请求失败或页码格式异常返回 `network_failed`，不当作无续读位置。`report` 的阅读时长以分钟计，`finished` 采用与 GUI 相同的报告口径。

`cxstar books [CATEGORY_ID] --shelf-group clc|subject|college [--page N]` 省略 ID 时按 GUI 切换体系后的首根规则查询；传入 ID 时，只接受该组中可唯一核对的根分类（对应「全部」）或直属子分类。返回实际使用的 `categoryId`、组的 `key` 和 `label`，以及 `selection` 中的根分类、子分类和 GUI 同源结果栏标题。指定组不存在时返回 `unavailable` 和 `error.details.availableGroups`；分类不匹配、重复、层级过深或为全库 ID 时，也返回 `unavailable`，不再请求书单。不加 `--shelf-group` 的按 ID 直查和全库关键词检索保持原有行为。

`cxstar overview` 和 `cxstar screen` 的阅读记录中，`canOpenReader` 只表示书号通过 GUI 同源校验；`canRequestReport` 还要求当前总览属于个人会话。后者不代表已有报告，也不会触发查询。使用 `--human` 可直接读统计、逐书状态、报告、书单及续读位置；公用会话在统计前说明全校汇总口径。`overview --with-reports` 与 `screen` 区分暂无报告和报告读取失败，单查 `progress` 不开启阅读会话。连续阅读退出时另列文件、计时和保存状态，未确认保存时不要据此自动重发。

`cxstar books` 和 `cxstar search` 的 `resultTitle` 沿用 GUI 结果栏文案：显示核对后的分类名、全部图书或检索词，以及平台返回的总数。保留 `selection.title` 以兼容已有调用。按非零分类 ID 直接查询且未核对分类时，`resultTitle` 为 `null`，不会额外加载分类字典。

书架与搜索结果的 `books[].canOpenReader` 使用与 GUI 书卡相同的书号校验。无效或缺少书号的条目仍可见，但不能打开阅读器；此字段不代表平台授权，也不会发起阅读会话或计时。

书架分类接口明确返回空分类时，默认书单仍可回退到全库；缺少分类组或分类树格式异常时，GUI 和 CLI 共用数据源报告读取失败，默认书单不会误查全库。显式指定分类的书单不依赖分类接口。

`set-progress` 是显式在线写入，需 `--force`。只使用选定账号绑定的个人会话，不回退到未绑定的手工令牌或校园网公用号。一次命令会开启一次阅读会话取得总页数；这一步可能已记入平台阅读记录，即使最终因页码越界而未写入。有效页码从 1 起，收到明确回执才返回 `{bookId, page, saved: true}`；如果发出写请求后回执不明确，返回 `outcome_unknown`，应先用 `progress` 核对，不要盲目重试。命令不会下载正文或持续发送心跳。

GUI 阅读器只用个人会话，在线渲染服务端返回的受保护单页 PDF，并定时发送阅读会话心跳。CLI 的 `page BOOK_ID PAGE --output PATH --force` 可导出单页；`read BOOK_ID --output-dir DIR --force` 支持连续翻页、逐页导出、自动保存续读位与 60 秒心跳，`set-progress` 可单独上报续读位置。开启会话或取页可能计入个人阅读时长，因此三项都要求 `--force`；脚本可显式加 `--stdin`，用管道或重定向逐行发送阅读命令。已有文件不覆盖，退出或超时会停止心跳。内嵌 PDF 渲染仍由 GUI 提供。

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
`data.display.visibleDays` 按周一到周日顺序返回 GUI 实际可见的星期枚举，`data.display.showGridLines`
返回共用的表格线偏好。关闭周末显示只收起没有课格的列：补到周末的课程、还留有停课或已调走占位的列
仍按 GUI 规则保留。带学期日期锚点的模板逐周判断可见范围；无锚点则按模板课格判断。
`days` 仍包含七天，`courses` 的筛选及 `--all` 的含义不变；模板课次不会被这项显示判断重新排期，
`meta.calendar` 仍只描述有日期的周视图采用的校历来源。
当前学期在线周视图使用 GUI 同源的实时优先校历，`--cached` 只读本人课表缓存、调课记录和内置校历。
`today` 与 `live-class` 也共用内核的校历选择；`meta.calendar` 标明实际来源（`live` / `offline-snapshot`）。
`live-class --prefer-cache` 与 GUI 打开实况窗共用账号级课表读取策略：先查本人教务序号对应的缓存，再查本人登录号对应的旧缓存，都没有才请求课表。校历和作息表仍按在线策略读取；不传该选项仍先刷新课表，`--cached` 则全程离线。
`live-class` 的 `current`、`next` 和 `todaySessions` 中的课次保留 `mark` 枚举，另以 `markText` 返回 GUI 同源角标（「调」「停」「补」，正常课次为 `null`）。`display` 返回 GUI 同源的 `startLabel`、`detailText` 和 `statusLabel`：详情含节次、时间、教室及可用的校区和代课教师，停课时改为「本次停课」；状态文案只有正在上课时为「上课中」。`--human` 的今日课程清单复用这些文案，并保留调课角标。
`live-class` 在上课中、等待上课及无后续课程三种状态下都返回完整的 `data.todaySessions`（含停课标记）。`data.preview` 返回与 GUI 实况窗共用的标题、正文和倒计时文案：当天非停课课次都已结束时显示「今日课程已结束」，没有非停课课次时显示「今日无课」，未判定教学周时显示「实况未知」；这三种情况的 `countdownLabel` 均为 null。`data.todayEmptyText` 是与 GUI 共用的今日课程列表空态：未判定教学周时说明未知，已确认空表时给出假期、周末等原因或「今天没有课」；列表非空则为 null。`--human` 同样展示预览标题和正文。读取预览不发送系统通知。
课表已取到但没有匹配的教学周时，GUI 和 CLI 都保留可确定的学期、课表来源和作息表，显示「实况未知」，不把未知课程当作零节课。CLI 返回 `status: unknown`，教学周、`todaySessions`、当前及下一节、倒计时均为 `null`；仅没有课表缓存时，`--cached` 仍返回 `cache_miss`。
每个课次还包含 GUI 同源的节次与时间文案（`periodLabel` / `clockLabel`）、调课指定教师（`teacherOverride`，未指定为 null）及 `status`（`upcoming` / `in_class` / `ended` / `cancelled`）。停课优先于时钟状态，不算正在上课。GUI 和 CLI 均按正在查询的课表学期推算周次，假期不借用上一学期的周次。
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
`schedule --date DATE` 返回与 `--week N` 相同的周课表，不改选中学期，也不与 `--week` 或 `--template` 同用。无法解析返回 `usage` / `invalid_date`；日期不在可选教学周内返回 `usage` / `outside_term`，并附日期范围和教学周上界来源；学期无日期锚点时返回 `unavailable` / `term_dates_unavailable`，仍可按周数查询。错误原因位于 `error.details.reason`。在线以教务周次表优先，离线只用本机课表及内置日期锚点。

课表导出当前两端均未实现，不作为单边缺口。

### 平台 GUID 的 CLI 管理

设置命令提供平台 GUID 状态查看、设置和清除。状态只返回是否已配置及前 8 位掩码；写入通过 stdin 的单行 JSON 接收（guid 字段），不会回显标识。GUI（设置向导、校历、请假、网费）与 CLI 通过同一个内核写入 wxPlatform：可保存原 GUID 或含 GUID 的文本，无有效标识时保留原值。CLI 的空文本也视为无效，清除必须用 `settings guid clear --force`；GUI 保留「留空并保存」或「清除」入口。校历对无效输入在弹窗内提示，格式正确并保存也不代表实时请求已成功。

`settings guid guide --cached` 离线返回与 GUI 向导共用的用途、隐私提醒和清除确认，并说明 CLI 如何通过 stdin 提供已有标识。不读取或修改已保存的标识，不启动微信或自动获取标识；`status`、`set` 和 `clear` 的行为不变。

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
   自动选节时，JSON 的 `autoPeriodSelection` 返回选节时钟 `clock`、起始节的上课时间 `startTime`、
   下一段的起始节与时间 `nextSegment`（没有可显示的下一段时为 `null`），以及与 GUI 共用的 `message`；
   `--human` 也显示同一说明。手选节次和按教室查询不返回该对象，既有 `periods` 不变。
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
   `settings default-building` 先返回校区候选，按已存校区或「我的校区」预选；
   `--campus CODE` 可查询其他校区的楼房。已存楼房不在该校区实时目录时，`buildingCode` 为 null，`saved` 仍返回存档。
   `settings default-building set CAMPUS_CODE BUILDING_CODE` 取同源显示名，只保存可唯一核对的组合；校区或楼房无效返回 `unavailable`，不覆盖旧值。
   楼房目录读取失败返回 `network_failed`（退出码 4），`error.details` 提供 `reason: buildings_unavailable`、`campuses`、`campusCode` 与 `saved`；可据此改查其他校区，失败不会覆盖存档。HTTP 成功且返回 `[]` 是合法空目录；HTTP 失败或正文不是有效 JSON 数组不会被当成空目录，会话失效仍单独归类。CLI 合成响应覆盖异常正文、HTTP 503 和合法空目录，GUI 测试覆盖失败后切换校区；真实教务目录尚未在本轮验收。
   `settings default-building clear` 只清本机设置；离线用 `settings show --cached` 的 `publicQueryDefaultBuilding` 查看存档。
   旧命令 `settings set public_query_default_building JSON|none` 保留兼容，但不会查询实时目录。
   校历显示通过 `calendarDisplay` 返回当前设置；`calendar_badge_style` 接受 `underNumber`、`cornerTag`、`filledCell`，`calendar_always_show_military` 与 `calendar_filter_by_category` 接受 `true` 或 `false`。与 GUI 共用原有存储，由内核打开 Hive box；只改显示偏好，不改校历数据或课表判定。在线 `calendar.months[].dayMarks[]` 由相同 `CalendarMarkIndex` 生成（字段：`date/kind/badge/label/calendarKind/reason/events`）；未在教务校历周格中出现的当月日期也会投影，保留官方事件详情并按 GUI 规则过滤人群。学籍仅读取当前账号归属正确的本地缓存，不会为角标联网刷新。

   `calendar day` 与 GUI 月格及日期详情一致。取得目标月后，即使教务月历缺少当天的格子，`dayMark` 仍与月视图中的同日投影一致，且 `weekNo` 和 `dayMark.calendarKind` 为 `null`。整月缺失且无逐日官方安排覆盖时，返回 `calendarCoverage: month_missing` 和 `dayMark: null`。合成回归用例覆盖了这两种情况。
   `calendar` 与 GUI 一样用内置学期快照确定当下学期、默认查询学期与教学周，实时小程序安排只用于官方安排、事件和角标，不改变教学周锚点。显式 `--year` / `--term` 只改变查询对象，不改变当下学期或周次。
   `meta.source` 保留教务月历的原有语义；`meta.arrangementSource` 单独标明小程序官方安排的实际来源（`network` / `snapshot`）。GUI 来源徽标和课表校历效应也以同一内核结果为准；有 GUID 不等于成功读到实时数据。
   `arrangement.style` 区分原文、逐行事件、分节表格和无文字（`paragraph` / `lines` / `table` / `empty`）；`arrangementEmptyReason` 与 GUI 共用同一判定（`summerNotProvided` / `termNotFound` / `noText`，否则为 `null`）。`--human` 输出历史通知全文，或按日期列出全部事件与适用人群，不再截断为前 20 条。
3. `electricity` 区分**本地宿舍记忆**（GUI/CLI 共用 `electricityBinding` box，key = 学号）
   与**服务端绑定**。`select` 不改校方记录；`bind --force` 不用 GUID 替换显式选定的已保存账号，
   收到确认后才更新本机宿舍记忆（`remembered` 表示是否写入成功）。回执不明确时返回
   `outcome_unknown`，不自动重试；先用 `electricity check ROOM_ID` 核对目标房间。
   `electricity recharge-options` 与 GUI 共用内核的充值服务，要求所选账号已保存在本机、平台 GUID 已配置，且平台解析出的账号与所选账号一致。返回校方充值服务的 `room.roomId`（不是本机选房目录 ID）、房间名称和金额上下限。`channels` 列出 GUI 同源的已知渠道键、名称和 `available`；`methods` 仍只列可提交的方式。微信不可用，校园卡须唯一且为已知校方扣款渠道；不返回凭据或支付地址，不修改本机宿舍记忆，也不发起扣款。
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
8. `rules` 读的是**随包资产**（`assets/rules/meta/rules_catalog.json` + `text/*.md`）。
   `RulesLibrary` 由 `AppKernel.rulesLibrary()` 唯一装配；GUI 通过可覆盖的
   `rulesLibraryProvider` 注入 `rootBundle` reader，CLI 只调用 `AppKernel` 的
   `rulesCatalog()` / `ruleMarkdown()` / `ruleArticle()` 操作。CLI 默认读文件
   （定位逻辑 = 从 cwd / 可执行文件处逐级上溯找 `assets/rules/…`，可用
   `--assets-dir` 指定），不导入规则库数据实现。
   `wiki` 与 `campus-map` 也依赖随包资产（`assets/campus_wiki/`、`assets/campus_map/`、
   `assets/images/campus_maps/`）。
   因此独立发行 CLI 时应随附 `assets/`，或为这些命令显式指定 `--assets-dir`。
   `campus-map official MAP_ID --preview --json` 可离线读取与 GUI 相同的官网原图，返回 `mimeType: image/jpeg` 和 `base64`（最多 4 MiB），不返回本机路径。省略 `--preview` 时仍返回本地文件路径。
   `rules original DOC_ID --preview --json` 可离线取得与 GUI 相同的 PDF 原件，返回 `mimeType: application/pdf` 和 `base64`（原件最多 4 MiB），不返回本机路径、不写文件或启动查看器；不与 `--open`、`--human`、`--output` 同用。GUI 注入随包字节读取器，两端在内核共用 PDF 文件头校验。原有路径和 `--open` 用法不变。

### AI 对话入口、成绩筛选与连接诊断

- GUI 的 `OpenPageTool` 提供需用户点击的页面入口。`ai chat` 的
  `pageHints` 保留服务目录的 `serviceId` 和已注册 CLI 命令组，支持桌面直达的
  服务在终端可读输出中同时给出 `settings window history open-service SERVICE_ID`。
  用户需另行执行；打开结果以桌面宿主回执为准。
- GUI 的 `GetGradesTool` 在筛选后按正学分计算加权平均。`ai chat` 按课程或学期
  筛选时，工具摘要从同一份筛选结果重算 `courses` 与 `weightedAverage`，
  跳过非数值成绩与非正学分，零有效学分返回 `null`。筛选结果超出工具的输出上限时，
  提示缩小查询范围。
- GUI 设置页和 `ai test` 使用同一个模型列表探测。CLI 失败仍使用
  `network_failed`（退出码 4），并通过 `error.details.probeFailure` 和相应提示
  区分凭据、端点、额度、超时、网络不可达、证书和供应商故障。CLI 仅输出本地固定
  分类和提示，供应商返回的原始诊断不进入输出。

### 本轮 GUI 与 CLI 对齐增量

- 入馆教育：`library-edu screen` 仅在「开始全部通过」可用时提供
  `batchPass.startArgv`（含 `exam-pass-all --force`）。`exam-finish` 通过后提供
  `gradesArgv`，回执有下一章时另给 `nextChapterArgv`。执行后续命令时沿用显式指定的 `--account`。
- 校历与阅读：`calendar day` 在目标月有数据但缺当天记录时，仍给出与月视图、GUI 日期详情
  一致的 `dayMark`，`weekNo` 和 `calendarKind` 保持为空；整月缺失且无官方逐日覆盖时，
  `dayMark` 为空。`cxstar catalog` 的 `entries` 和 `display.rows` 均按阅读器的导航范围
  判定 `jumpable`，总页数未知时沿用阅读器的续读页边界。
- 教务查询：`free-classroom` 的整校区报表遇到凭证错误时，提示加 `--building <楼房码>` 重试。
  `schedule --human` 区分刷新失败回退缓存和显式 `--cached`，并继续显示缓存课程。
  培养方案人读输出区分理论表为空与筛选无匹配，符合筛选的实践分组仍会显示。
- 选课：`course-selection credit-gap` 的 `reportReceivedAt` 是本次收到报告的 UTC 时间，
  人读输出显示本地时间，读取缓存时也记录接收时间。`drop-preview` 仅在确认退选窗口开放且
  能从最新结果核对目标时给出预览，无退选请求；窗口关闭或状态未知时分别提示并返回 `unavailable`。
- 学习通作业：平台明确拒绝时，JSON 与人读输出显示共享解析器生成的提示，其中控制字符替换为空格。
  明确拒绝仍为 `unavailable`（退出码 6），回执不明仍为 `outcome_unknown`（退出码 7）。
- AI：`ai chat` 的 `pageHints` 保留 `serviceId`，人读输出为支持桌面直达的服务列出启动命令。
  成绩摘要按课程或学期筛选后的数值成绩及正学分重算加权平均，无有效学分时返回 `null`。
  `ai test` 失败通过 `error.details.probeFailure` 给出分类；`ai models` 实时探测失败仍返回
  预设候选，并提供 `probeFailure` 与固定 `probeHint`。两者均省略供应商原始诊断。
- 桌面通知：同数据目录的 Windows CLI 可通过 IPC 从运行中的 GUI 只读获取当前账号的
  `settings alerts-status` 与 `settings notice-push-status`（支持 `--cached`）。显式指定
  `--account` 时走本地账本。手机端预警和学习通账本、启动器小组件实装数量、手机提醒排期与投递
  属于 Android 运行时；实况窗常驻通知开关属于 GUI 页面会话。桌面侧仅报告本机状态或相应预览。

云同步 `library-sync local-status` 已通过 82 项定向测试。同数据目录的 Windows CLI 在打开 Hive 前通过 IPC 只读获取 GUI 会话快照，快照仅返回 GUI 当前账号范围内的忙碌状态、状态码和操作结果码。
显式 `--account` 的本地比对独立于 GUI 会话。控制器缺席时会话状态为未知，Hive 锁定时本地比对为未知。真实门户登录、交卷、批量通过及实际运行中的 Windows GUI IPC 仍待手动验收。

- 校园网与电费：`network plans` 在 JSON 的 `items[].id` 和人读输出中提供校方资费编号，便于区分同名资费。`electricity screen` 的 `rechargeOptionsAction` 提供只读命令 `["electricity", "recharge-options", "form"]`，执行时沿用同一账号。查看 `screen` 不执行该命令，也不发起充值。
- 设置：`bottom_nav_items` 按 GUI 中央区域的候选规则校验新增项，已保存的旧条目仍可读取、保留和重排。`alerts_net_fee_days` 新写入仅接受 `3/5/7/14/30`，已保存的旧值仍可读取和显示。
- 邮箱与网站导航：`mail` 仅在传入 `--show-password` 且校方确实返回非空密码时报告 `passwordRevealed: true`。Linux 和 macOS 的系统启动器快速返回非零退出码时，`sites open` 返回 `unavailable`。Windows 仍以 Explorer 进程能否启动为交接依据，成功回执不代表网页已加载。
- 学业：`grades` 在线刷新失败后，仅使用账号和查询条件完全匹配的成绩缓存。命中时 JSON 标记缓存来源和刷新错误，人读输出提示已回退缓存。`graduation --human` 展示选修课与实践环节进度。`recommendation` 检出已考核的不及格记录时，在 JSON 和人读输出中提示按推免工作办法一般不具备推免资格，重修通过后仍保留该提示。
- 竞赛奖励：`competition-award record preview` 省略 `tierLabel` 时采用 GUI 表单的默认等次，包括Ⅳ类指导教师等次。无可用默认等次或显式提供无效等次时返回用法错误。

以上新增条目经定向回归验证，涉及服务响应与启动器行为的场景使用合成夹具或测试替身，未访问真实远端服务。
