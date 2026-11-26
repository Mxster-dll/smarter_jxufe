/// CLI 的分发器：解析 → 打开内核 → 执行 → 输出信封 → 退出码。
///
/// **入口只有一处**：`bin/sjxufe.dart` 调 [runCli]。GUI 侧不经过这里
/// （同一份内核，见 `lib/kernel/app_kernel.dart`）。
///
/// 输出契约（**agent 优先**，用户 2026-11-04 口径）：
/// - 成功：`{"ok":true,"command":…,"version":…,"data":{…},"meta":{…}}`
/// - 失败：`{"ok":false,"command":…,"version":…,"error":{"code":…,"message":…}}`
/// - `--human` 时改用命令自己给的排版文本（没有就退回 JSON）；
/// - **stdout 只放结果**，诊断/进度一律走 stderr（`--verbose` 才出）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/account_commands.dart';
import 'package:smarter_jxufe/cli/commands/calendar_commands.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/cli/commands/electricity_commands.dart';
import 'package:smarter_jxufe/cli/commands/ehall_commands.dart';
import 'package:smarter_jxufe/cli/commands/grades_commands.dart';
import 'package:smarter_jxufe/cli/commands/public_query_commands.dart';
import 'package:smarter_jxufe/cli/commands/rules_commands.dart';
import 'package:smarter_jxufe/cli/commands/schedule_commands.dart';
import 'package:smarter_jxufe/cli/commands/student_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// CLI 自身的契约版本（与 App 版本解耦：这里是**输出格式**的版本）。
const String kCliVersion = '0.1.0';

/// 默认命令表（新增功能域在这里登记，见 `docs/agents/55-CLI入口与内核.md`）。
List<CliCommand> defaultCliCommands() => [
  StatusCommand(),
  AccountsCommand(),
  LoginCommand(),
  LogoutCommand(),
  GradesCommand(),
  WeightedCommand(),
  ScheduleCommand(),
  TodayCommand(),
  StudentCommand(),
  TermsCommand(),
  TimetableCommand(),
  FreeClassroomCommand(),
  ElectricityCommand(),
  EhallCommand(),
  CurriculumCommand(),
  RulesCommand(),
  CalendarCommand(),
];

/// 打开内核的钩子（测试可替换成「用临时数据目录的内核」）。
typedef KernelOpener =
    Future<AppKernel> Function({String? dataDir, String? account});

/// 进程退出码（0 = 成功）。
const int kExitOk = 0;

