# 智慧江财无头浏览器 CLI 使用指南

`ehall-browser` 会启动一个独立的无头 Edge/Chrome 浏览器，使用应用已保存的智慧江财登录态打开门户，并通过 JSON Lines（JSONL）让脚本或 agent 导航、读取页面和 DOM。它适合开发、调试及自动化读取，不会启动 Flutter 界面。

## 启动

在仓库根目录运行：

```powershell
# 开发期：需要 Dart SDK
dart run bin/sjxufe.dart ehall-browser

# 显式选择账号或应用数据目录（通常不需要）
dart run bin/sjxufe.dart ehall-browser --account <账号ID> --data-dir <目录>

# 允许页面 JavaScript 与点击操作；默认关闭，见下文安全说明
dart run bin/sjxufe.dart ehall-browser --allow-actions
```

也可以使用编译后的 `sjxufe` / `sjxufe.exe`，把 `dart run bin/sjxufe.dart` 替换成可执行文件路径。程序会优先查找系统已安装的 Edge 或 Chrome；如果没有自动找到，可设置 `SJXUFE_BROWSER_PATH` 为浏览器可执行文件的完整路径。

启动成功后，程序保持运行并先在 stdout 输出一行：

```json
{"ok":true,"event":"ready","data":{"browser":"headless","allowActions":false}}
```

随后持续从 stdin 读取请求。每行必须是一个 JSON 对象；每条请求对应 stdout 上的一行 JSON 响应。发送 `close` 操作或关闭 stdin（EOF）即可结束。stdout 是机器接口，不要把调试文本混入其中；启动诊断会写到 stderr。

## 操作

| 请求 | 作用 | 成功响应中的 `data` |
|---|---|---|
| `{"op":"navigate","url":"https://ehall.jxufe.edu.cn/..."}` | 导航到门户同源页面，等待本次主文档加载 | 实际落点 URL，不含查询参数与片段 |
| `{"op":"source"}` | 读取当前页面 `document.documentElement.outerHTML` | HTML 字符串，页面大时可能很长 |
| `{"op":"dom"}` | 读取当前页面的 DOM 树快照 | 含 URL、标题和树的对象 |
| `{"op":"back"}` / `{"op":"forward"}` | 浏览器历史后退 / 前进 | 是否已发起导航 |
| `{"op":"reload"}` | 在同一会话中刷新当前门户页面；只刷新已确认由 GET 加载的文档 | `true` = 已发起刷新；`false` = 未刷新（站外、加载失败、非 GET 或请求方法不明） |
| `{"op":"screenshot","path":"page.png"}` | 保存当前页面的 PNG 截图，不覆盖已有文件 | 文件路径、格式和字节数 |
| `{"op":"eval","script":"document.title"}` | 在页面上下文执行 JavaScript | 可 JSON 序列化的返回值 |
| `{"op":"click","selector":"button.submit"}` | 查找第一个匹配的 CSS 元素并调用其 `click()` | 如 `{"ok":true,"tag":"button","id":null}` |
| `{"op":"close"}` | 关闭浏览器并结束会话 | `null` |

`navigate` 仅允许 `ehall.jxufe.edu.cn` 的同源 HTTP(S) 地址（标准端口）。浏览器自行处理门户的认证跳转；未落在门户页面、停在认证回调或无法确认加载时返回 `session_error`，不回显认证地址。新文档等待本次主文档的 `load`，同文档跳转不等待额外的加载事件；成功不代表单页应用的后续异步请求已完成。

DOM 快照限制为最多 5,000 个节点、32 层深；超出时结果会标记 `truncated`。文本长度、属性数量和属性值长度也有限制。需要完整原始 HTML 时使用 `source`，但注意它可能返回大量内容。

`reload` 不需要 `--allow-actions`，也不会重发 POST 表单。成功响应仅表示浏览器已接受刷新，不代表页面已加载完成。门户里的具体办事流程仍没有逐项验收的结构化命令。

## JSONL 示例

下面展示协议内容。运行 CLI 的程序需要保持 stdin/stdout 管道打开，并逐行读取响应；收到 `ready` 后再发送请求：

```text
{"op":"navigate","url":"https://ehall.jxufe.edu.cn/"}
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

`eval` 与 `click` 默认禁用。只有在启动命令明确加入 `--allow-actions` 后，两种操作才会执行；该开关对整个会话生效。

```json
{"op":"eval","script":"document.title"}
{"op":"click","selector":"button.submit"}
```

`eval` 的 `script` 是直接在当前页面上下文执行的 JavaScript 表达式，支持等待 Promise，但返回值需要可序列化。`click` 调用 DOM 的 `element.click()`，不是物理鼠标点击，不会生成真实坐标/指针事件。页面脚本和点击可能触发提交、写入或其他服务端副作用；只对可信页面启用，并先确认目标元素和动作。

## 登录态、浏览器隔离与限制

- CLI 使用应用数据目录中的账号认证信息；可用 `--account ID` 选择账号。若尚未登录或认证失效，请先在应用或 CLI 完成登录。二次验证需要人工交互时，CLI 无法代替用户完成。
- 每次运行都会启动独立浏览器和临时 profile，不会复用应用内嵌 WebView 的 `localStorage` / `sessionStorage`。会话使用应用认证信息建立 CAS 登录；浏览器 profile 在关闭时删除。
- TGC 等认证票据不会作为 JSON 输出。请仍将 DOM、HTML 和页面脚本返回值视为可能含有个人信息的敏感数据，不要未经筛查就写入日志、提交到仓库或粘贴到公共服务。
- Edge/Chrome 必须已安装，且设备需要能访问智慧江财及其认证站点。校园网策略可能影响校外连接。
- `source` 和 `dom` 读取的是当前页面状态；不要把它们当成门户 API 或稳定的数据模型。页面结构变更可能使 CSS selector 或脚本失效。

更多 CLI 通用契约、账号管理与错误码参见 [§55 CLI 入口与内核](agents/55-CLI入口与内核.md)。内嵌 WebView 的统一认证背景参见 [§40 智慧江财内嵌网页](agents/40-智慧江财（ehall）内嵌网页·复用统一认证登录态.md)。
