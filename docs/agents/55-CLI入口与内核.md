# §55 CLI 入口与内核（`sjxufe` 命令 · 2026-11-04 立）

> 用户口径（2026-11-04 原话）：「我希望将此项目的大部分功能都封装成 CLI 供给 agent 使用」；
> 追加两条架构裁定：**「cli 和 gui 不是两个应用，而是同一个应用的不同启动方式」**、
> **「UI 和 CLI 共同调用内核，并不需要都直接操作底层」**。本册就是这两条的实现与台账。

## 55.1 形态：一个应用、两个入口、一份内核

```
bin/sjxufe.dart        ← CLI 入口（纯 Dart VM）
lib/main.dart          ← GUI 入口（Flutter）
        ↕ 都只调这里
lib/kernel/app_kernel.dart   ← 应用内核：Dio / Hive box / 账号 / 会话 / 各域 repository
        ↕
lib/features/**/data/**      ← 数据层（repository / datasource / domain，绝大部分纯 Dart）
```

- **内核 = 唯一装配处**：Dio 怎么建、box 叫什么、账号级隔离怎么做、会话失效怎么换票，
  只在 `lib/kernel/app_kernel.dart` 写一次。GUI 的 provider 与 CLI 的子命令都从它取。
- **CLI 不认识 UI**：`bin/` 与 `lib/kernel/` 的 import 闭包里**不许**出现
  `package:flutter*`（以及 `hive_flutter` / `path_provider` / `url_launcher` 等
  靠 Flutter 插件才能跑的包）。守卫 = `test/cli_kernel_purity_test.dart`。
- **为什么 CLI 不走 Riverpod**：provider 图有 108 个文件 import `flutter_riverpod`，
  把整张图拉进纯 Dart 要改 30+ 处 import 且会波及全部 UI 测试；而 CLI 只需要
  「数据层 + 装配」，不需要 provider 的缓存/生命周期。故 CLI 走内核，
  GUI 走 provider + 内核（见 55.6 的迁移进度）。

## 55.2 命令表（18 条）

| 命令 | 作用 | 联网 | 需要登录 |
|---|---|---|---|
| `status` | 本地登录态/账号/缓存概览（`--probe` 才探活 CAS） | 否 | 否 |
| `accounts [list\|use\|rm]` | 本地多账号列表 / 切换当前账号 | 否 | 否 |
| `login` | 统一认证登录（写回与 GUI 共用的登录态） | 是 | 否 |
| `logout [--purge]` | 退出（默认只清会话+TGC） | 否 | 是 |
| `grades [--term all\|year\|semester] [--cached]` | 成绩单 + 汇总（加权平均/绩点/挂科） | 是 | 是 |
| `weighted [--type 1..7]` | 加权成绩与班级/专业/年级排名 | 是 | 是 |
| `schedule [--week N] [--cached]` | 本学期课表（默认整学期） | 是 | 是 |
| `today [--date] [--no-effects] [--all]` | 今天有哪些课（**认校历**：假期不排课 / 补课日换课 / 调课生效） | 是 | 是 |
| `student [--refresh] [--cached] [--full]` | 学籍（敏感字段不输出） | 是 | 是 |
| `terms` | 公共查询可选学年学期 | 是 | 是 |
| `timetable --kind …` | 教师/班级/教室/课程课表 | 是 | 是 |
| `free-classroom --campus …` | 找空教室 | 是 | 是 |
| `electricity [--records]` | 宿舍剩余电量（+ 最近充值记录；**只读**，充值仍在 GUI） | 是 | 是 |
| `curriculum [--refresh] [--with-terms]` | 本专业培养方案（课程 + 学分 + 开课学期） | 视缓存 | 是 |
| `rules [list\|search\|read]` | 校规库检索与读全文（**完全离线**，读随包 `assets/`） | 否 | 否 |
| `calendar [--no-fetch]` | 学年学期 + 教学周 + 校历 + 假期 | 是 | 否 |
| `ehall request [URL] [--max-body-bytes N]` | 复用 GUI 的统一认证登录态，读取智慧江财 HTML / JS / 同域 GET 响应 | 是 | 是 |
| `ehall-browser [--account ID] [--data-dir PATH] [--allow-actions]` | 启动隔离的无头 Edge/Chrome，通过 JSONL 检查和操作门户 DOM | 是 | 是 |

### `ehall request` 的边界