/// 跑一次 CLI。返回**进程退出码**（调用方 `exit(code)`）。
///
/// [out] / [err] 可注入，便于测试直接抓输出。
Future<int> runCli(
  List<String> argv, {
  required StringSink out,
  required StringSink err,
  List<CliCommand>? commands,
  KernelOpener? openKernel,
  DateTime? now,
  bool stdoutIsTerminal = false,
}) async {
  final table = commands ?? defaultCliCommands();
  final byName = {for (final c in table) c.name: c};
  final options = parseCliArgs(argv);
  final verbose = options.boolOf('verbose');
  // 默认输出形态：**给 agent 的是 JSON，给人看的终端是人读文本**。
  // 判据是「stdout 是不是终端」（`bin/sjxufe.dart` 传 `stdout.hasTerminal`）：
  // 管道/重定向（agent 抓输出）→ JSON；人在终端里敲 → 可读文本。
  // 显式 `--json` / `--human` 永远优先。
  final asJson = options.boolOf('json')
      ? true
      : options.boolOf('human')
      ? false
      : !stdoutIsTerminal;
  final commandName = options.command;

  void emitJson(Object? value) => out.writeln(
    const JsonEncoder.withIndent('  ').convert(value),
  );

  // ── 没有子命令 / 要帮助 ──────────────────────────────────────────────
  if (commandName == null || options.boolOf('help') || options.boolOf('h')) {
    if (commandName != null && commandName != 'help' && asJson) {
      // `sjxufe grades --help` → 只打该命令的用法（JSON 形态）
      final c = byName[commandName];
      if (c != null) {
        emitJson({
          'ok': true,
          'command': c.name,
          'version': kCliVersion,
          'data': {'usage': c.usage, 'summary': c.summary},
        });
        return kExitOk;
      }
    }
    _writeHelp(out, table, asJson: asJson);
    return kExitOk;
  }

  // ── 内置：version / help ─────────────────────────────────────────────
  if (commandName == 'version' || options.boolOf('version')) {
    if (asJson) {
      emitJson({
        'ok': true,
        'command': 'version',
        'version': kCliVersion,
        'data': {'cli': kCliVersion, 'dart': _dartVersion()},
      });
    } else {
      out.writeln('sjxufe $kCliVersion');
    }
    return kExitOk;
  }
  if (commandName == 'help') {
    final target = options.rest.isEmpty ? null : options.rest.first;
    if (target != null) {
      final c = byName[target];
      if (c == null) {
        _writeError(err, out, asJson, commandName, CliException(
          CliErrorCode.usage,
          '没有这个命令：$target',
          hint: '`sjxufe help` 列出全部命令。',
        ));
        return CliErrorCode.usage.exitCode;
      }
      if (asJson) {
        emitJson({
          'ok': true,
          'command': 'help',
          'version': kCliVersion,
          'data': {
            'name': c.name,
            'summary': c.summary,
            'usage': c.usage,
            'needsLogin': c.needsLogin,
          },
        });
      } else {
        out.writeln('${c.name} —— ${c.summary}\n');
        out.writeln(c.usage);
      }
      return kExitOk;
    }
    _writeHelp(out, table, asJson: asJson);
    return kExitOk;
  }

  // ── 找命令 ───────────────────────────────────────────────────────────
  final command = byName[commandName];
  if (command == null) {
    _writeError(
      err,
      out,
      asJson,
      commandName,
      CliException(
        CliErrorCode.usage,
        '没有这个命令：$commandName',
        hint: '`sjxufe help` 列出全部命令。',
      ),
    );
    return CliErrorCode.usage.exitCode;
  }

  final stopwatch = Stopwatch()..start();
  AppKernel? kernel;
  try {
    final dataDir = options.opt('data-dir');
    final account = options.opt('account');
    kernel = await (openKernel ?? _defaultOpenKernel)(
      dataDir: dataDir,
      account: account,
    );
    final ctx = CliRunContext(
      kernel: kernel,
      options: options,
      verbose: verbose,
      now: now,
    );
    final timeout = Duration(seconds: options.intOpt('timeout') ?? 90);
    final result = await command.run(ctx).timeout(timeout);
    stopwatch.stop();

    final meta = <String, Object?>{
      'account': await _safeAccount(kernel),
      'dataDir': kernel.dataDir,
      'durationMs': stopwatch.elapsedMilliseconds,
      ...result.meta,
    };

    if (asJson) {
      emitJson({
        'ok': true,
        'command': command.name,
        'version': kCliVersion,
        'data': result.data,
        'meta': meta,
      });
    } else {
      out.writeln(result.human ?? _fallbackHuman(result.data));
    }
    return kExitOk;
  } on TimeoutException {
    stopwatch.stop();
    _writeError(err, out, asJson, command.name, CliException(
      CliErrorCode.network,
      '命令超时（${options.intOpt('timeout') ?? 90}s）。',
      hint: '网络慢时可加 `--timeout 180`；只想看本地缓存请加 `--cached`。',
    ));
    return CliErrorCode.network.exitCode;
  } on CliException catch (e) {
    stopwatch.stop();
    _writeError(err, out, asJson, command.name, e);
    return e.code.exitCode;
  } on KernelAuthError catch (e) {
    stopwatch.stop();
    final mapped = classifyCliError(e, verbose: verbose);
    _writeError(err, out, asJson, command.name, mapped);
    return mapped.code.exitCode;
  } on KernelNetworkError catch (e) {
    stopwatch.stop();
    final mapped = classifyCliError(e, verbose: verbose);
    _writeError(err, out, asJson, command.name, mapped);
    return mapped.code.exitCode;
  } catch (e, st) {
    stopwatch.stop();
    if (verbose) err.writeln('[sjxufe] 未预期异常：$e\n$st');
    final mapped = classifyCliError(e, verbose: verbose);
    _writeError(err, out, asJson, command.name, mapped);
    return mapped.code.exitCode;
  } finally {
    await kernel?.close();
  }
}

/// 把数据层的异常翻译成「agent 能据此做决定」的错误码。
///
/// 为什么需要这层：仓库层把失败包成 `Failure`（`dartz` 的 Either）+ 各种 `StateError`，
/// 层层包完只剩一句中文消息。**按消息里的关键判据分类**是这里唯一可行的做法，
/// 所以这几条关键字是**约定**，改动请同步 `docs/agents/55-CLI入口与内核.md`：
/// - 登录态失效 → `auth_failed`（退出码 4，让人去 `sjxufe login`，重试没有意义）
/// - 网络/超时/解析 → `network_failed`（退出码 4，可以重试）
/// - 其余 → `internal`
CliException classifyCliError(Object error, {bool verbose = false}) {
  if (error is CliException) return error;
  if (error is KernelNetworkError) {
    return CliException(
      CliErrorCode.network,
      error.message,
      hint: '检查网络连接后重试。',
    );
  }
  if (error is KernelAuthError) {
    return CliException(
      CliErrorCode.auth,
      error.message,
      hint: '登录态已失效：跑一次 `sjxufe login --user <学号>`。',
    );
  }
  final text = '$error';
  const authMarkers = [
    'KernelAuthError',
    '凭证已失效',
    '重新登录',
    'TGC',
    'MFA',
    '未经授权',
  ];
  if (authMarkers.any(text.contains)) {
    return CliException(
      CliErrorCode.auth,
      text,
      hint: '登录态已失效：跑一次 `sjxufe login --user <学号>`（GUI 里登录也有效，登录态是同一份）。',
    );
  }
  const networkMarkers = [
    'SocketException',
    'DioException',
    'Connection',
    'timed out',
    '超时',
    'HandshakeException',
  ];
  if (networkMarkers.any(text.contains)) {
    return CliException(
      CliErrorCode.network,
      text,
      hint: '网络这条路失败：确认能访问校园网/教务，或加 `--cached` 先看本地缓存。',
    );
  }
  return CliException(
    CliErrorCode.internal,
    '内部错误：$text',
    hint: verbose ? null : '加 `--verbose` 看堆栈。',
  );
}

