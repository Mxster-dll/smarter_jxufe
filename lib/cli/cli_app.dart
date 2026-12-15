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

import 'package:smarter_jxufe/cli/cli_capabilities.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/aa_commands.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/cli/commands/account_commands.dart';
import 'package:smarter_jxufe/cli/commands/auth_qr_command.dart';
import 'package:smarter_jxufe/cli/commands/avatar_commands.dart';
import 'package:smarter_jxufe/cli/commands/calendar_commands.dart';
import 'package:smarter_jxufe/cli/commands/campus_commands.dart';
import 'package:smarter_jxufe/cli/commands/campus_map_commands.dart';
import 'package:smarter_jxufe/cli/commands/classroom_alias_commands.dart';
import 'package:smarter_jxufe/cli/commands/competition_award_commands.dart';
import 'package:smarter_jxufe/cli/commands/chaoxing_commands.dart';
import 'package:smarter_jxufe/cli/commands/course_selection_commands.dart';
import 'package:smarter_jxufe/cli/commands/cxstar_commands.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/cli/commands/data_center_commands.dart';
import 'package:smarter_jxufe/cli/commands/electricity_commands.dart';
import 'package:smarter_jxufe/cli/commands/ehall_commands.dart';
import 'package:smarter_jxufe/cli/commands/fill_form_commands.dart';
import 'package:smarter_jxufe/cli/commands/grades_commands.dart';
import 'package:smarter_jxufe/cli/commands/transcript_commands.dart';
import 'package:smarter_jxufe/cli/commands/graduation_commands.dart';
import 'package:smarter_jxufe/cli/commands/network_commands.dart';
import 'package:smarter_jxufe/cli/commands/mail_commands.dart';
import 'package:smarter_jxufe/cli/commands/net_fee_commands.dart';
import 'package:smarter_jxufe/cli/commands/overview_commands.dart';
import 'package:smarter_jxufe/cli/commands/platform_commands.dart';
import 'package:smarter_jxufe/cli/commands/leave_commands.dart';
import 'package:smarter_jxufe/cli/commands/library_edu_commands.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/cli/commands/public_query_commands.dart';
import 'package:smarter_jxufe/cli/commands/recommendation_commands.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/cli/commands/rules_commands.dart';
import 'package:smarter_jxufe/cli/commands/schedule_commands.dart';
import 'package:smarter_jxufe/cli/commands/score_estimate_commands.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/cli/commands/sites_commands.dart';
import 'package:smarter_jxufe/cli/commands/ssp_commands.dart';
import 'package:smarter_jxufe/cli/commands/student_commands.dart';
import 'package:smarter_jxufe/cli/commands/tice_commands.dart';
import 'package:smarter_jxufe/cli/commands/wiki_commands.dart';
import 'package:smarter_jxufe/cli/commands/zongce_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// CLI 自身的契约版本（与 App 版本解耦：这里是**输出格式**的版本）。
const String kCliVersion = '0.1.0';

const _browserActionPolicy = {
  'flag': '--allow-actions',
  'enabledByDefault': false,
  'gatedOperations': [
    'eval', 'click', 'scroll', 'click-text', 'fill-text', 'select-option',
    'select-options', 'set-checkbox', 'select-radio', 'press-key', 'set-file-input',
  ],
  'mayChangeRemoteState': true,
};

const _discoveryCommands = <String, Map<String, Object?>>{
  'capabilities': {
    'name': 'capabilities',
    'summary': '列出 CLI 命令及其 GUI 业务覆盖范围',
    'usage': 'sjxufe capabilities [--json]',
    'needsLogin': false,
    'protocol': 'envelope',
  },
  'ehall-browser': {
    'name': 'ehall-browser',
    'summary': '启动智慧江财浏览会话（JSONL，含网页前进后退）',
    'usage':
        'sjxufe ehall-browser [--account ID] [--data-dir PATH] [--allow-actions]',
    'needsLogin': true,
    'protocol': 'jsonl',
    'supportsCached': false,
    'actionPolicy': _browserActionPolicy,
  },
  'chaoxing-browser': {
    'name': 'chaoxing-browser',
    'summary': '启动学习通学习空间浏览会话（JSONL，含只读页面摘要）',
    'usage':
        'sjxufe chaoxing-browser [--account ID] [--data-dir PATH] [--allow-actions]',
    'needsLogin': true,
    'protocol': 'jsonl',
    'supportsCached': false,
    'actionPolicy': _browserActionPolicy,
  },
};