- 默认请求 `http://ehall.jxufe.edu.cn/`；也可传位置 URL 或 `--url URL`，两种写法互斥。只接受智慧江财门户同域的 HTTP(S) URL（标准端口），只发 GET；门户登录/登出回调、CAS 主机和跨域重定向均不作为业务请求目标。
- 登录态由 `AppKernel` 通过 GUI 共用的账号凭据与 CAS 仓库换取；不读取 WebView 存储、不导出 TGC/CASTGC、不保存本次响应或请求级 Cookie。CLI 不运行 JS、不操作 DOM；HTML/JS 仅作为原始响应文本返回，便于开发者自行分析。
- 默认响应正文截取上限 262144 字节，可用 `--max-body-bytes N` 调整；输出包含 `url`、`statusCode`、`contentType`、允许列表内的 `headers`、`body`、`bodyTruncated`。这是输出正文上限，不代表远端传输字节数上限。业务 4xx/5xx 原样保留在 `data.statusCode`，不转换成 CLI 失败。
- 响应正文可能包含个人信息或其他敏感业务数据；使用者需自行保护终端历史、重定向输出和 agent 上下文。工具不宣称对业务正文做脱敏。
- `--cached` 当前没有对应缓存，稳定返回 `cache_miss`，且不会发起认证或网络请求。

### `ehall-browser` 的边界与 JSONL 协议

- 该命令会启动独立的无头 Edge/Chrome 实例和临时 profile；先通过内核复用账号凭据取得 CAS 会话，再在浏览器内完成门户登录跳转。TGC 不进入 stdout/stderr，也不写入应用持久化数据。可用 `SJXUFE_BROWSER_PATH` 指定浏览器可执行文件；未指定时按平台查找 Edge/Chrome。
- 进程启动后先输出 `{"ok":true,"event":"ready","data":{"browser":"headless","allowActions":false}}`，之后 stdin 每行接收一个 JSON 对象、stdout 每行返回一个 JSON envelope。操作为 `{"op":"navigate","url":"..."}`、`{"op":"source"}`、`{"op":"dom"}`、`{"op":"eval","script":"..."}`、`{"op":"click","selector":"..."}`、`{"op":"close"}`。`close` 回答后结束会话；EOF 也会关闭会话。
- `navigate` 仅接受智慧江财门户同源的 HTTP(S) 标准端口 URL；门户自身的 CAS 跳转由浏览器处理。`source` 返回当前 document 的 `outerHTML`；`dom` 返回带节点数/深度限制的树快照，避免单次响应无限膨胀。
- **默认只允许导航和读取**。`eval` 与 `click` 可触发任意页面脚本或业务副作用，只有启动时显式加 `--allow-actions` 才开放；即便启用，错误、超时或关闭浏览器也不保证撤销已发生的页面副作用。不要把不可信脚本交给该会话。
- 任意页面正文、HTML 和 DOM 属性都可能含个人信息；stdout 是 agent 可见的数据通道，调用方应按敏感数据保护。浏览器 profile 在关闭时递归删除，不用于保存登录态。
- 命令需要本机可启动的 Edge/Chrome。自动发现路径不覆盖所有自定义安装位置；找不到时配置 `SJXUFE_BROWSER_PATH`。当前真实浏览器启动、WebView 登录态迁移及门户页面行为仍需在有浏览器和校园网/CAS 的环境验收。

**尚未接（下一批）**：`graduation`（毕业学分，`buildGraduationCreditProgress` 要 6 路
provider 的入参）、`zongce`（综测引擎）、`volunteer`/`second-class`/`competition`
（综合服务，需 SSP 登录链路）、`netfee`（网费，需 `platformGuid` + 数据中台兜底）、
`chaoxing`（学习通，装配最重：4 个数据源 + ticket fetcher）、`library`（图书馆借阅）。

## 55.3 输出契约（**agent 优先**）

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

**默认输出形态**：stdout 是**终端** → 人读文本；被**管道/重定向**（agent 抓输出）→ JSON。
`--json` / `--human` 永远优先。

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
- ⚠ Hive **不做跨进程同步**：CLI 与 GUI 同时写同一批 box 时，后写的赢。
  只读命令（`status`/`grades --cached`/`schedule --cached`/`calendar --no-fetch`）随便跑；
  写命令（`login`/`logout`）尽量别和正在运行的 GUI 抢同一时刻。
  要完全隔离：`sjxufe --data-dir /tmp/sjxufe_probe login …`（那份目录里没有 GUI 的登录态）。

## 55.5 加一个命令（三步）

1. **内核加 repository getter**（`lib/kernel/app_kernel.dart`）：装配口径逐条抄对应
   `features/**/data/providers/*_provider.dart`（Dio 用 `imsDio(account:)`、账号级 box
   用 `accountBox('<base>', account:)`、仓库用 `_repo('<name>@$acct', …)` 缓存）。