Future<AppKernel> _defaultOpenKernel({String? dataDir, String? account}) =>
    AppKernel.open(dataDir: dataDir, account: account);

Future<String?> _safeAccount(AppKernel kernel) async {
  try {
    final a = await kernel.resolveAccount();
    return a.isEmpty ? null : a;
  } catch (_) {
    return null;
  }
}

String _dartVersion() {
  // `Platform.version` 形如 `3.10.7 (stable) (Tue Dec 23 ...) on "windows_x64"`，
  // 只取前两段（版本 + 渠道）—— agent 关心的是「哪个 SDK」而不是构建时间。
  final parts = Platform.version.split(' ');
  return parts.length >= 2 ? '${parts[0]} ${parts[1]}' : Platform.version;
}

String _fallbackHuman(Map<String, Object?> data) =>
    const JsonEncoder.withIndent('  ').convert(data);

void _writeError(
  StringSink err,
  StringSink out,
  bool asJson,
  String command,
  CliException e,
) {
  if (asJson) {
    out.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'ok': false,
        'command': command,
        'version': kCliVersion,
        'error': {
          'code': e.code.wire,
          'message': e.message,
          if (e.hint != null) 'hint': e.hint,
          if (e.details != null) 'details': e.details,
        },
      }),
    );
    return;
  }
  err.writeln('✗ $command 失败（${e.code.wire}）：${e.message}');
  if (e.hint != null) err.writeln('  → ${e.hint}');
}

void _writeHelp(StringSink out, List<CliCommand> table, {required bool asJson}) {
  if (asJson) {
    out.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'ok': true,
        'command': 'help',
        'version': kCliVersion,
        'data': {
          'cli': 'sjxufe',
          'version': kCliVersion,
          'globalOptions': [
            {'name': '--json', 'desc': '机器可读输出（默认）'},
            {'name': '--human', 'desc': '人读排版输出'},
            {'name': '--data-dir <路径>', 'desc': '数据目录（默认仓库根 app_data/）'},
            {'name': '--account <学号>', 'desc': '本次使用的账号（不改磁盘上的当前账号）'},
            {'name': '--cached', 'desc': '只读本地缓存，不联网'},
            {'name': '--timeout <秒>', 'desc': '单条命令超时（默认 90）'},
            {'name': '--verbose', 'desc': '诊断写 stderr'},
          ],
          'commands': [
            for (final c in table)
              {
                'name': c.name,
                'summary': c.summary,
                'usage': c.usage,
                'needsLogin': c.needsLogin,
              },
          ],
        },
      }),
    );
    return;
  }

  out.writeln('sjxufe $kCliVersion —— 智慧er江财的命令行入口（与 GUI 共用同一个内核）');
  out.writeln('');
  out.writeln('用法：sjxufe <命令> [选项]   或   sjxufe <命令> --help');
  out.writeln('');
  out.writeln('全局选项：');
  out.writeln('  --json              机器可读输出（默认；agent 用这个）');
  out.writeln('  --human             人读排版输出');
  out.writeln('  --data-dir <路径>   数据目录（默认：仓库根 app_data/）');
  out.writeln('  --account <学号>    本次使用的账号（不改磁盘上的当前账号）');
  out.writeln('  --cached            只读本地缓存，不联网');
  out.writeln('  --timeout <秒>      单条命令超时（默认 90）');
  out.writeln('  --verbose           诊断写 stderr');
  out.writeln('');
  out.writeln('命令：');
  final width = table.map((c) => c.name.length).fold(0, (a, b) => a > b ? a : b);
  for (final c in table) {
    out.writeln('  ${c.name.padRight(width + 2)}${c.summary}');
  }
  out.writeln('');
  out.writeln('退出码：0 成功 / 1 内部错误 / 2 用法错误 / 3 未登录 / 4 认证或网络失败 / 5 缓存未命中 / 6 不可用');
}
