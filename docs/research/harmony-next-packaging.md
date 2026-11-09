# 智慧er江财：鸿蒙 NEXT 打包与适配评估

核查日期：2026-11-09。范围：项目源码、依赖声明与可访问的一手资料。本文为迁移方案，尚未安装鸿蒙工具链、执行鸿蒙构建或真机验证。

## 结论

建议保留现有 Flutter UI、纯 Dart 内核和业务数据层，使用 CPF-Flutter 维护的 OpenHarmony 适配 SDK，增加 ohos 平台工程与必要的 ArkTS 平台实现。先完成核心业务 HAP，再补鸿蒙服务卡片与后台通知，最后走正式签名和应用市场发布。

不要把 Android APK 重打包当成 NEXT 适配，也不要仅为打包而重写整套 ArkUI 业务界面。Flutter 引擎和插件本身也需要面向目标系统构建。

## 一手来源与证据边界

1. [CPF-Flutter SDK 仓库](https://atomgit.com/CPF-Flutter/flutter_flutter)：维护方、OpenHarmony SDK/Engine 适配定位。
2. [3.41.9 分支原始 README](https://raw.atomgit.com/CPF-Flutter/flutter_flutter/raw/oh-3.41.9-release/README.md)：该分支明确基于上游 Flutter 3.41.9；建议按稳定 tag 获取 SDK，tag 命名示例为 `3.41.10-ohos-X.X.X`。此处 X 是文档占位符，不是已确认存在的具体 tag。README 也说明旧仓库停止维护、迁移至 CPF-Flutter。
3. [环境搭建指导](https://raw.atomgit.com/CPF-Flutter/flutter_samples/raw/master/docs/ohos/getting-started/flutter-oh-env-setup.md)：Windows 可用，JDK 17+，DevEco 自带 SDK、ohpm、hvigor、node，配置 DEVECO_SDK_HOME，使用 hdc 连接设备，doctor 检查 HarmonyOS toolchain。
4. [应用构建与运行指导](https://raw.atomgit.com/CPF-Flutter/flutter_samples/raw/master/docs/ohos/app-development/flutter-oh-app-build-guide.md)：ohos 工程结构、签名配置、build hap、版本参数、目标架构和安装流程。
5. [WebView 鸿蒙分支原始依赖声明](https://raw.atomgit.com/CPF-Flutter/flutter_inappwebview/raw/br_v6.1.5_ohos/flutter_inappwebview/pubspec.yaml)：6.1.5 声明了 flutter_inappwebview_ohos 及 ohos 平台默认实现；只证明存在实现，不证明本项目全部 API 与 Cookie 行为兼容。
6. [PDF 适配仓库](https://atomgit.com/oh-flutter/pdfrx)：仓库介绍明确为 PDFium/pdfrx OpenHarmony 适配。并非已验证的生产选型，需审查版本、维护状况、原生二进制与本项目 API。
7. [华为发布应用文档](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-publish-app)：本次抓取仅返回动态页面标题，未核实正文；正式 APP 发布流程、证书与当前审核要求需在 DevEco/开发者文档中进一步确认。
8. [华为代理提醒文档入口](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V5/agent-powered-reminder-V5)：本次抓取仅返回标题；仅作为后续查阅入口，未据此承诺提醒精度、数量或后台时效。

说明：仓库首页本次默认落在 oh-3.35.7-release，但原始内容已核实存在 oh-3.41.9-release。不能把默认分支视为最新版本。README 的 3.44/3.47 规划日期不等于版本已正式发布。本次未获取完整 tag 清单，不能声称已选定最新稳定版。

## 项目现状

| 项目证据 | 发现 | 迁移含义 |
| --- | --- | --- |
| [pubspec.yaml](../../pubspec.yaml) | Dart ^3.10.0；Flutter UI、Dio、Hive、Riverpod 与多个平台插件 | 业务层有复用基础，插件须逐项适配 |
| [pubspec.lock](../../pubspec.lock) | 实际锁定 SDK 下限为 Dart >=3.10.3、Flutter >=3.38.4 | 不应直接照旧教程使用 3.7/3.22/3.27/3.35 工具链 |
| [项目元数据](../../.metadata) | 迁移记录没有 ohos | 尚无可据此认定完成适配的鸿蒙工程；文件检索也未发现 ohos 命名文件 |
| [Hive 初始化](../../lib/core/storage/hive_initializer.dart) | 只将 Android/iOS 视为移动端，其余走桌面目录解析 | 鸿蒙可能落入错误目录分支，必须先修并实机验证 |
| [内嵌网页](../../lib/core/web/in_app_web_screen.dart) | 支持平台白名单仅 android/ios/windows；依赖 Cookie 先写入、页面后打开 | 添加平台判断还不够，需验证插件注册、Cookie 域/路径、重定向、返回与退出登录 |
| [通知服务](../../lib/shared/services/notification_service.dart) | Android 使用真实通知实现，其余部分平台为空实现 | 鸿蒙不会自动获得课前提醒和实况能力 |
| [桌面卡片桥](../../lib/features/home_widget/data/home_widget_bridge.dart) | MethodChannel + Android 门控 | 数据快照可作为复用候选，Android 原生小组件需改为鸿蒙原生卡片实现 |
| [预警运行期](../../lib/features/alerts/data/providers/alerts_providers.dart) | 只有 Android/Windows 实现，其余为空实现 | 需要明确前台刷新与后台检查的能力差异 |
| [文件分享桥](../../lib/core/platform/file_share.dart) | Android 走原生分享，其他平台按桌面下载目录回退 | 鸿蒙须按沙箱、文件授权和系统分享规则实现 |
| [课表视图判断](../../lib/features/ims/schedule/domain/schedule_view_mode.dart) | 仅 Android/iOS 自动按横竖屏选型 | 必须审计设备类型与移动端判断，包含手机和平板场景 |
| [应用入口](../../lib/main.dart) | 启动时调用 pdfrx 初始化，另有 Android 后台入口 | PDF 不只是阅读页依赖，缺少原生库可能影响启动；后台入口不能直接照搬 |

以上为静态源码结论，实际 Platform.operatingSystem、TargetPlatform 取值须用选定的鸿蒙 SDK 验证，不能在未核实前硬编码或伪装成 Android。

## 推荐技术结构

- 复用 lib/kernel、领域模型、Repository、网络认证与 Flutter 页面；网络、TLS、编码和文件 I/O 仍需运行验收。
- 增加 ohos 宿主，负责 Flutter 引擎接入、生命周期、权限、系统返回、外部唤起。
- 现有 NotificationService、WebView provider、原生 bridge 是适配入口；优先补平台实现，不另造第二套认证和数据仓库。
- 以能力判断组织存储、WebView、分享、通知和卡片，避免到处复制“不是 Android 就当桌面”的分支。
- 鸿蒙 SDK 与现有 SDK 并存；构建时显式选择 SDK 和缓存，避免全局替换导致 Android/Windows 版本漂移。

## SDK 与插件验证顺序

优先验证基于 3.41.9 的稳定适配版本，核对实际 Dart 版本能满足 >=3.10.3，以及 SDK 固定依赖和本项目生成工具之间的约束；不能只看 Flutter 版本号判断可解析。固定实际 tag/commit、Engine 版本与工具链配套版本。若出现依赖冲突，先定位冲突包，不能直接降低根 sdk 约束掩盖问题。

| 依赖族 | 建议 | 通过条件 |
| --- | --- | --- |
| crypto、Dio、HTML、Hive、archive/xml、图片/二维码、纯 Dart 模型 | 优先原样验证；传递依赖和 I/O 同查 | pub get、静态检查、关键领域测试及真实网络链路通过 |
| path_provider / hive_flutter | 第一批验证 | 应用私有目录可写；重启后账号与偏好保持 |
| url_launcher | 第一批验证 | HTTPS、外部应用链接、未安装目标应用的失败行为正常 |
| flutter_inappwebview | 优先试同版本鸿蒙分支，复核整个联邦插件依赖图 | Cookie 注入、统一认证跳转、内部返回、手机 UA、退出账号清理正常 |
| file_picker / image_picker | 验证适配版本，必要时封装系统能力 | 选文件、相册、拍照、取消与拒绝权限、URI/文件路径处理正常 |
| pdfrx / pdfium_dart / pdfium_flutter | 单独原型；核实完整原生库链，不只根包 | 冷启动正常，资产与下载 PDF 可读，arm64 release 不缺动态库 |
| flutter_local_notifications | 不假定现有版本支持鸿蒙；补 NotificationService 平台实现或验证适配插件 | 授权、通知点击路由、提醒重排和取消正常 |
| 自研 Android bridges | 逐件增加 ArkTS 实现并校验协议 | 参数/结果/超时/失败行为一致，Android 回归通过 |

依赖来源不能只把一个包替换成浮动 master；联邦插件的平台接口、具体平台包及原生 HAR 的版本需要成套固定。适配仓库存在不代表与当前锁文件即插即用。

## 分阶段交付与验收

### 阶段 A：构建基础与核心链路

1. 盘点本机是否已有 DevEco、匹配 SDK、Java、ohpm、hvigor、hdc 和设备。
2. 用户确认后补齐需安装的软件，工具按全局安装位置约定部署；先在进程级配置环境，不擅改全局 PATH。
3. 在隔离的迁移工作树或分支中增加 ohos 工程，先验证空壳 Flutter 引擎，再导入完整应用依赖。
4. 修存储目录和移动端判断，隔离尚不可用的原生初始化；依赖本身不能编译时，仅隐藏 UI 不能解决问题。
5. 验收冷启动、主题/偏好、登录/MFA、成绩、课表、缓存重启、返回键、网络失败与重登。

交付：可安装的签名测试 HAP、工具链版本清单、已通过/暂未实现的能力表。

### 阶段 B：日常功能完整

- 带 Cookie 的智慧江财网页和其他认证网页。
- 文件导入、头像选择/拍照、材料导出与系统分享。
- PDF 阅读及校园百科离线资产。
- 外链和付款唤起：验证鸿蒙目标应用支持的链接/SDK、允许查询与唤起的配置，不能沿用 Android scheme 成功经验作保证。
- 浅深色、安全区、软键盘、手势返回、横竖屏与平板布局。

交付：能日常使用的核心功能版 HAP；若有延期能力，明确展示状态并得到产品决策，不能静默假成功。

### 阶段 C：鸿蒙系统能力

- 服务卡片：复用快照 JSON 和业务取数，采用鸿蒙卡片生命周期与刷新机制；验证添加、更新、点击路由、退出登录清理。
- 通知：先普通通知和点击路由，再验证系统支持的定时提醒。
- 后台刷新：按当前系统允许的任务类型设计。Android JobService、headless FlutterEngine、精确闹钟与常驻通知不能直接移植，也不能用前台 Timer 承诺后台时效。
- 实况窗：作为独立能力评估系统 API、资质、权限、配额与适用场景；普通通知不等价于实况窗。
- 学习通/电费/成绩等：写清前台刷新频率、后台可达时效、断网/关机后恢复行为。

后台配额与实时性是高不确定项，需真机锁屏与进程结束场景验证，不能现在给出与 Android 完全相同的保证。

### 阶段 D：正式发布

- 确定 bundleName、应用身份、版本递增、兼容 API 和设备类型。
- 调试证书与发布证书分开管理；证书、私钥、profile 和密码留在仓库外。
- 生成 release HAP 验证安装与性能；需要应用市场分发时，再按当前 DevEco/AGC 流程生成并签名发布 APP 包。HAP 是模块安装包，APP 是应用发布包；`flutter build hap --release` 不能自动代表完成全部上架手续。华为动态文档正文需进一步人工核实。
- 验证升级不丢数据、卸载/退出登录行为、权限用途与隐私声明、包内资源、第三方许可和市场检查。

## 预期构建流程（示意，尚未执行）

下列命令语法依据 CPF 构建文档。flutter 均指已选定的鸿蒙适配 SDK；本仓 Windows 实际调用应遵守 AGENTS 的 Dart + flutter_tools.snapshot 直连方式，避免使用 flutter.bat 包装器。

```text
flutter doctor -v
flutter create --platforms=ohos .
flutter pub get
flutter build hap --debug --target-platform ohos-arm64
flutter build hap --release --target-platform ohos-arm64 --build-name=2.0.0 --build-number=2
hdc -t <device-id> install <signed-hap>
```

已有工程生成 ohos 前须先检查 Git 差异，避免模板修改元数据与其他文件而未发现。签名通过 DevEco 配置。文档给出的 HAP 产物目录为 `build/ohos/hap/`，具体文件名与签名状态以选定版本构建输出为准。模拟器需选择与镜像匹配的目标架构，不能直接使用真机 arm64 包假定可运行。

## 实施前需要明确的两项信息

1. 目标先做自己真机安装，还是以应用市场发布为当前交付目标？这影响签名和发布验收范围。
2. 是否有可连接的 NEXT 真机，其系统版本是什么？模拟器可验证首帧与多数页面，但外部支付应用、系统卡片及后台行为仍需目标真机。

正式安装或全局配置改动前按用户约定确认。初次调研仅新增本评估；后续已生成宿主与核心移动端适配，实施状态见[鸿蒙工程说明](../../ohos/README.md)。尚未生成 HAP，未作工期保证。

## 实施后补核：可固定的版本候选

核查日期同为 2026-11-09。只查询远端引用及读取原始清单，没有安装工具或切换项目依赖。

### Flutter OH

对维护方仓库执行 `git ls-remote --tags`，确认以下正式命名标签实际存在，而非 README 占位符：

| 标签 | 指向的提交 | 状态 |
| --- | --- | --- |
| 3.41.10-ohos-1.0.0 | 244a0e8abb3085e8675589b13e219af8c41cb7aa | 注解标签解引用后的提交 |
| 3.41.10-ohos-1.0.1 | adaf911c35c9136a7d18fc424d714c9ec7724e60 | 建议优先验证的具体候选 |
| 3.41.9+ohos-1.0.2 | 62357a93d653bf844f730bb1f4b7cc9e2139d14e | 另一个正式命名标签，未比较发布先后 |

3.44 系列本次查询可见的标签带 canary/beta 后缀，不能仅因版本号较大就当作正式版。以上不宣称涵盖所有版本或最新版本；真正安装后还需核对 Dart、Engine 与本项目依赖解析。

一手来源：[SDK 标签页](https://atomgit.com/CPF-Flutter/flutter_flutter/tags)及[候选标签原始 README](https://raw.atomgit.com/CPF-Flutter/flutter_flutter/raw/3.41.10-ohos-1.0.1/README.md)。候选 README 明确其基于上游 Flutter 3.41.9；标签名字与上游基线版本不完全相同。

### 原生插件

| 插件候选 | 已核实的提交 | 清单证据 |
| --- | --- | --- |
| path_provider 2.1.5，br_path_provider-v2.1.5_ohos 分支 | d4e49daa0acbd0bc419d58b1da27d64d44fab54b | Dart ^3.6.0、Flutter >=3.27.0，声明 ohos 默认实现 |
| url_launcher 6.3.2，url_launcher_v6.3.2-ohos-1.0.2 标签 | f31db0d72e7a1d91dd023325a23dc2fba4b6ce4b | Dart ^3.6.0、Flutter >=3.27.0，声明 ohos 默认实现 |
| image_picker 1.2.1，image_picker-v1.2.1-ohos-1.0.1 标签 | 1a027ce4c1739b26356fe30556c027bfad47aa94 | Dart ^3.7.0、Flutter >=3.29.0，声明 ohos 默认实现 |

对应原始清单：[path_provider](https://raw.atomgit.com/CPF-Flutter/flutter_packages/raw/d4e49daa0acbd0bc419d58b1da27d64d44fab54b/packages/path_provider/path_provider/pubspec.yaml)、[url_launcher](https://raw.atomgit.com/CPF-Flutter/flutter_packages/raw/f31db0d72e7a1d91dd023325a23dc2fba4b6ce4b/packages/url_launcher/url_launcher/pubspec.yaml)、[image_picker](https://raw.atomgit.com/CPF-Flutter/flutter_packages/raw/1a027ce4c1739b26356fe30556c027bfad47aa94/packages/image_picker/image_picker/pubspec.yaml)。

三个根包虽然都有适合现代 Dart 的清单，但其 `_ohos` 子包仍引用旧组织 URL 或浮动分支。实施时须验证旧地址可用性，并把子包也统一到维护方仓库的确定提交；只固定根包不能固定整个依赖图。这些候选尚未经过本项目 pub get 或 API/真机验证。

特别需要避免：维护方仓库 [master 下的 url_launcher 清单](https://raw.atomgit.com/CPF-Flutter/flutter_packages/raw/master/packages/url_launcher/url_launcher/pubspec.yaml)本次返回版本 6.1.12、Dart >=2.17.0 <3.0.0，与本项目不兼容。不要把仓库归属正确等同于默认分支可用。

WebView 的 [ohos 子包清单](https://raw.atomgit.com/CPF-Flutter/flutter_inappwebview/raw/br_v6.1.5_ohos/flutter_inappwebview_ohos/pubspec.yaml)确认注册了 InAppWebViewFlutterPlugin 与 OhosInAppWebViewPlatform。仍需固定整套联邦插件提交并验证 Cookie API。

PDF 的 [适配仓库根工作区清单](https://raw.atomgit.com/oh-flutter/pdfrx/raw/main/pubspec.yaml)本次声明 Dart ^3.13.0；这增加了与计划 SDK 的配套风险。子包清单抓取返回 HTTP 403，因此尚不能确定子包能否脱离该工作区、其实际 SDK 下限或与当前 pdfrx 2.2.24 的 API 差异。不能据仓库介绍就把它直接接入项目。

安装授权仍待用户答复；上述读取没有改变项目依赖、安装软件、使用签名账号或接入真机。
