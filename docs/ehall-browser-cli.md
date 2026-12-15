# 智慧江财无头浏览器 CLI 使用指南

`ehall-browser` 会启动一个独立的无头 Edge/Chrome 浏览器，用 App 保存的 CAS 登录态打开智慧江财入口，并通过 JSON Lines（JSONL）让脚本或 agent 导航、读取页面和 DOM。它适合开发、调试及自动化读取，不会启动 Flutter 界面。

## 启动

在仓库根目录运行：

```powershell
# 开发期：需要 Dart SDK；压低启动器日志，避免构建钩子提示混入 JSONL stdout
dart run --verbosity=error bin/sjxufe.dart ehall-browser

# 显式选择账号或应用数据目录（通常不需要）
dart run --verbosity=error bin/sjxufe.dart ehall-browser --account <账号ID> --data-dir <目录>

# 允许页面 JavaScript 与点击操作；默认关闭，见下文安全说明
dart run --verbosity=error bin/sjxufe.dart ehall-browser --allow-actions
```

也可以使用编译后的 `sjxufe` / `sjxufe.exe`，把 `dart run bin/sjxufe.dart` 替换成可执行文件路径。程序会优先查找系统已安装的 Edge 或 Chrome；如果没有自动找到，可设置 `SJXUFE_BROWSER_PATH` 为浏览器可执行文件的完整路径。

学校门户的入口和认证回跳使用 HTTP。CLI 只在本次会话的临时浏览器配置中，为 `ehall.jxufe.edu.cn` 保留 HTTP 访问。统一认证仍走 HTTPS。

`ready` 确认门户文档已打开，不代表页面已进入个人登录状态。门户可能先显示「游客浏览」。此时可先读 `snapshot`，再显式开启页面动作并点击门户自己的登录控件：

```text
{"op":"snapshot"}
{"op":"click","selector":".amp-header-no-login"}
{"op":"snapshot"}
```

该登录入口会复用本次已写入隔离浏览器的 CAS Cookie；不需要在网页输入 App 口令。`click` 必须用 `--allow-actions` 启动，操作后再读取页面确认落点。

进入学生桌面后，`portal-entries` 可列出可见的门户侧栏快捷入口及桌面标签，如「可用应用」「待办任务」和「学生桌面」。用 `--allow-actions` 启动后，可发送 `{"op":"click-text","label":"可用应用"}` 按名称打开入口。匹配范围是当前主文档，只有可见且唯一的目标才会点击。侧栏和桌面自定义控件使用浏览器原生鼠标事件；目标移出视口或被遮挡时返回 `not_clickable`。点击响应确认事件已发出，后续用 `snapshot` 检查页面结果。

启动成功后，程序保持运行并先在 stdout 输出一行：

```json
{"ok":true,"event":"ready","data":{"browser":"headless","allowActions":false}}
```

随后持续从 stdin 读取请求。每行必须是一个 JSON 对象；每条请求对应 stdout 上的一行 JSON 响应。发送 `close` 操作或关闭 stdin（EOF）即可结束。stdout 是机器接口，不要把调试文本混入其中；启动诊断会写到 stderr。

## 操作