2. **写命令**（`lib/cli/commands/<域>_commands.dart`）：`extends CliCommand`，把领域对象
   翻成**稳定 JSON**（键别随手改），失败抛 `CliException` / `CliUsageException`。
3. **登记**：`lib/cli/cli_app.dart` 的 `defaultCliCommands()` 加一行；`test/cli_test.dart`
   的 help 断言里加上命令名。

## 55.6 已上收内核的装配（迁移进度）

| 域 | GUI provider | 状态 |
|---|---|---|
| 成绩 | `grades_repository_provider.dart` | ✅ 已改为 `AppKernel.gradesRepository()` |
| 加权/排名 | `weighted_grade_repository_provider.dart` | ✅ 已上收 |
| 学籍 | `student_info_repository_provider.dart` | ✅ 已上收 |
| 培养方案 | `curriculum_repository_provider.dart` | ✅ 已上收（生成物 hash 偏旧，见文件内注） |
| 毕业学分 | `graduation_requirements_repository_provider.dart` | ✅ 已上收 |
| 课表 / 校历 / 公共查询 / 综合服务 / 学习通 … | 各自 provider | ⏳ 仍由 provider 装配（内核里也有同名 getter 供 CLI 用） |

迁移一个域时**别改 provider 名**（`test/cas_login_redirect_test.dart` 用源码文本钉着
`scheduleRepositoryProvider` 这个名字），只改函数体。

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

## 55.9 已知限制（v1）

1. `today` **已经认校历**（2026-11-04 第二轮落地）：假期只剩「搬到这一天」的课、
   补课日改取**被补那一周那一星期**的课、本地调课记录（改时间/地点/停课/补课）一并生效
   —— 唯一实现 = `features/ims/schedule/domain/schedule_board.dart` 的
   `effectiveClassesOfDate`，与 GUI 首页「今日课程」、实况窗、课前提醒**同一份代码**。
   校历来源是**内置学期快照**（`AppKernel.calendarEffects()` →
   `CalendarDayEffectIndex.build(terms: wxcalOfflineToDomain())`，覆盖 2017 秋 ~ 2026 秋），
   与「当下学期 / 教学周」同源；实时小程序校历（要 GUID）暂未接，快照覆盖范围外
   自动退回 `--no-effects` 的旧口径（只按星期 + 教学周）。
2. `free-classroom` 是**只读**的粗判：取该校区（可再按楼房收窄）全部教室课表，
   扣掉「目标星期 + 节次」有课的教室；不区分「临时借用」等动态占用。
3. `electricity` **只读**：充值要唤起微信支付，属 GUI 的活。查电量依赖 App 里**绑定过
   一次宿舍**（绑定记在本地 `electricityBinding` box，key = 学号；服务端仍会校验）。
   没绑定时返回 `unavailable` + 「去 App 绑一次」的 hint。
4. `curriculum` 的「本专业」靠**名字**在教务学院/专业列表里对上号（与 GUI 同口径：
   `AppKernel.myPlanKey()`）；学院/专业列表是懒拉取的，从没打开过相关页面的数据目录
   第一次跑可能要联网，或先跑一次 `sjxufe student --refresh`。
5. `login` 遇到 MFA 会以 `auth_failed` + `details.mfaState` 退出：CLI 无法弹二次验证，
   需要用户在手机/浏览器完成验证后带 `--mfa-state` 重跑，或直接在 GUI 登录一次（登录态共用）。
6. 内核与 GUI provider 的装配**暂时并存**（55.6 的迁移进度），改数据层装配时
   **两处一起看**：`lib/kernel/app_kernel.dart` 与对应 provider。
7. 电费那一族 Dio 配置已抽成 `features/electricity/data/electricity_dio.dart` 的
   `createWxCourseDio()`（provider 与内核共用）。**网费（netfee）要接时照这个形状抽**，
   别再往 provider 与内核里各内联一份 `Referer`（少一位就 403）。
8. `rules` 读的是**随包资产**（`assets/rules/meta/rules_catalog.json` + `text/*.md`），
   与 GUI 的差别只有「字节怎么读」：GUI 走 `rootBundle`、CLI 读文件
   （`AppKernel.rulesCatalog()` / `ruleMarkdown()`，定位逻辑 = 从 cwd / 可执行文件处
   逐级上溯找 `assets/rules/…`，可用 `--assets-dir` 指定）。
   ⚠ 因此 `dart build cli` 出来的 exe **要把 `assets/` 一起放过去**才能用 `rules`
   （其余命令不依赖资产）。
