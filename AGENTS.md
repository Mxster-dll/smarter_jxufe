# SmarterJxUFE · 智慧er江财（Flutter 客户端）— 会话级约定

> 本文件只对本工作区 `<仓库根>` 有效。跨工作区通用的纪律（提问纪律、安装路径、沙箱网络经验）在 `~/.dsh/AGENTS.md`，不重复。
> **本文件是「薄入口」**（维护规则见全局 `~/.dsh/AGENTS.md` 的「自觉维护」节）：只放**每次都要看见**的硬纪律 + 分册索引；**台账与实测过程一律写分册，这里只留指针**。唯一硬约束 = 65536 字节指令预算（**软目标 32 KB，逼近 48 KB 就必须再拆**）—— 超了整份文件任何 agent 都读不到。
> 最近 3 条更新记录（ehall 内嵌网页 / 挂科口径 / 培养方案实践环节）已原文移入 `docs/agents/37-最近更新存档（2026-09-27 及更早）.md` 的「追加存档」节；更早的记录同样在该册。**新增口径请按归置顺序落笔：跨工作区通用→全局；本工作区「每次都要看见」的硬纪律→本文件；台账 / 模块领域口径 / 历史→对应分册。**

## 本文件的用法（2026-09-19 拆册 · 通用约定，不依赖任何工具的私有语法）

- **本文件 = 唯一必读入口**。所有 agent 工具（Claude Code / Codex / Cursor / Gemini CLI / DSH …）都只自动读取工作区根目录的指令文件，且**都受字节预算限制**（DSH 实测上限 **65536 字节**）。拆册前本文件 **488 KB → 87% 的内容任何工具都读不到**；2026-09-11 拆到 33 KB，**2026-10-11 再拆一轮到 26 KB**（§1 / §2 / §3 的台账分别进 §49 / §50）。
- **§1–§3 = 常驻纪律**（本机命令 / VM 探针 / 代码与设计约定）—— **2026-10-11 起这三节只留「每次都要照做」的硬纪律**（含所有「唯一出处 / 唯一实现」铁律）；台账、逐条实测、历史演进进了 **§49（§1·§2 正身）** 与 **§50（§3 正身）**。查细则看每条末尾的指针：§1 / §2 指向 **§49**（§1.3 = 桌面启动 abort 那段实测）；§3 的长条目指向 **§50 的对应子节**（`→ §50.N`，N 见该册的小节标题）。
- **§4–§50 = 分册正文**，在 `docs/agents/<NN>-<标题>.md`，**不自动注入** —— 需要时用读文件工具按需读，路径见文末索引表。
- 交叉引用沿用 `§N` / `§N.M` 节号：查 `§N` → 先看文末索引表定位文件 → 再读。**分册里的节号与标题原样保留，禁止重编号**（代码注释与测试里都有 `§N` 引用，例如 `lib/` 里的 `AGENTS §1.3`、`AGENTS §3.1` —— 这两处仍在本文件）。
- 新增约定先判归属：**「每次都要看见」的硬纪律**写进本文件（§1–§3 的极简条目）；**台账 / 模块领域口径 / 历史**写进对应分册，分册不存在就新建 `docs/agents/<NN>-<标题>.md` 并在索引表登记（NN 取下一个未用节号，**不复用**）。
- ⚠ **拆册 ≠ 丢内容**：搬进分册的原文**一字不改**，节号 / 标题原样保留；只把本文件的指引句改成「见 §N」。
- ⚠ 本文件可能被并行会话同时编辑：改之前先 read，`edit` 报 `file changed since it was read` 就重读再改。

## 1. 本机 Flutter/Dart 命令（重要：`flutter.bat` / `dart.bat` 会卡死）

包装脚本内部会再起一层 PowerShell，实测 120–180s 无输出。**一律直连**：

```powershell
$env:FLUTTER_ROOT='<FLUTTER_ROOT>'; $env:FLUTTER_SUPPRESS_ANALYTICS='true';
$env:FLUTTER_ALREADY_LOCKED='true'
$dart = "$env:FLUTTER_ROOT\bin\cache\dart-sdk\bin\dart.exe"
$snap = "$env:FLUTTER_ROOT\bin\cache\flutter_tools.snapshot"
```

> **本机路径占位（2026-10-11 立 · 用户「本机痕迹也洗一下」）**：本文件与各分册里的
> `<FLUTTER_ROOT>` / `<PYTHON>` / `<INNO>` / `<7ZIP>` / `<仓库根>` / `<仓库外>` / `<下载目录>` / `<参考材料目录>` / `<仓库外的密钥目录>`
> 都是**占位符**，按本机实际路径替换；`%TEMP%` / `%USERPROFILE%` / `%LOCALAPPDATA%` / `%APPDATA%` 是通用环境变量写法，直接用。
> 解析办法：`<FLUTTER_ROOT>` = `where.exe flutter`（或 `$env:FLUTTER_ROOT`）；`<PYTHON>` = `where.exe python`；其余按名字代入。
> 守卫有「本机路径」判据（§34.5 判据 ③）盯着这条：公开仓库里**不许出现「盘符 + 本机目录」**。

