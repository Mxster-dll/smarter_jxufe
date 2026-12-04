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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smarter_jxufe/cli/chaoxing_browser_command.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/ehall_browser_command.dart';

Future<void> main(List<String> args) async {
  final runBrowser = switch (args.firstOrNull) {
    'ehall-browser' => runEhallBrowserCli,
    'chaoxing-browser' => runChaoxingBrowserCli,
    _ => null,
  };
  if (runBrowser != null) {
    final options = parseCliArgs(args);
    // 帮助使用统一命令目录，不建立账号会话，也不启动浏览器。
    if (!options.boolOf('help') && !options.boolOf('h')) {
      final code = await runBrowser(
        args.skip(1).toList(),
        input: stdin,
        out: stdout,
        err: stderr,
      );
      await stdout.flush();
      exit(code);
    }
  }
  final inputIsTerminal = stdin.hasTerminal;
  final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
  final secretLines = StreamIterator(lines);
  bool? previousEcho;
  void restoreEcho() {
    final echo = previousEcho;
    if (echo != null) {
      stdin.echoMode = echo;
      previousEcho = null;
    }
  }
  Future<String?> readSecretLine() async {
    final interrupt = ProcessSignal.sigint.watch().listen((_) {
      restoreEcho();
      exit(130);
    });
    try {
      previousEcho = stdin.echoMode;
      stdin.echoMode = false;
      return await secretLines.moveNext() ? secretLines.current : null;
    } finally {
      restoreEcho();
      await interrupt.cancel();
      stderr.writeln();
    }
  }

  final int code;
  try {
    code = await runCli(
      args,
      out: stdout,
      err: stderr,
      // 终端里默认人读、被管道/重定向时默认 JSON（agent 走的就是后者）。
      stdoutIsTerminal: stdout.hasTerminal,
      watchInterrupt: ProcessSignal.sigint.watch,
      inputLines: lines,
      inputIsTerminal: inputIsTerminal,
      readSecretLine: inputIsTerminal ? readSecretLine : null,
      readInputLine: inputIsTerminal ? null : () async {
        try {
          return await lines.first;
        } on StateError {
          return null;
        }
      },
    );
  } finally {
    restoreEcho();
    await secretLines.cancel();
  }
  // 关掉内核已经做过（runCli 的 finally），这里只需要定退出码。
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
