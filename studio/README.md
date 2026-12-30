# 智慧er江财 · Flutter Web 演示

网页入口在根目录的 live.js。play 是实际部署的 Web 编译结果。studio 保存演示入口、数据适配器和构建脚本。

## 组件与数据边界

- prepare.py 从公开主线的固定 Git 提交提取组件依赖。它不读取本地客户端工作区，不复制业务资源清单。版本号在 revision 中。
- main.dart 使用 ScheduleGridView、周选择器、调课编辑器、FreeTimeView、ClassroomPeriodLiquid、两种空教室结果视图和 AaExpenseSheet。课表计算、空闲查询、AA 结算、主题和卡片来自客户端。
- 演示自有的页面外壳将本班调课结果和空闲对照串起来。fixtures.dart 提供合成课程、班级、教室和账单。memory.dart 替换调课存储。编辑结果仅在当前 iframe 的内存里，刷新即清空。
- 启动器只允许同源父页面控制场景、配色与重置。回传内容为界面状态提示，不包含输入字段。字体与 CanvasKit 同源加载。霞鹜文楷为网页子集，许可见 OFL.txt，Cascadia Code 保留原文件与内嵌许可。

## 构建和验证

使用包含公开主线对象的 Git 克隆、Python 与 fonttools、Flutter 3.38.7 和 Dart 3.10.7。下面的 PowerShell 7 命令在 Pages 根目录执行，预先将 DEMO_DIR 设为仓库外的空构建目录，将 FLUTTER_ROOT 设为 SDK 根目录。

```pwsh
$env:FLUTTER_ALREADY_LOCKED = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$dart = Join-Path $env:FLUTTER_ROOT 'bin/cache/dart-sdk/bin/dart.exe'
$snapshot = Join-Path $env:FLUTTER_ROOT 'bin/cache/flutter_tools.snapshot'
python studio/prepare.py $env:DEMO_DIR
if ($LASTEXITCODE) { throw 'prepare' }
Push-Location $env:DEMO_DIR
try {
  & $dart $snapshot pub get
  if ($LASTEXITCODE) { throw 'dependencies' }
  & $dart $snapshot build web --release --no-pub --no-wasm-dry-run --no-web-resources-cdn --pwa-strategy=none --output="$env:DEMO_DIR/site"
  if ($LASTEXITCODE) { throw 'build' }
} finally { Pop-Location }
python studio/publish.py (Join-Path $env:DEMO_DIR 'site')
```

publish.py 只复制运行时文件，将编译产物中有歧义的整数边界和长小数改为等值十六进制或科学计数法。不要直接复制整个构建目录。发布前运行仓库隐私守卫和数据库比对。

以 HTTP 提供 Pages 根目录，在装有 Playwright 与 Edge 的环境中运行 `python studio/smoke.py <页面地址>`。测试会实际点击 Flutter 画布，验证翻周、停课、跨页空档、教室拖选、编辑开销、重置、手机触摸及功能图鉴入口。调整字体、布局或 Flutter 版本后需复核这些点击位置。