/// Concrete exceptions to the command-level offline default. These are
/// examples only. The dispatcher still checks the complete argument list.
List<List<String>> _cachedExamples(CliCommand command) {
  final List<List<String>> examples = switch (command) {
    AvatarCommand() => const [['show']],
    TranscriptCommand() => const [['info'], ['prefill']],
    ElectricityCommand() => const [[], ['binding']],
    CourseSelectionCommand() => const [['credit-gap']],
    MailCommand() => const [['info']],
    JhReadCommand() => const [['screen']],
    ReadCreditCommand() => const [['rules']],
    LibraryEduCommand() => const [['bank']],
    LibrarySyncCommand() => const [
      ['local-status'], ['auto-upload'], ['enable'], ['clear'],
    ],
    CxstarCommand() => const [['session', 'status']],
    _ => const [],
  };
  return [for (final args in examples) [command.name, ...args, '--cached']];
}

Map<String, Object?> _commandInfo(CliCommand c) => {
  'name': c.name,
  'summary': c.summary,
  'usage': c.usage,
  'needsLogin': c.needsLogin,
  'protocol': 'envelope',
  'supportsCached': c.cachedMode == CliCachedMode.readOnly,
  if (_cachedExamples(c) case final examples when examples.isNotEmpty)
    'cachedExamples': examples,
};

Iterable<Map<String, Object?>> _commandInfos(List<CliCommand> table) sync* {
  yield* table.map(_commandInfo);
  yield* _discoveryCommands.values;
}