| 目的 | 命令 |
|---|---|
| 静态检查 | `& $dart --disable-analytics analyze <paths...>` |
| 测试 | `& $dart $snap test test\xxx_test.dart` |
| 格式化 | `& $dart format <paths>` |

**四条常驻纪律**（细则与实测过程见 §49）：
- **全量测试一律 `--concurrency=1`** —— 默认并发下会 flake，并发失败先单跑复核。
- **长命令一律 `run_in_background: true` + 大超时**；`Select-Object -Last N` 截尾。
- **沙箱**：`dart analyze` 与 `flutter test` 在只读 / workspace-write 下**必被拒**（走命名管道）；
  **只有 `dart test` 真正不受此限**（但 widget 测试要 `flutter_test`，所以多数用例仍得走 snapshot）。
- ⚠ **别对整文件跑 `dart format`**：本机 SDK 是新版 tall style，仓库是旧短样式 → 会顺带重排大量没碰过的代码。
  核对格式用只读的 `dart format --output=show <file>`。

## 2. VM Service 探针（不靠 UI 就能验证真实数据路径）

不靠 UI 验证真实数据路径的手段：python `websocket-client`（`<PYTHON>`）脚本在 `%TEMP%\vmprobe\`。
用法、`evaluate` 的单行约束、库作用域只含直接 import 的名字、取真实 `ProviderContainer` 的走法，
以及**离线读真实 Hive box**（§2.1）—— 全文见 **§49**。

## 3. 代码约定

> **本节的详细台账（实测怎么踩的、怎么绕的、逐条守卫清单）已按「要用时才查」拆进 §50。**
> 下面只留**每次都要照着做**的硬纪律；每条后面标了它在 §50 里的去向。
> ⚠ **「唯一出处 / 唯一实现」这类铁律原文留在本文件**（它们是红线，不是台账）。

- **feature-first**：`lib/features/<模块>/{data,domain,presentation}`；新模块数据层可跨 feature import 既有 domain（已有先例）。
- **模型**：手写 immutable 类 + `copyWith` + `toJson/fromJson`（本模块不用 freezed）；Hive 存 `Box<String>` 单 key JSON 整表读写，损坏/缺字段一律容错（`as num?` + clamp + 默认值），**不要**让旧数据导致崩溃。
- **providers**：`FutureProvider` 链 + `Hive.openBox`（lazy，无需改 `main.dart`）；已有 riverpod_generator 生成的 provider 用 `ref.watch(x.future)`。
- **页面数据自动刷新**：展示**缓存型 `FutureProvider`** 数据的页面必须挂 `PageAutoRefresher`（首次进入 / 从子页面返回 / App 回前台都重取）；能 `await push` 就 `await push` 并撤掉 `subscribeRoute`；用 `invalidateIfLoaded` 而不是裸 `ref.invalidate`；**刷新必须看得见**（「正在更新…」+「更新于 HH:mm:ss」）；畅想之星另有 **1 分钟最小间隔**闸门（`cxstarMinRefreshInterval`，仅限该模块）。→ 全文 §50.1
- **学校时间（学年 / 学期 / 假期）的唯一出处 = `lib/features/school_calendar/`**（2026-09-27 · 用户要求「独立出来被所有模块复用」）：领域 `domain/school_time.dart`（`SchoolYear` / `SchoolBreak` / `SchoolTimeTable` + 学期标识归一 + 兜底 `schoolYearFallback` / `schoolYearOrFallback` / `schoolYearStartOf` / `schoolDayText`）；其它模块**只经** `data/providers/school_time_providers.dart` 的 `schoolTimeTableProvider` 取数；**学年 = 第一学期第一天 ~ 下学年第一天前一天，取不到就 null**；「当下学期」仍旧走 `domain/school_term.dart`；校历页有「学年时间」卡；zongce / 志愿时长的学年窗口已收上来（转发别名）；口径与实测台账见 **§36**。**课表侧另有一层「校历效应」（假期不排课 / 补课日改上被补那天的课 / 隐藏周六周日只在没课时生效），唯一实现 = `school_calendar/domain/calendar_day_effect.dart` + `ims/schedule/domain/schedule_board.dart`，取数入口 = `school_calendar/data/providers/calendar_effect_providers.dart` 的 `calendarDayEffectIndexProvider`，口径全文见 §39。**
- **跨模块「地基件」的唯一实现（2026-09-20 立）**：Cookie 罐 / 自动刷新闸门 / 教务会话失效 / SSO 与 CAS 登录页判据 / 统一认证逐跳循环 / 异常基类 `AppException` / 内嵌网页会话 —— 逐件正文见 **§33.1 表**与 **§40**。
- **依赖纪律（2026-09-20 立 · 架构审查 ① 工程卫生）**：`pubspec.yaml` 只保留**真的被 import 的包**。→ 全文（20 个包怎么删的、CRLF 坑、守卫判据）§50.2
- **三态组件（加载 / 空 / 错误）的唯一实现 = `lib/design/app_states.dart`（2026-09-20 立 · 架构审查 ⑤）**：`AppLoadingState` / `AppErrorState` / `AppEmptyState` 用于**数据区域**的三分支，列表/卡片里用 `compact: true`；**页面结构与可用信息先显示，禁止用全屏加载挡住独立内容；首次缺数据用流光骨架，刷新保留同账号同查询的已有内容，旁置 `AppRefreshIndicator`，狭小区域用 `AppLoadingPulse`**；**错误文案的唯一出口 = `friendlyErrorText(e)`**（不许再写 `Text('加载失败：$e')`）；**重试按钮只在给了 `onRetry` 时才画**；**空态文案要说清是「没有」还是「没取到」**。→ §50.3、渐进加载 §50.16
- **应用启动直达主页（2026-11-12）**：首帧 `HomeStartupScope(child: HomeScreen())`，账号恢复/认证在后台；失败或未登录留在主页用局部提示，不得再用开屏或 CAS 请求挡住首屏。→ §50.16；旧开屏台账 §42 已停用。
- **页面互推走「跳转缝」`lib/core/navigation/service_nav.dart`（2026-09-20 立 · 架构审查 ⑦）**：只放注册表 + 三个动作（`registerServiceScreen` 只有组装根调 / `openServiceScreen` / `resetToServiceScreen` / `replaceServiceScreen`），业务代码只喊 id；**未注册时静默返回**。→ 适用边界、已收口的反向边、守卫 §50.4
- **巨型页面拆分（2026-09-20 立 · 架构审查 ⑥ · ✅ 六个巨型页全部完成）**：三条口径 —— ① 零件要么收显式参数、要么自己 `ref.watch` 取数；② 公开静态量与布局常量留在原类上；③ 方法体内的局部函数随方法体搬走，**不要**单独提取。→ 每个页的拆分明细与迁移脚本安全阀 §50.5
- **设计口径三件（2026-09-20 立 · 架构审查 ⑤-B；都在 `lib/design/`，页面里不要再拼一套）**：**节标题** = `appSectionTitle(context, {required text, trailing, accent})`；**卡片形状** = `kAppCardRadius` / `appCardBorderSide` / `appCardShape(context)` / `appCardTheme`；**响应式断点** = `Breakpoints.narrow`(600) / `tight`(400) / `wide`(720) / `extraWide`(1000)，不许再拿 `constraints.maxWidth` 与三位数字面量比大小。→ 归一前的漂移明细 §50.6
- **色彩**：一律登记在 `lib/design/` —— **功能入口色**走 `feature_palette.dart`；**状态 / 等级 / 标签 / 品牌 / 一次性视觉值**走 `status_palette.dart` 的 `StatusPalette` / `ZongceTone` / `TiceTone` / `MaterialsTone` / `ReadCreditTone` / `PlatformEntryTone`。**页面里不许再写 `Color(0x…)`**（唯一白名单 = 课程色板 `schedule_tone.dart`）。
- **主题「纯白」口径（2026-09-14 立）**：`ColorScheme.fromSeed(seedColor: 校红 #C3282E)` 会按种子色相派生整个中性色系 → 白色实际是 `#FFF8F7`（整页「白里透红」）。已在 `.copyWith()` 里把白色系覆写为中性灰白（R = G = B）：`surface` / `surfaceContainerLowest` = `#FFFFFF`、`surfaceContainerLow` = `#FAFAFA`、`surfaceContainer` = `#F5F5F5`、`surfaceContainerHigh` = `#F0F0F0`、`surfaceContainerHighest` = `#EBEBEB`；**`surfaceTint` 必须设白**。新增任何「白色」都用中性色值，**不要**从 primary 派生；文字色（`onSurface` / `onSurfaceVariant` / `outline`）仍是种子的暖灰 —— 这是用户裁定「只改白色系」的结果，别顺手改。
- **自定义背景与主题色（2026-10-11 立 · 详见 §52 · 三条红线 + 毛玻璃）**：① 背景图 = `lib/design/app_background.dart` 的 `AppBackgroundLayer`（**罩在 `MaterialApp.builder` 里的 `AppWindowChrome` 外面** —— ⚠ 塞进 chrome 的 `child` 会被它那个 `Overlay(initialEntries:)` **冻在首帧**：换图 / 拖遮罩 / 调模糊全都"没反应"，2026-10-11 实测踩过；标题栏画在它上面、不露背景），**垫在卡片下**、遮罩默认浅 `0.85` / 深 `0.88`（两个独立常量）、可调 `0.65~1.0`；**卡片保持不透明** —— 铺背景时只让「页面底那层」透明（主题补丁 `appThemeWithTransparentScaffold` + `CardFrameBackdrop` / 侧栏通栏让位）。② 主题色**只有五档预设**（`lib/design/theme_accent.dart` 的 `ThemeAccent`，**不许任意取色**），**只换 `primary` 那一族**。③ ⚠⚠ **语义色一律不动** —— 五育五色（`ZongceTone`）、等次色、错误红（`AppColors.errorFill` 家族）、及格 / 优秀绿（`TiceTone`）**那些颜色是「意思」不是「装饰」**，换了会让成绩页与综测页说谎（守卫 `test/theme_accent_test.dart` 逐个断言不变）。开屏背景可单独设（留空 = 跟随应用；两张都没设 = 回落图书馆插画，§42）。④ **毛玻璃**（2026-10-11 追加）：**背景图自身**与**两张区域卡**各自可开（滑杆 `0~30σ`，**默认全关**），实现 = `lib/design/glass.dart` 的 `blurSelf`（糊自己）/ `blurBehind`（糊背后，接在 `CardFrame` 的圆角裁剪里），**两处都恒返回同一组件类型、只切 `enabled`**（换组件会重挂子树）；⚠ 卡片毛玻璃时卡底**变半透明**（下限**浅 0.65 / 深 0.70**，正文仍过 WCAG AA）且**不画阴影**（阴影会从半透明底里透进来）。
- **首页服务目录（2026-09-15 重构）**：服务身份 / 标题的唯一纯 Dart 来源 = `lib/features/home/domain/home_service_ids.dart`；GUI 呈现适配器 = `lib/features/home/presentation/home_service_catalog.dart` 的 `homeServiceEntries({required void Function(Widget) push})`，**强调色随条目走**（旧铁律「条目与 `_tileColors` 按索引对齐」已作废）。宫格 = `home_service_grid.dart`、侧栏 = `home_sidebar.dart` 共用这一份；分组 = `HomeServiceGroup{ims, study, campus, info, fillForm}`（**只影响侧栏排版**）。增删入口时同步服务 ID 与 GUI 适配器，并更新 `test/home_tile_alignment_test.dart` 的条目数（现 **33** 条）。CLI 宫格存档、导入、重排共用该身份表及 `HomeGridLayout`。→ 逐条历史 §50「首页服务目录」、§17、§32、§38
- **UI 风格基准 = 首页宫格页**：功能卡 `Card(elevation: 0, shape: appCardShape(context))` + `Clip.antiAlias`；节标题用 `appSectionTitle`；列表 `padding: EdgeInsets.fromLTRB(24, …, 24, 48~96)`；卡间 12；图标 22–24 用 **Material Icons**（不用 emoji）。共享件在 `features/score_estimate/presentation/ge_common.dart`（**兼容别名**，新代码用 `appSectionTitle`）。→ 例外与 Fluent 红线 §50.9
- **卡片右上角纹理（2026-10-12 立 · 用户要求全应用逐处考虑）**：唯一实现 = `lib/design/card_texture.dart`，挂载点 = `app_card.dart` 的 `AppCardShape`（`Material` 的 `foregroundPainter` 会调 `shape.paint`，**改一处 = 全应用所有卡片都有**）。三条红线：**不跟语义色**（恒中性灰）、**小卡自动不画**（宽 <160 或高 <72）、**恒定淡**（浅 4.2% 黑 / 深 5.5% 白）。⚠ **页面里不许再写裸 `Card(` —— 一律 `AppCard(`**（2026-10-12 第二轮用户硬要求「纹理必须在卡片最底层，不能遮挡任何 UI」：`AppCard` 固定 `borderOnForeground: false`，形状先画、内容后画；手写 `Material` 卡也要补 `borderOnForeground: false`）。`CardFrame`（区域 chrome）、首页磁贴（入口）**明确不画**。要例外传 `texture: CardTextureKind.none`。→ 参考图实测、四种画法、逐处决策表、守卫 §54
- **区域级「卡片形态」= `lib/design/card_frame.dart`（2026-10-09 立 · 侧栏视图 · 详见 §44）**：`CardFrame` + `kCardFrameRadius`（= `kAppCardRadius`）+ `kCardFrameShadowsLight·Dark`（**两层**）。⚠ 与 `app_card.dart` **分工别合并**：那是「页面里的一张卡」、**不画阴影**；本件是「把一块**区域**框成卡片」、**带阴影**。→ 四档口径、间距/圆角账、跨轮次的五个坑 §50.8
- **学年选择器 = 共享件 `lib/shared/widgets/academic_year_picker.dart` 的 `AcademicYearPicker`（2026-10-11 立）**：`AcademicYearPicker(compact: …, initialYear: …, onChanged: …)`，横向拖动 / 滚轮 / hover 展开邻年，**触摸端可用**（拖动回调刻意不受 hover 门控）。年份范围只有一份 = `kAcademicYearMin`(2018) / `kAcademicYearMax`(2030)；要按学籍裁剪用 `schoolTermPickerRange(enrollYear:, currentYear:)` 再夹进这个范围。**红线**：页面里**不许再手拼「◀ 2026-2027学年 ▶」那对 `IconButton`**，也不许再各存一份范围。采用点：校历页 / 课表 / 成绩 / 填表助手（口径与收敛台账见 §33.1）。
- **交互必须触摸可用**：手势**不得只挂在 `MouseRegion` hover 开关上**——触摸设备永不产生 hover，被 hover 门控的手势等于没注册。拖拽一律用真实指针事件（`onHorizontalDragStart/Update/End/Cancel`）驱动状态，hover 只做增强。
- **全局偏好入口 = `lib/features/settings/presentation/settings_screen.dart`**（首页齿轮进入）。**新增用户偏好一律收拢到这里，不要再新增 feature-local 设置弹层**；持久化用 Hive `Box<String>` + `ChangeNotifier` + `ChangeNotifierProvider`（**别用 FutureProvider** —— 中间有异步空窗，页面会先闪一次旧值）。→ 共享存储及适用边界、偏好清单、齿轮注入、`SettingsSection` 枚举 §50.11
- **通知 id 区间台账（2026-10-11 立 · 新增通知前先登记）**：实况窗 `8801`、小组件刷新 job `8802`·`8803`、学习通轮询 job `8810`·`8811`、截止提醒 `920000+`、课前提醒 `940000+`、学习通消息 `960000..999999`、**电费 `970000` / 网费 `970001` / 测试 `970002` / 成绩 `972000..976000` / 体测 `977000` / 排名 `977001` / 志愿 `977002` / 成绩分数汇总 `977003`**。全表与口径见 **§51.8**（§46 是学习通那一段的正身）。
- **Dio 引导的唯一入口（2026-10-08 立 · 架构审计第二轮）**：`lib/core/network/dio_factory.dart` 的 `createAppDio({baseUrl, userAgent, headers, connectTimeout = 12s, receiveTimeout = 20s, sendTimeout, followRedirects = true, validateStatus = acceptAnyStatus, responseType, responseDecoder})`，外加 `acceptAnyStatus` / `rejectNon2xxStatus` / `extractCharset` + `gbkAwareResponseDecoder({allowMalformed})`。**默认值取「校园站点抓取」这一族的多数派，少数派一律显式传参**；**唯一例外不套工厂 = AI 客户端**（语义相反）。守卫：除白名单外 `lib/` 下不许再出现 `BaseOptions(`。→ 收敛起点与 GBK 真 bug §50.12
- **桌面窗口标题栏 = 全局一条自绘栏（2026-10-09 立 · Windows 专属 · 详见 §43）**：系统标题栏已隐藏、**系统原生边框保留**（`WM_NCCALCSIZE`），顶部那条栏由 `lib/design/window_title_bar.dart` 画，**命中测试交回系统**（`HTCAPTION`/`HTMINBUTTON`/`HTMAXBUTTON`/`HTCLOSE`）。它挂在 `MaterialApp.builder` 上（**在 Navigator 之上**）→ 页面里 `Navigator.of(context)` 拿不到路由，标题栏内的动作一律用页面自己的 context + `mounted` 守卫。⚠ **通用坑**：`AnimatedAlign`/`AnimatedContainer`/`AnimatedPositioned` 只驱动 RenderObject、**不重建 State** —— 几何上报若只挂在 `build` 里，动画期间原生拿的还是旧矩形。→ 偏好在设置页哪一节、mac 三键留白、32 例守卫 §50.13
- ⚠ **`windows/runner/*.cpp` 是 UTF-8 中文注释**：`windows/runner/CMakeLists.txt` 里已加 `/utf-8`（本工程带 `/WX`，不加的话 MSVC 按 GBK 读源码 → C4819/续行符直接把编译打断）。**新加 C++ 文件不用再加，但别把这条选项删掉。**
- **系统托盘（2026-11-07 立 · Windows 专属 · 详见 §57）**：唯一实现 = 原生 `windows/runner/tray_icon.cpp`（常显图标 / 右键菜单 / `WM_CLOSE` 收托盘 / 气泡）+ Dart `lib/core/desktop/tray_bridge.dart`（`setCloseToTray` / `notify` / 点气泡回调）。四条口径：① 图标**常显**，与「学习通推送 / 通知与预警」两个开关**解耦**（别再拿开关去增删图标）；② ✕ 收不收托盘是设置项 `closeToTray`（**默认收**）—— 原生靠 `WM_CLOSE` 拦截，**「退出」必须先置 `quitting_` 否则退不掉**；③ 最小化**不进**托盘；④ 点图标只还原窗口，**点气泡**才跳页（路由走 `HomeWidgetLauncher.openRoute`）。⚠ 托盘回调消息只发到**顶层窗口**（`WM_APP+21`），别挂到 Flutter 视图子窗口上。
- **CLI 入口与内核（2026-11-04 立 · 用户：「cli 和 gui 不是两个应用，而是同一个应用的不同启动方式」「UI 和 CLI 共同调用内核」）**：GUI = `lib/main.dart`、CLI = `bin/sjxufe.dart`，**都只许调内核** `lib/kernel/app_kernel.dart`（Dio / Hive box / 账号 / 会话 / 各域 repository 的唯一装配处）。三条红线：① `bin/` 与 `lib/kernel/` 的 import 闭包**不许出现 `package:flutter*`**（守卫 `test/cli_kernel_purity_test.dart`）——数据层要诊断输出用 `core/logging/app_log.dart` 的 `appLog`（**别用 `debugPrint`**），Hive 用 `package:hive/hive.dart`（**只有 `hive_initializer.dart` 能用 `hive_flutter`**）；② CLI **stdout 只放结果**（JSON 信封 + 稳定错误码/退出码，agent 靠它分流），诊断走 stderr；③ 改数据层装配时**内核与对应 provider 两处一起看**（迁移进度与命令表见 §55）。

### 3.1 ⚠️ AlertDialog 里禁止放 ListView / GridView / CustomScrollView

`AlertDialog` 恒用 `IntrinsicWidth` 包裹内容，viewport 类组件不支持 intrinsic 尺寸：

```
RenderViewport does not support returning intrinsic dimensions.
Failed assertion: '!semantics.parentDataDirty': is not true.   ← 随后每帧刷屏
```

表现为弹窗永不渲染 → `await showDialog` 永不返回 → 调用方 loading 标志永远为 true（曾导致「从课表导入」**一直转圈**，误判成网络问题）。
**替代**：`AlertDialog(scrollable: true, content: Column(children: [ for (...) ListTile(dense: true, contentPadding: EdgeInsets.zero, …) ])))`，行直接展开，超出交给外层滚动。

### 3.2 提交前隐私闸门（必做 · 2026-09-22 立 · 2026-10-11 扩口径）

2026-09-21 已做过一轮全历史脱敏改写（299 提交）。
**提交前**（不是发版前）走三步，细则与成因见 **§34 提交前隐私纪律**：

1. **跑守卫测试**（~30 秒）：`& $dart $snap test test\privacy_guard_test.dart` —— **红了不许提交**（判据与维护见 §34.5；跑前先停运行中的 `flutter run`，否则争构建目录会挂死）。
   ⚠ 2026-10-11 起**守卫扫仓库根**且**零豁免**，往常驻文档粘真值会被拦（§34.5）。
2. **眼睛过一遍本次范围**：`git status --porcelain` + `git diff --cached --stat`。**不许入库**：`app_data/`、`*.hive`、真机抓包（`*.mitm` / `*.flows` / `captures/`）、`key.properties`、`*.jks`、含明文的脱敏脚本、本地挖掘产物（`dianfei_work/`、`dorm_sheet_*`）；清单见 §34.3。
3. **写入新值一律用合成值**：姓名 `同学甲` / `同学乙`…、学号 `2202500001…`、学籍号 `201600000000…`、身份证 `110101200001010010`、手机 `13800000001…`、地址「江西省南昌市示例区示例路1号示例小区1栋101室」、口令 `Test123456`、票据 `<REDACTED>`（完整映射 §34.4）。
   ⚠ **最容易犯的一条 = 把真机抓包整段粘成 fixture** —— 那是 2026-09-21 泄漏的**唯一入口**；另外**改测试输入要重算派生期望**（DES 对拍值按学号算），掩码 / 截断字面量（`110****0010`、`01234567`）要跟着换。
4. **钩子**：`.githooks/pre-commit`（已入库）自动做「文件名检查 + 跑守卫测试」。**新克隆先启用一次**：`git config core.hooksPath .githooks`。逃生口 = `SKIP_PRIVACY_GUARD=1 git commit …`（只跳守卫测试）/ `git commit --no-verify`（全跳）。
5. **真泄漏了先改口令**，再做工作树脱敏补丁 →（必要时）`git filter-repo` 重写全部历史 + 强推；⚠ GitHub 会保留不可达对象（旧 SHA 仍可取到内容），**彻底清除只有「删除并重建同名仓库」一条路**（止血顺序与四个坑见 §34.7）。

## 分册索引（§4–§59 正身在这里）

| 节 | 标题 | 位置 |
|---|---|---|
| §1 | 本机 Flutter/Dart 命令（重要：`flutter.bat` / `dart.bat` 会卡死） | **本文件（极简版）+ §49 正身** |
| §2 | VM Service 探针（不靠 UI 就能验证真实数据路径） | **本文件（极简版）+ §49 正身** |
| §3 | 代码约定 | **本文件（硬纪律）+ §50 正身**（§3.1 / §3.2 仍在本文件） |
| §4 | 分数估计模块 · 计分与加权口径（领域约定，改动前先看这里） | `docs/agents/04-分数估计模块···计分与加权口径（领域约定，改动前先看这里）.md` |
| §5 | 教务数据来源速查 | `docs/agents/05-教务数据来源速查.md` |
| §6 | 工作区状态 | `docs/agents/06-工作区状态.md` |
| §7 | 校区口径速查（三套命名，勿混用） | `docs/agents/07-校区口径速查（三套命名，勿混用）.md` |
| §8 | 校历「假 / 班」角标口径（改动前必读） | `docs/agents/08-校历「假·班」角标口径（改动前必读）.md` |
| §9 | 「当下学期」唯一口径（课表 / 首页今日课程 / 体测 / 校历共用） | `docs/agents/09-「当下学期」唯一口径（课表·首页今日课程·体测·校历共用）.md` |
| §10 | 桌面小组件（Android）与「装包前必做」纪律 | `docs/agents/10-桌面小组件（Android）与「装包前必做」纪律.md` |
| §11 | 首页顶栏与账号头像口径（2026-09-11 立） | `docs/agents/11-首页顶栏与账号头像口径.md` |
| §12 | IMS 全局会话口径（成绩 / 课表 / 毕业学分 / 培养方案 / 我的 共用 · 2026-09-11 立） | `docs/agents/12-IMS·全局会话口径.md` |
| §13 | Fluent Design（WinUI 3）基础层（2026-09-11 立 · 已采用页 = 毕业学分 §13.2 / 培养方案 §13.9 / **学习通 §13.10**） | `docs/agents/13-Fluent·Design（WinUI·3）基础层.md` |
| §14 | 教务「公共查询」口径（教师 / 班级 / 教室 / 课程课表 + 多班对照找无课时间 · 2026-09-14 立） | `docs/agents/14-教务「公共查询」口径.md` |
| §15 | 教务「选课」口径（网上选课 / 选课结果 / 退选 · 2026-09-14 立） | `docs/agents/15-教务「选课」口径.md` |
| §16 | 卡片风格唯一口径（全应用统一 · 2026-09-15 立） | `docs/agents/16-卡片风格唯一口径.md` |
| §17 | 主页布局 / 宫格排版 / 应用名（2026-09-15 立） | `docs/agents/17-主页布局·宫格排版·应用名.md` |
| §18 | 页面转场唯一口径（2026-09-16 立） | `docs/agents/18-页面转场唯一口径.md` |
| §19 | 侧栏视图的页面 chrome 口径（2026-09-16 立） | `docs/agents/19-侧栏视图的页面·chrome·口径.md` |
| §20 | 学科竞赛（第二课堂 · 申请与公示，2026-09-16 加） | `docs/agents/20-学科竞赛.md` |
| §21 | 小程序三个服务的落地（2026-09-16 · 用户原话：「本科生成绩单实现到现有的成绩页」「还有一个网络服务，整合到现有网费功… | `docs/agents/21-小程序三个服务的落地.md` |
| §22 | 深色模式（2026-09-16 立 · 用户原话：「给应用适配深色模式」） | `docs/agents/22-深色模式.md` |
| §23 | 云同步（用图书馆「我的订阅」当云端存储面 · 2026-09-17 立） | `docs/agents/23-云同步.md` |
| §24 | 材料库「添加材料」向导 + 通用三宫格日期选择器（2026-09-17 立） | `docs/agents/24-材料库「添加材料」向导·+·通用三宫格日期选择器.md` |
| §25 | 浮层定位（RuleTip）（2026-09-17 立） | `docs/agents/25-浮层定位（RuleTip）.md` |
| §26 | 推免成绩 / 竞赛奖励（2026-09-17 加 · 资料库运行时解析） | `docs/agents/26-推免成绩·竞赛奖励.md` |
| §27 | 学科竞赛目录的搜索/识别 + 智育四小项（2026-09-18 立） | `docs/agents/27-学科竞赛目录的搜索·识别·+·智育四小项.md` |
| §28 | 材料库 → 推免加分项 / 竞赛奖励获奖记录「自动带入」（2026-09-18 立 · 用户原话：「我希望推免和竞赛奖励的加分项… | `docs/agents/28-材料库·→·推免加分项·竞赛奖励获奖记录「自动带入」.md` |
| §29 | 内置 AI 助手（2026-09-19 立 · 用户原话：「我们希望增加一个功能，那就是AI融入项目的底层。我们希望添加一个内置… | `docs/agents/29-内置·AI·助手（2026-09-19·立···用户原话：「我们希望增加一个功能，那就是AI融入项目的底层。我们希望添加.md` |
| §30 | 学习通（超星）只读接入（2026-09-19 立 · 用户原话：「我发现了一个接入学习通内容的方法，原智慧江财网页里有一项叫"网… | `docs/agents/30-学习通（超星）只读接入.md` |
| §31 | 公共查询工具化（找空闲教室独立 / 找空教室默认值 · 节次多选 / 分楼层，2026-09-19 一·二轮） | `docs/agents/31-公共查询工具化.md` |
| §32 | 网站导航（全校站点目录 + 星标收藏 · 2026-09-19 立） | `docs/agents/32-网站导航.md` |
| §33 | 横向地基件（跨模块唯一实现）（2026-09-20 立 · 架构审查后收敛） | `docs/agents/33-横向地基件（跨模块唯一实现）.md` |
| §34 | 提交前隐私纪律（公开仓库）（2026-09-22 立 · §3.2 的细则） | `docs/agents/34-提交前隐私纪律（公开仓库）.md` |
| §35 | 上课提醒（课前常驻通知）（2026-09-22 立 · 上课前 X 分钟起、上课时自动消失） | `docs/agents/35-上课提醒（课前常驻通知）.md` |
| §36 | 学校时间轴：学年 / 学期 / 假期的唯一出处（2026-09-27 立 · 学年 = 第一学期第一天 ~ 下学年第一天前一天，取不到留 null） | `docs/agents/36-学校时间轴·学年·学期·假期的唯一出处.md` |
| §37 | 最近更新存档（2026-09-27 及更早）（2026-10-06 拆册 · 根文件 65536 字节指令预算，超了任何 agent 都读不到） | `docs/agents/37-最近更新存档（2026-09-27 及更早）.md` |
| §38 | 填表助手（上传 docx → 自动识别待填项 → 自动填 → 手动改 → 导出）（2026-10-07 立） | `docs/agents/38-填表助手（上传 docx 自动填）.md` |
| §39 | 课表响应校历事件（假期不排课 · 补课日换课 · 显示范围）（2026-10-08 立） | `docs/agents/39-课表响应校历事件（假期不排课·补课日换课·显示范围）.md` |
| §40 | 智慧江财（ehall）内嵌网页 · 复用统一认证登录态（2026-10-08 立 · 内嵌实现换 `flutter_inappwebview` · Windows 前置 = nuget + WebView2 · 移动端报手机 UA = §40.9） | `docs/agents/40-智慧江财（ehall）内嵌网页·复用统一认证登录态.md` |
| §41 | 校区矢量地图（四校区 · OSM 裁剪 + Flutter 原生绘制 · 浅色/深色两风格 · 2026-10-08 立） | `docs/agents/41-校区矢量地图.md` |
| §42 | 开屏流光（加载页主视觉 = 图书馆插画 + 流动光效 · 2026-10-08 立） | `docs/agents/42-开屏流光（加载页主视觉）.md` |
| §43 | 桌面窗口标题栏（隐藏系统标题栏 · 自绘三键 · 拖动/贴靠/缩放 · 2026-10-09 立） | `docs/agents/43-桌面窗口标题栏（隐藏系统标题栏·自绘三键·贴靠）.md` |
| §44 | 侧栏视图的「卡片形态」（侧栏 / 内容区各自可开 · 要阴影 · 2026-10-09 立） | `docs/agents/44-侧栏视图的卡片形态（侧栏·内容区各自可开）.md` |
| §45 | 全局路由历史（顶部前进 / 后退 · 2026-10-09 立） | `docs/agents/45-全局路由历史（顶部前进·后退）.md` |
| §46 | 学习通消息推送（后台轮询 · 本地通知 · 2026-10-11 立） | `docs/agents/46-学习通消息推送（后台轮询·本地通知）.md` |
| §47 | 移动端底部导航栏（悬浮毛玻璃胶囊 + 左右圆钮 · 窄屏才出 · 2026-10-11 立） | `docs/agents/47-移动端底部导航栏（悬浮毛玻璃胶囊）.md` |
| §48 | 实体层 `lib/domain/`（四类实体 · 教室 + 教师 + 课程 · 2026-10-11 立 · **学生族已核查为不必做**，见该册收尾节） | `docs/agents/48-实体层（四类实体各一份唯一实现）.md` |
| §49 | 本机命令与探针（§1 · §2 正身） | `docs/agents/49-本机命令与探针（§1·§2 正身）.md` |
| §50 | 代码约定（§3 正身） | `docs/agents/50-代码约定（§3 正身）.md` |
| §51 | 四类通知与预警（电费 / 网费 / 出成绩了 / 充值答疑 · 2026-10-11 立 · **2026-11-09 追加四条：成绩分数 / 排名 / 体测 / 志愿** · 搭小组件那趟 job 8802 + 桌面定时器；**通知 id 台账在本册 §51.8，新四条口径在 §51.14**） | `docs/agents/51-四类通知与预警.md` |
| §52 | 自定义背景与主题色（全应用背景图 / 开屏背景 / 五档主题色 / **毛玻璃（背景图 + 两张区域卡各自可开）** · 2026-10-11 立 · **卡片默认保持不透明** · 遮罩默认浅 0.85 / 深 0.88 · **语义色一律不动**） | `docs/agents/52-自定义背景与主题色.md` |
| §53 | 江财校园百科（腾讯文档《江财校园百科》的随包只读版：目录 + 检索 + 正文 · 2026-10-11 立 · 资产 `assets/campus_wiki/` 运行时解析 · ⚠ 图片必须「按块成项 + 钉 cacheWidth」，否则长截图会撑爆 imageCache） | `docs/agents/53-江财校园百科.md` |
| §54 | 卡片角标纹理（每张卡右上角那层极淡花纹 · 四种画法 · `AppCardShape` 一处挂载全覆盖 · 2026-10-12 立 · 三条红线 = 不跟语义色 / 小卡不画 / 恒定淡） | `docs/agents/54-卡片角标纹理.md` |
| §55 | CLI 入口与内核（`bin/sjxufe.dart` + `lib/kernel/app_kernel.dart`：同一个应用两种启动方式 · 13 条命令 · JSON 信封与稳定错误码/退出码 · 数据目录与登录态与 GUI 共用 · 「纯 Dart」改造台账（hive_flutter→hive / debugPrint→appLog / MFA 签名去 BuildContext） · 2026-11-04 立） | `docs/agents/55-CLI入口与内核.md` |
| §56 | 体测页：总评 / 估分 / 分段轴（前三次平均 × 50% + 第四次 × 50%、< 50 分不发毕业证 · 估分两框联动 · BMI 中间满分 · 20 档细刻度轴 · 表值逐档录入 + 抓包反算 67.8 自校验 · 2026-11-07 立） | `docs/agents/56-体测总评与估分.md` |
| §57 | 系统托盘（常显图标 / 右键菜单 显示·隐藏·退出 / ✕ 收托盘是设置项 `closeToTray` 默认收 / 最小化不进托盘 / 点气泡才跳页 · 2026-11-07 立） | `docs/agents/57-系统托盘.md` |
| §58 | 学习通全面重构（保留全部功能 / UI 与交互重做 / 暂存与正式提交保留 · 2026-11-10 立） | `docs/agents/58-学习通全面重构.md` |
| §59 | 数据卡片缓存与更新反馈（缓存优先展示 / 更新提示 / 差异反馈 · 2026-11-26 立） | `docs/agents/59-数据卡片缓存与更新反馈.md` |
