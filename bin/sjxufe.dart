/// **CLI 入口**（与 GUI 是同一个应用、同一份内核，只是启动方式不同）。
///
/// 用法见 `sjxufe help` 与 `docs/agents/55-CLI入口与内核.md`。
///
/// 两个必须记住的约束：
/// 1. 本入口**只能 import 纯 Dart 的代码**（内核 + 数据层 + 领域层）。
///    `dart run bin/sjxufe.dart` 跑在纯 Dart VM 上，一旦 import 到
///    `package:flutter/...`（哪怕只是 foundation）就会因为 `dart:ui` 不存在而编译失败。
///    守卫：`test/cli_kernel_purity_test.dart`。
/// 2. **stdout 只放结果**（JSON / 人读文本），诊断走 stderr —— agent 直接
///    `sjxufe ... | jq` 时不该被日志污染。
library;

import 'dart:io';

import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/ehall_browser_command.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == 'ehall-browser') {
    final code = await runEhallBrowserCli(
      args.skip(1).toList(),
      input: stdin,
      out: stdout,
      err: stderr,
    );
    await stdout.flush();
    exit(code);
  }
  final code = await runCli(
    args,
    out: stdout,
    err: stderr,
    // 终端里默认人读、被管道/重定向时默认 JSON（agent 走的就是后者）。
    stdoutIsTerminal: stdout.hasTerminal,
  );
  // 关掉内核已经做过（runCli 的 finally），这里只需要定退出码。
  await stdout.flush();
  exit(code);
}
