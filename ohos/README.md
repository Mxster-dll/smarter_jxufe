# 鸿蒙 NEXT 宿主工程

当前状态：已生成 Flutter OH 宿主与基础资源，尚未完成插件适配、SDK 联调或真机验收，不能作为可发布应用使用。

## 已落地

- FlutterAbility 宿主、FlutterPage 页面、返回事件和生成插件注册入口。
- 应用显示名“智慧er江财”、项目品牌图标、初始版本 2.0.0+2。
- 初始 bundleName 沿用 Android 的 com.example.smarter_jxufe，仅作开发身份；正式发布前必须确认最终身份。
- 仅声明网络权限；其他权限随相应能力实现再添加。
- 默认无签名配置，构建入口默认生成未签名 HAP；未签名包不能直接安装到真机。
- 移动端策略已包含 ohos：Hive 使用应用私有目录、MFA 默认手机交互、验证码调用软键盘、课表跟随横竖屏。

## 工程来源与 SDK 要求

本次宿主由本机已有 Flutter 3.35.8-ohos-1.0.4（框架提交 8320f6ded3f0bdc5409545e26dcd2596bf054203）执行 create --platforms=ohos --no-pub 生成。

**该 SDK 的 Dart 3.9.2 无法满足本项目锁文件。** 必须选择满足 Dart >=3.10.3、Flutter >=3.38.4 的 Flutter OH SDK，优先验证基于 3.41.9 的稳定版本，并固定实际 tag/commit。当前模板兼容 SDK 为 5.1.0(18)，工具链齐备后需依据所选引擎和 DevEco 配套表核实，不代表已经验证最低系统版本。

升级后须对照新 SDK 模板审查宿主构建文件；不要覆盖已经定制的资源或移除其他平台的元数据。GeneratedPluginRegistrant 由鸿蒙工具链生成，未手写空注册器掩盖缺失插件。

## 可重复检查与构建

命令只通过 PowerShell 7 执行。下面的路径是占位符。

```powershell
# 仅读取基础环境，不下载依赖或改动全局环境。
pwsh -File tool/build_harmony.ps1 -FlutterRoot '<Flutter OH SDK>' -DevEcoHome '<DevEco Studio>' -Check

# 配好依赖和工具链后：默认构建未签名 release HAP。
pwsh -File tool/build_harmony.ps1 -FlutterRoot '<Flutter OH SDK>' -DevEcoHome '<DevEco Studio>'

# 已自行配置有效签名后才使用 -Signed。
pwsh -File tool/build_harmony.ps1 -FlutterRoot '<Flutter OH SDK>' -DevEcoHome '<DevEco Studio>' -Signed
```

构建入口直连 dart.exe 与 flutter_tools.snapshot，不使用 Flutter 包装脚本；版本号取根 pubspec.yaml，仅设置当前进程环境。基础预检成功不代表插件 API 或原生二进制已通过验证。构建阶段 Flutter 可能解析并下载依赖。

## 本次验证结果

- 上游 SDK 下平台策略与既有课表回归共 10 例通过；其中 ohos 名称策略得到覆盖，真实 ohos 枚举及原生行为仍须新版鸿蒙 SDK 验证。
- 现有鸿蒙 SDK 的无签名 release 构建在工具链检查处失败：No Hmos SDK found。
- 预检同时报告旧 Dart/Flutter 不满足依赖下限，以及缺少 DevEco SDK。
- 尚未生成 HAP，未完成真机安装。

## 下一阶段必须完成

1. 安装或指定已有 DevEco 及配套 SDK、ohpm、hvigor、Node、Java，升级独立 Flutter OH SDK；不替换 Android/Windows 所用 SDK。
2. 固定鸿蒙适配插件依赖图，首先是 path_provider、url_launcher、flutter_inappwebview，再验证文件/相册和 pdfrx/PDFium 原生库。现有依赖声明尚未切换到鸿蒙 fork。
3. WebView 支持白名单目前仍未开放 ohos，避免只有 UI 门控放行却没有可用原生实现；完成插件注册和 Cookie 验证后再开放。
4. 通知、服务卡片、文件分享、自定义后台桥均尚未实现鸿蒙版本；不应将当前空实现描述为支持。
5. 确认签名账号、证书和测试设备，验证冷启动、登录/MFA、缓存、成绩、课表、带登录态网页与升级。

签名私钥、profile、密码和本机绝对路径不入库；DevEco 自动签名可能修改受版本控制的构建配置，提交前务必检查差异，避免带入签名材料或口令。应用市场发布要求另行核实。

方案与一手来源见[迁移评估](../docs/research/harmony-next-packaging.md)。