| 请求 | 作用 | 成功响应中的 `data` |
|---|---|---|
| `{"op":"navigate","url":"https://ehall.jxufe.edu.cn/..."}` | 导航到门户同源页面，等待本次主文档加载 | 实际落点 URL，不含查询参数与片段 |
| `{"op":"home"}` | 在现有会话中重开 GUI 的首页入口；不接受额外字段，无需 `--allow-actions`，学习通浏览器同样支持 | 经核验的实际落点 URL，不含查询参数与片段 |
| `{"op":"source"}` | 读取当前页面 `document.documentElement.outerHTML` | HTML 字符串，页面大时可能很长 |
| `{"op":"dom"}` | 读取当前页面的 DOM 树快照 | 含 URL、标题和树的对象 |
| `{"op":"snapshot"}` / `{"op":"snapshot","limit":350}` / `{"op":"snapshot","includeValues":true}` | 只读提取当前页面及可读的同源嵌入页的语义摘要；limit 可选，范围 1..500，默认 200；includeValues 可选布尔值，默认 false | 主文档标题、文本、标题项、链接标签/同源标记、控件标签/状态；另含最多 10 个嵌入页摘要（`frames`）及 `framesTruncated`；显式授权后才返回限定类型的输入值 |
| `{"op":"portal-entries"}` | 只读核对门户主文档及可读同源嵌入页中的三个已知名称，并读取可见导航标签 | 主文档与每个嵌入页分别返回 `entries`、`navigation`、`truncated` 和 `navigationTruncated`；顶层另含 `frames` 和 `framesTruncated` |
| `{"op":"history-state"}` | 只读查询两侧相邻历史项是否可达；学习通浏览器同样支持 | 仅 `canGoBack`、`canGoForward` 两个布尔值 |
| `{"op":"back"}` / `{"op":"forward"}` | 浏览器历史后退 / 前进 | 是否成功进入目标历史项；没有允许的相邻项时为 `false` |
| `{"op":"reload"}` | 在同一会话中刷新当前门户页面；只刷新已确认由 GET 加载的文档 | `true` = 已发起刷新；`false` = 未刷新（站外、加载失败、非 GET 或请求方法不明） |
| `{"op":"screenshot","path":"page.png"}` | 保存当前页面的 PNG 截图，不覆盖已有文件 | 文件路径、格式和字节数 |
| `{"op":"eval","script":"document.title"}` | 在页面上下文执行 JavaScript | 可 JSON 序列化的返回值 |
| `{"op":"click","selector":"button.submit"}` | 查找第一个匹配的 CSS 元素并调用其 `click()` | 如 `{"ok":true,"tag":"button","id":null}` |
| `{"op":"click-text","label":"课程目录"}` | 按可见链接/按钮的规范化文案精确匹配；仅唯一匹配时点击 | `{"ok":true}`、`not_found`、`ambiguous` 或 `scan_limit` |
| `{"op":"scroll","deltaY":500}` | 在视口内滚动；可加 `selector` 指定滚动容器，也可用 `deltaX` 横向滚动 | 当前滚动位置和最大滚动范围，或 `not_found` |
| `{"op":"press-key","key":"Enter"}` | 向当前页面焦点发送白名单中的单键按下/释放 | `{"ok":true}` |
| `{"op":"fill-text","label":"关键词","value":"课表"}` | 将值写入唯一匹配的可见文本、日期或时间输入框；不读取旧值、不提交表单 | `{"ok":true}` 或 `not_found`、`ambiguous`、`scan_limit`、`value_too_long`、`invalid_value` |
| `{"op":"select-option","label":"校区","option":"麦庐园"}` | 在唯一匹配的可见单选下拉框中选择唯一同名启用选项 | `{"ok":true}` 或 `not_found`、`ambiguous`、`scan_limit`、`option_not_found`、`option_ambiguous` |
| `{"op":"select-options","label":"课程类别","options":["必修课","通识教育"]}` | 整体替换唯一匹配的可见原生多选下拉框选项 | `{"ok":true}` 或 `not_found`、`ambiguous`、`scan_limit`、`invalid_options`、`selection_required`、`option_not_found`、`option_ambiguous` |
| `{"op":"set-checkbox","label":"接收通知","checked":true}` | 将唯一匹配的可见原生复选框设为指定状态 | `{"ok":true}` 或 `not_found`、`ambiguous`、`scan_limit` |
| `{"op":"select-radio","label":"微信支付"}` | 选择唯一匹配的可见原生单选项 | `{"ok":true}` 或 `not_found`、`ambiguous`、`scan_limit` |
| `{"op":"set-file-input","selector":"input[type=file]","files":["/local/path"]}` | 将明确指定的本地文件交给唯一匹配的启用原生文件输入框；多文件只允许控件带 `multiple` | 仅 `{"ok":true,"fileCount":1}`，不返回路径 |
| `{"op":"close"}` | 关闭浏览器并结束会话 | `null` |

`navigate` 仅允许 `ehall.jxufe.edu.cn` 的同源 HTTP(S) 地址（标准端口）。浏览器自行处理门户的认证跳转；未落在门户页面、停在认证回调或无法确认加载时返回 `session_error`，不回显认证地址。新文档等待本次主文档的 `load`，同文档跳转不等待额外的加载事件；成功不代表单页应用的后续异步请求已完成。

DOM 快照限制为最多 5,000 个节点、32 层深；超出时结果会标记 `truncated`。文本长度、属性数量和属性值长度也有限制。需要完整原始 HTML 时使用 `source`，但注意它可能返回大量内容。

