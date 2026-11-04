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

## 55.2 命令表（第一批 13 条）

| 命令 | 作用 | 联网 | 需要登录 |
|---|---|---|---|
| `status` | 本地登录态/账号/缓存概览（`--probe` 才探活 CAS） | 否 | 否 |
| `accounts [list\|use\|rm]` | 本地多账号列表 / 切换当前账号 | 否 | 否 |
| `login` | 统一认证登录（写回与 GUI 共用的登录态） | 是 | 否 |
| `logout [--purge]` | 退出（默认只清会话+TGC） | 否 | 是 |
| `grades [--term all\|year\|semester] [--cached]` | 成绩单 + 汇总（加权平均/绩点/挂科） | 是 | 是 |
| `weighted [--type 1..7]` | 加权成绩与班级/专业/年级排名 | 是 | 是 |
| `schedule [--week N] [--cached]` | 本学期课表（默认整学期） | 是 | 是 |
| `today [--date YYYY-MM-DD]` | 今天有哪些课（按教学周+星期） | 是 | 是 |
| `student [--refresh] [--cached] [--full]` | 学籍（敏感字段不输出） | 是 | 是 |
| `terms` | 公共查询可选学年学期 | 是 | 是 |
| `timetable --kind …` | 教师/班级/教室/课程课表 | 是 | 是 |
| `free-classroom --campus …` | 找空教室 | 是 | 是 |
| `calendar [--no-fetch]` | 学年学期 + 教学周 + 校历 + 假期 | 是 | 否 |

**尚未接（下一批）**：`graduation`（毕业学分，模型在
`graduation_requirements/domain/credit_progress.dart`，含 `GraduationCreditProgress`
那一整套推算）、`curriculum`（培养方案，模型大）、`zongce`、`volunteer`/`second-class`
（综合服务，需 SSP 登录链路）、`electricity`/`netfee`（需 `platformGuid` / 绑定信息）、
`chaoxing`（学习通，装配最重）、`library`（图书馆借阅）、`rules`（校规检索）。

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

1. `today` **没有**叠加「校历效应」（补课日换课 / 假期不排课）与本地调课记录
   —— 那层是 `features/ims/schedule/domain/schedule_board.dart` + `calendar_effect_providers`，
   接进 CLI 需要 kernel 提供 `CalendarDayEffectIndex`（下一步）。
2. `free-classroom` 是**只读**的粗判：取该校区（可再按楼房收窄）全部教室课表，
   扣掉「目标星期 + 节次」有课的教室；不区分「临时借用」等动态占用。
3. `login` 遇到 MFA 会以 `auth_failed` + `details.mfaState` 退出：CLI 无法弹二次验证，
   需要用户在手机/浏览器完成验证后带 `--mfa-state` 重跑，或直接在 GUI 登录一次（登录态共用）。
4. 内核与 GUI provider 的装配**暂时并存**（55.6 的迁移进度），改数据层装配时
   **两处一起看**：`lib/kernel/app_kernel.dart` 与对应 provider。