/// 默认命令表（新增功能域在这里登记，见 `docs/agents/55-CLI入口与内核.md`）。
List<CliCommand> defaultCliCommands() => [
  AiCommand(),
  StatusCommand(),
  AccountsCommand(),
  AvatarCommand(),
  LoginCommand(),
  AuthQrCommand(),
  LogoutCommand(),
  GradesCommand(),
  TranscriptCommand(),
  WeightedCommand(),
  ScheduleCommand(),
  ReschedulesCommand(),
  TodayCommand(),
  LiveClassCommand(),
  StudentCommand(),
  TermsCommand(),
  TimetableCommand(),
  FreeClassroomCommand(),
  ClassroomAliasesCommand(),
  FreeTimeCommand(),
  PublicOptionsCommand(),
  ElectricityCommand(),
  NetFeeCommand(),
  OverviewCommand(),
  PlatformsCommand(),
  NetworkCommand(),
  LeaveCommand(),
  MailCommand(),
  EhallCommand(),
  CurriculumCommand(),
  TeachingPlanCommand(),
  PracticeCurriculumCommand(),
  DataCenterCommand(),
  CourseSelectionCommand(),
  GraduationCommand(),
  RulesCommand(),
  SitesCommand(),
  CampusCommand(),
  CampusMapCommand(),
  WikiCommand(),
  VolunteerCommand(),
  SecondClassCommand(),
  CompetitionCommand(),
  CompetitionAwardCommand(),
  RecommendationCommand(),
  AaCommand(),
  MaterialsCommand(),
  FillFormCommand(),
  ZongceCommand(),
  ScoreEstimateCommand(),
  SettingsCommand(),
  ChaoxingCommand(),
  TiceCommand(),
  JhReadCommand(),
  ReadCreditCommand(),
  LibraryEduCommand(),
  LibrarySyncCommand(),
  CxstarCommand(),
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
  Future<String?> Function()? readInputLine,
  Future<String?> Function()? readSecretLine,
  Stream<String>? inputLines,
  bool inputIsTerminal = false,
  Stream<void> Function()? watchInterrupt,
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
  Map<String, Object?>? commandInfo(String name) {
    final command = byName[name];
    return command == null ? _discoveryCommands[name] : _commandInfo(command);
  }

  void emitJson(Object? value) =>
      out.writeln(const JsonEncoder.withIndent('  ').convert(value));

  int usageError(String command, String message, {String? hint}) {
    _writeError(err, out, asJson, command, CliUsageException(message, hint: hint));
    return CliErrorCode.usage.exitCode;
  }

  int unknownCommand(String command, String target) => usageError(
    command, '没有这个命令：$target', hint: '`sjxufe help` 列出全部命令。',
  );

  void writeCommandUsage(Map<String, Object?> command) {
    out.writeln(command['usage']);
    if (command['cachedExamples'] case final List<List<String>> examples) {
      out.writeln('离线只读示例（部分查询需要本地账号或缓存）：');
      for (final argv in examples) {
        out.writeln('  sjxufe ${argv.join(' ')}');
      }
    }
    if (command.containsKey('actionPolicy')) {
      out.writeln('默认允许页面读取和导航。点击、表单编辑、文件选择和脚本等操作'
          '须显式启用 --allow-actions，可能改变平台数据。');
    }
  }

  // ── 没有子命令 / 要帮助 ──────────────────────────────────────────────
  if (commandName == null || options.boolOf('help') || options.boolOf('h')) {
    if (commandName != null && commandName != 'help' && commandName != 'version') {
      // `sjxufe grades --help` → 只打该命令的用法（JSON 形态）
      final c = commandInfo(commandName);
      if (c == null) return unknownCommand(commandName, commandName);
      if (asJson) {
        emitJson({
          'ok': true,
          'command': commandName,
          'version': kCliVersion,
          'data': c,
        });
      } else {
        writeCommandUsage(c);
      }
      return kExitOk;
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
    if (options.rest.length > 1) {
      return usageError(commandName, '用法：sjxufe help [命令]');
    }
    final target = options.rest.isEmpty ? null : options.rest.first;
    if (target != null) {
      final c = commandInfo(target);
      if (c == null) return unknownCommand(commandName, target);
      if (asJson) {
        emitJson({
          'ok': true,
          'command': 'help',
          'version': kCliVersion,
          'data': c,
        });
      } else {
        out.writeln('${c['name']} —— ${c['summary']}\n');
        writeCommandUsage(c);
      }
      return kExitOk;
    }
    _writeHelp(out, table, asJson: asJson);
    return kExitOk;
  }

  if (commandName == 'capabilities') {
    if (options.rest.isNotEmpty) {
      return usageError(commandName, '用法：sjxufe capabilities [--json]');
    }
    final available = {...byName.keys, ..._discoveryCommands.keys};
    final features = [
      for (final f in cliFeatureCoverage)
        if (f.commands.every(available.contains)) f,
    ];
    if (asJson) {
      emitJson({
        'ok': true,
        'command': 'capabilities',
        'version': kCliVersion,
        'data': {
          'schemaVersion': 1,
          'commands': _commandInfos(table).toList(),
          'features': features.map((f) => f.toJson()).toList(),
        },
      });
    } else {
      for (final f in features) {
        out.writeln(
          '${f.title} [${f.status}] ${f.commands.join(", ")} ${f.note}'
              .trimRight(),
        );
      }
    }
    return kExitOk;
  }

  // ── 找命令 ───────────────────────────────────────────────────────────
  final command = byName[commandName];
  if (command == null) {
    return unknownCommand(commandName, commandName);
  }

  final stopwatch = Stopwatch()..start();
  AppKernel? kernel;
  try {
    command.validateOptions(options);
    if (options.boolOf('cached')) {
      switch (command.cachedModeFor(options)) {
        case CliCachedMode.writes:
          throw CliUsageException('该命令会修改本地数据，不能与 --cached 一起使用。');
        case CliCachedMode.unavailable:
          throw CliException(
            CliErrorCode.cacheMiss,
            '${command.name} 没有可用的离线模式。',
            hint: '去掉 --cached 后再执行。',
          );
        case CliCachedMode.readOnly:
          break;
      }
    }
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
      diagnostics: err,
      now: now,
      commandRegistry: table,
      readInputLine: readInputLine,
      readSecretLine: readSecretLine,
      inputLines: inputLines,
      inputIsTerminal: inputIsTerminal,
      watchInterrupt: watchInterrupt,
    );
    final timeout = Duration(seconds: options.intOpt('timeout') ?? 90);
    final result = await executeCliCommand(command, ctx, timeout: timeout);
    stopwatch.stop();

    final meta = <String, Object?>{
      if (!result.meta.containsKey('account'))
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
    _writeError(
      err,
      out,
      asJson,
      command.name,
      CliException(
        CliErrorCode.network,
        '命令超时（${options.intOpt('timeout') ?? 90}s）。',
        hint: '网络慢时可加 `--timeout 180`；只想看本地缓存请加 `--cached`。',
      ),
    );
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
  } on PathAccessException catch (e) {
    // The exception includes the local path, even in verbose mode.
    stopwatch.stop();
    final mapped = classifyCliError(e);
    _writeError(err, out, asJson, command.name, mapped);
    return mapped.code.exitCode;
  } on LocalDataBusyException catch (e) {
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

void _writeHelp(
  StringSink out,
  List<CliCommand> table, {
  required bool asJson,
}) {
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
          'commands': _commandInfos(table).toList(),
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
  final infos = _commandInfos(table).toList();
  final width = infos
      .map((c) => (c['name'] as String).length)
      .fold(0, (a, b) => a > b ? a : b);
  for (final c in infos) {
    out.writeln(
      '  ${(c['name'] as String).padRight(width + 2)}${c['summary']}',
    );
  }
  out.writeln('');
  out.writeln(
    '退出码：0 成功 / 1 内部错误 / 2 用法错误 / 3 未登录 / 4 认证或网络失败 / 5 缓存未命中 / 6 不可用 / 7 写入结果未知',
  );
}