`portal-entries` 不需要 `--allow-actions`，不点击、不导航，也不返回链接目标、原始 DOM 或票据。主文档最多扫描 1,000 个候选控件并返回 200 个导航项；每个可读同源嵌入页最多扫描 200 个候选控件并返回 50 个导航项。嵌入页的资格与数量上限同 `snapshot`，嵌入页只在 `frames` 单列，不合并进主文档的计数。超长标签（超过 200 字符）或导航项预算耗尽时，所在文档的 `navigationTruncated` 为 true。主文档在读取前后不一致则丢弃结果。

`matchesByKind` 按规范化文案精确核对「网上办事大厅」「个人中心」「网络教学」三个名称，分别计数 `portal_link`（同源 HTTP(S) 链接）、`other_link`（其他 HTTP(S) 链接）和 `control`（其余控件）。导航项的 `disabled`、`expanded` 和标签页的 `selected` 是页面声明的状态。`observed: false` 只表示该文档本轮未找到匹配项；异步内容、不可读的嵌入页和扫描上限都可能影响结果。观察到标签或可用状态也不证明存在对应的 CLI 业务命令、账号有办理权限或操作会成功。

`snapshot` 不需要 `--allow-actions`。一次隔离探针读取已核验的主文档，并通过浏览器原生 `contentDocument` 摘要最多 10 个可访问、在布局中显示的同源 HTTP(S) 嵌入页（含可达嵌套页）。跳过隐藏、跨源、沙箱不透明、未有可读文档或可识别为登录的嵌入页，不附失败占位。`frames` 为扁平列表，不输出 URL、frame ID 或 loader ID；超过 10 个可读嵌入页或超过 100 个候选的扫描上限时标记 `framesTruncated`。嵌入页文本最多 5,000 字符，每类最多 `min(limit, 50)` 项；主文档文本最多 20,000 字符、每类默认 200 项，最大 500 项。各文档的 `truncated` 分别提示文本或条目受限。读取前后核验主文档，发现导航则丢弃结果；不提供嵌入页专用动作。

控件值默认不输出，可编辑正文也不会混入页面文本、标题或标签。仅显式传 `includeValues:true` 才在 `controls[].value` 返回普通文本、搜索、邮箱、URL、电话、数字、日期时间类输入、`textarea` 或 `contenteditable` 的文本，单值最多 500 字符；密码、隐藏、文件、复选框、单选框及下拉选项内部值仍不返回。未授权或不适用时 `value` 为 `null`，`valuesIncluded` 说明本次是否请求返回控件值。非布尔 `includeValues` 返回 `invalid_request`。摘要不返回链接目标或属性转储；可见文案和显式读取的输入值仍可能含个人信息。这是通用网页摘要，不是门户各办事服务的结构化契约。

原生下拉框保留 `selectedOptions`（最多 20 条已选文案），另给出 `multiple`、`required` 和 `options`。每项只含 `label`、`selected`、`disabled`。隐藏项与空标签不列出；单项超过 500 字符时跳过，不把截断的名称当作操作参数。每个下拉框最多检查 2,000 项、列出 50 项，每份文档合计最多列出 200 项。遇到上述长度或数量限制时该控件的 `optionsTruncated` 为 true，列表未出现的选项不一定不存在。

例如，先读 `snapshot`，从主文档 `controls` 找到 `label` 为「校区」的单选框，确认「麦庐园」可用，再按需用 `select-option`。单选和多选都按显示文案匹配，不按提交值匹配；控件超过 2,000 个选项时返回 `scan_limit`。父级禁用同样生效，隐藏或禁用的选项不能作为目标，多选替换保留这些项原来的状态。嵌入页的选项只能读取。

学习通的 `chaoxing-browser` 也提供相同的只读 `snapshot` 操作，字段与限制一致，包括嵌入框架摘要和显式开启 `includeValues` 的安全限制；不扫描链接目标。`portal-entries` 仍是智慧江财专有操作。学习通的课程、通知等结构化数据由独立的 `chaoxing` 命令提供。

固定探针在 Chromium 的隔离 JavaScript 环境中运行，不使用页面脚本替换过的 DOM 方法，也不赋予用户手势；无法建立隔离环境时返回 `session_error`，不会在页面脚本环境中重试。隔离环境仍读取当前 DOM，并不验证页面内容本身是否真实。

`reload` 不需要 `--allow-actions`，也不会重发 POST 表单。成功响应仅表示浏览器已接受刷新，不代表页面已加载完成。门户里的具体办事流程仍没有逐项验收的结构化命令。

`history-state` 不接受额外字段，无需 `--allow-actions`，不会导航，不返回历史地址或条目 ID。它与 `back`/`forward` 使用相同的站点和认证边界：缺少相邻项或相邻项不在允许范围内时，对应方向为 `false`，不会跳过该项找更远的历史。读取前后会核对主文档身份及 URL；发现变化或收到无效历史数据时返回 `session_error`。这是一次状态快照，后续操作仍会重新核对目标。

## JSONL 示例

下面展示协议内容。运行 CLI 的程序需要保持 stdin/stdout 管道打开，并逐行读取响应；收到 `ready` 后再发送请求：

```text
{"op":"navigate","url":"https://ehall.jxufe.edu.cn/"}
{"op":"portal-entries"}
{"op":"snapshot"}
{"op":"history-state"}
{"op":"dom"}
{"op":"source"}
{"op":"close"}
```

通用响应格式：

```json
{"ok":true,"op":"dom","data":{"url":"...","title":"...","tree":{},"truncated":false}}
{"ok":false,"op":"eval","error":{"code":"action_not_allowed","message":"Browser actions require --allow-actions."}}
```

请求按顺序执行，不要在同一个会话中假设多个并行页面或标签页。无效 JSON、无效请求、未知操作和会话错误都会返回错误 envelope；请求错误通常不会终止会话。启动失败则会返回 `op: null` 的错误，并以非零退出码结束。

## 页面脚本和点击

`eval`、点击、填写、选择、滚动和键盘操作默认禁用。只有在启动命令明确加入 `--allow-actions` 后，这些操作才会执行；该开关对整个会话生效。

`set-file-input` 同样需要 `--allow-actions`。请求必须由调用者显式提供 selector 和 1..20 个本地文件路径；CLI 会检查文件可读、selector 只匹配一个启用的原生 `input[type=file]`，且多文件需有 `multiple`。成功响应不回显本地路径，但文件内容会被浏览器交给当前网页，网页可能立即上传；只对可信页面使用，并仅传入本次确有必要的文件。GUI 的原生文件选择器与本 CLI 能力并不等于所有平台已实机验证。

```json
{"op":"eval","script":"document.title"}
{"op":"click","selector":"button.submit"}
{"op":"click-text","label":"课程目录"}
{"op":"fill-text","label":"关键词","value":"课表"}
{"op":"select-option","label":"校区","option":"麦庐园"}
{"op":"set-checkbox","label":"接收通知","checked":true}
{"op":"select-radio","label":"微信支付"}
{"op":"press-key","key":"Enter"}
{"op":"set-file-input","selector":"input[type=file]","files":["/local/path"]}
```

`scroll` 与 `press-key` 也要求 `--allow-actions`。滚动仅接受 `deltaX` / `deltaY` 范围 -2000..2000 的非零整数或小数，可选 CSS 容器选择器，结果只报告位置和范围。`press-key` 对当前焦点发送一次按下/释放，不提供文本输入或组合键；仅允许 `Enter`、`Tab`、`Escape`、方向键、`Home`、`End`、`PageUp`、`PageDown`、`Backspace`、`Delete`、`Space`。按键可能触发表单、快捷操作或页面脚本；它不会回报焦点内容或输入值。学习通浏览器使用同一协议。

`eval` 的 `script` 是直接在当前页面上下文执行的 JavaScript 表达式，支持等待 Promise，但返回值需要可序列化。`click` 调用 DOM 的 `element.click()`，不是物理鼠标点击，不会生成真实坐标/指针事件。页面脚本和点击可能触发提交、写入或其他服务端副作用；只对可信页面启用，并先确认目标元素和动作。

`click-text` 同样要求 `--allow-actions`。它只检查当前主文档中可见的链接、按钮及 `role=link/button` 控件，按空白归一后的完整文案匹配；重复文案返回 `ambiguous`，未找到返回 `not_found`，不会猜测或点击其中一个。它不返回链接地址、属性或控件值。该操作仍调用 DOM `click()`，可能触发页面或服务端副作用。学习通浏览器也支持此操作。

`fill-text` 同样要求 `--allow-actions`。它只检查当前主文档中最多 2,000 个可见的 `input`/`textarea`，按关联的 `<label>`、`aria-label`、placeholder 或 title 精确匹配；重复文案返回 `ambiguous`，未找到返回 `not_found`，不会猜测。仅接受 text、search、email、url、tel、number、date、datetime-local、month、week、time 和 textarea；禁用、只读、隐藏、密码、文件、选择框、复选框及单选框都不处理。单次值最多 10,000 个字符。时间类字段接受浏览器机器格式，如 `2026-03-08`（date）、`2026-03-08T09:30`（datetime-local）、`2026-03`（month）、`2026-W10`（week）、`09:30`（time）；格式无效返回 `invalid_value`，不修改字段或派发事件；空字符串表示清空。格式通过不代表满足页面业务范围。操作触发 input/change 事件以兼容受控表单，但响应不回显标签或值，也不点击提交；页面自身的事件处理器仍可能产生副作用。学习通浏览器也支持此操作。

`select-option` 同样要求 `--allow-actions`。它只检查当前主文档最多 2,000 个可见、启用且非 multiple 的 `<select>`，按关联 `<label>`、`aria-label` 或 title 唯一精确匹配控件，再按空白归一后的文案唯一匹配启用选项。控件未找到/重复分别返回 `not_found` / `ambiguous`；选项未找到/重复分别返回 `option_not_found` / `option_ambiguous`；超过扫描上限返回 `scan_limit`。操作只设置选项并触发 input/change，不回显选项值、不提交表单；页面事件处理器仍可能产生副作用。自定义弹层式下拉框不支持。学习通浏览器也支持此操作。

`select-options` 同样要求 `--allow-actions`，只操作最多 2,000 个可见、启用且带 `multiple` 的原生 `<select>`。JSON 请求形如 `{"op":"select-options","label":"课程类别","options":["必修课","通识教育"]}`；`options` 是按可见文案整体替换选择集，最多 200 项，不接受空白项或归一后重复的文案。控件及每个选项都必须唯一匹配；空列表可清空非必选控件，但不会清空 `required` 控件。操作触发 input/change，不回传当前或新选中值，也不提交表单；页面事件处理器仍可能产生副作用。自定义弹层式多选框不支持。学习通浏览器也支持此操作。

`set-checkbox` 同样要求 `--allow-actions`，且只操作当前主文档中最多 2,000 个可见、启用的原生 `input[type=checkbox]`。按关联 `<label>`、`aria-label` 或 title 精确匹配，必须唯一；不支持自定义复选框。`checked` 必须是 JSON 布尔值。已处于目标状态时不重复派发事件；否则设置状态并触发 input/change。响应不回传复选框状态、不主动提交表单；页面事件处理器仍可能产生副作用。未找到、重复或超出扫描上限分别返回 `not_found`、`ambiguous`、`scan_limit`。学习通浏览器也支持此操作。

`select-radio` 同样要求 `--allow-actions`，只检查最多 2,000 个可见、启用的原生 `input[type=radio]`，按关联 `<label>`、`aria-label` 或 title 精确匹配唯一单选项。已选中时不重复触发点击；否则调用该原生控件的 click，以便浏览器按 radio 组规则更新选择并派发标准事件。响应不回传选中状态、不主动提交表单，但页面事件处理器仍可能产生副作用；不支持自定义单选控件。未找到、重复或超出扫描上限分别返回 `not_found`、`ambiguous`、`scan_limit`。学习通浏览器也支持此操作。

## 登录态、浏览器隔离与限制

- CLI 使用应用数据目录中的账号认证信息；可用 `--account ID` 选择账号。若尚未登录或认证失效，请先在应用或 CLI 完成登录。二次验证需要人工交互时，CLI 无法代替用户完成。
- 每次运行都会启动独立浏览器和临时 profile，不会复用应用内嵌 WebView 的 `localStorage` / `sessionStorage`。会话使用应用认证信息建立 CAS 登录；浏览器 profile 在关闭时删除。
- TGC 等认证票据不会作为 JSON 输出。请仍将 DOM、HTML 和页面脚本返回值视为可能含有个人信息的敏感数据，不要未经筛查就写入日志、提交到仓库或粘贴到公共服务。
- Edge/Chrome 必须已安装，且设备需要能访问智慧江财及其认证站点。校园网策略可能影响校外连接。
- `source` 和 `dom` 读取的是当前页面状态；不要把它们当成门户 API 或稳定的数据模型。页面结构变更可能使 CSS selector 或脚本失效。

更多 CLI 通用契约、账号管理与错误码参见 [§55 CLI 入口与内核](agents/55-CLI入口与内核.md)。内嵌 WebView 的统一认证背景参见 [§40 智慧江财内嵌网页](agents/40-智慧江财（ehall）内嵌网页·复用统一认证登录态.md)。
