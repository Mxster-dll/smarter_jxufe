/// CLI 子命令的公共契约（`CliCommand` / `CliCommandResult` / `CliRunContext`）。
///
/// 新增一个功能域的形状（见 `docs/agents/55-CLI入口与内核.md` 的「加一个命令」）：
/// 1. 在 `lib/kernel/app_kernel.dart` 里加该域的 repository getter（装配口径抄对应
///    provider）；
/// 2. 在 `lib/cli/commands/` 新建一个文件，`extends CliCommand`，把领域对象翻成
///    **稳定 JSON**；
/// 3. 在 `lib/cli/cli_app.dart` 的 `defaultCliCommands` 里登记。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show PathAccessException;

import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart'
    show AuthSessionProblem;
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';

/// 一次命令执行的上下文。
class CliRunContext {
  CliRunContext({
    required this.kernel,
    required this.options,
    required this.verbose,
    required this.diagnostics,
    this.commandRegistry = const [],
    this.readInputLine,
    this.readSecretLine,
    this.inputLines,
    this.inputIsTerminal = false,
    this.watchInterrupt,
    DateTime? now,
  }) : now = now ?? DateTime.now();

  /// 应用内核（GUI 用的是同一个类，见 `lib/kernel/app_kernel.dart`）。
  final AppKernel kernel;

  /// 本次调用的解析结果。
  final CliOptions options;

  /// `--verbose`：诊断写 stderr（**stdout 只留给 JSON**）。
  final bool verbose;

  final StringSink diagnostics;

  /// Explicit, non-interactive stdin; unavailable to embedded commands.
  final Future<String?> Function()? readInputLine;

  /// Host-supplied terminal reader that does not echo credentials.
  final Future<String?> Function()? readSecretLine;

  /// Lazy input for foreground sessions; embedded tools have no stdin.
  final Stream<String>? inputLines;
  final bool inputIsTerminal;

  /// Opt-in process interrupts for foreground commands with graceful shutdown.
  final Stream<void> Function()? watchInterrupt;

  /// Resolved command table for shared AI tool discovery; omitted by unit callers.
  final List<CliCommand> commandRegistry;

  /// 「现在」——可注入，便于测试固定时间。
  final DateTime now;

  /// `--cached`：只读本地缓存，**不许发任何网络请求**。
  bool get offline => options.boolOf('cached');

  bool _timedOut = false;
  bool get timedOut => _timedOut;
  Completer<void>? _timeoutSignal;
  CliException? _remoteWriteTimeout;
  CliCommandResult? _confirmedWriteTimeoutResult;

  Future<void> get whenTimedOut => _timedOut
      ? Future<void>.value()
      : (_timeoutSignal ??= Completer<void>()).future;

  /// Call immediately before a remote write that must not be blindly retried.
  /// Future.timeout does not cancel an in-progress asynchronous command.
  void beginRemoteWrite(CliException uncertainOutcome) {
    ensureActive();
    _confirmedWriteTimeoutResult = null;
    _remoteWriteTimeout = uncertainOutcome;
  }

  /// The remote receipt and any durable local checkpoint have been recorded.
  /// Preserve [timeoutResult] if only a follow-up read runs out of time.
  void endRemoteWrite({CliCommandResult? timeoutResult}) {
    _remoteWriteTimeout = null;
    _confirmedWriteTimeoutResult = timeoutResult;
  }

  /// Check again after asynchronous preparation, immediately before a write.
  void ensureActive() {
    if (_timedOut) throw TimeoutException('Command already timed out');
  }

  String? _account;

  /// 本次命令使用的账号（学号）。
  ///
  /// 解析顺序见 [AppKernel.resolveAccount]；解析不到就抛 [CliErrorCode.notLoggedIn]
  /// —— 这是 CLI 与 GUI 最大的体感差别：GUI 会弹登录页，CLI 只能报错让人去登录。
  Future<String> ensureAccount() async {
    final cached = _account;
    if (cached != null) return cached;
    final account = await kernel.resolveAccount(explicit: options.opt('account'));
    if (account.isEmpty) {
      throw CliException(
        CliErrorCode.notLoggedIn,
        '还没有登录/选中账号（本地没有可用的登录态）。',
        hint: '先 `sjxufe login --user <学号>`；已有登录态时也可用 `sjxufe status` 看看本地有哪些账号。',
      );
    }
    _account = account;
    return account;
  }

  /// 诊断日志（只在 `--verbose` 时输出，走 stderr）。
  void log(String message) {
    if (!verbose) return;
    diagnostics.writeln('[sjxufe] $message');
  }
}

/// 一条命令的产物。
class CliCommandResult {
  CliCommandResult(this.data, {this.meta = const {}, this.human});

  /// **进 `envelope.data` 的内容**（稳定形状，agent 依赖它）。
  final Map<String, Object?> data;

  /// 附加到 `envelope.meta` 的少量上下文（source / term / fetchedAt 之类）。
  final Map<String, Object?> meta;

  /// `--human` 时打印的文本；为 null 则退回 JSON。
  final String? human;
}

/// Opt in to readOnly only when the command honors the no-network mode.
enum CliCachedMode { readOnly, unavailable, writes }

/// 子命令。
abstract class CliCommand {
  /// 命令名（`sjxufe <name>`）。
  String get name;

  /// 一句话说明（进 `--help` 与 `help --json`）。
  String get summary;

  /// 用法行（`--help` 里逐字显示）。
  String get usage;

  /// 是否需要登录态（false 的命令在未登录时也能跑：`status` / `accounts` / `login`）。
  bool get needsLogin => true;

  CliCachedMode get cachedMode => CliCachedMode.unavailable;

  /// Allow a command with subcommands to expose offline support selectively.
  /// Simple commands can keep overriding [cachedMode].
  CliCachedMode cachedModeFor(CliOptions options) => cachedMode;

  /// Validate arguments without accessing the kernel or performing I/O.
  /// Called by the dispatcher before opening the kernel and may also be reused by
  /// embedded command execution paths.
  void validateOptions(CliOptions options) {}

  /// If present, this read-only command may be exposed to the built-in assistant.
  CliAiToolDescriptor? get aiToolDescriptor => null;

  /// Multiple assistant functions may be backed by distinct views of one command.
  List<CliAiToolDescriptor> get aiToolDescriptors {
    final descriptor = aiToolDescriptor;
    return descriptor == null ? const [] : [descriptor];
  }

  /// 执行并返回结果。失败请抛 [CliException]（**不要自己 `exit()`**）。
  Future<CliCommandResult> run(CliRunContext ctx);
}

typedef CliAiToolInvocation = ({
  List<String> positionals,
  Map<String, String> flags,
});
typedef CliAiToolAsyncInvocation = Future<CliAiToolInvocation> Function(
  CliRunContext context,
  Map<String, dynamic> arguments,
);

/// 返回 null 时沿用调度器的脱敏输出（包括预取专用白名单）。
typedef CliAiToolProjection = AiToolResult? Function(
  CliCommandResult result,
  Map<String, dynamic> arguments,
  DateTime now,
);

/// 将已经脱敏的投影编码为 JSON，遵守工具返回长度限制。
AiToolResult cliAiJsonResult(Map<String, Object?> data) {
  final content = const JsonEncoder.withIndent('  ').convert(data);
  if (content.length <= 20000) return AiToolResult.ok(content);
  return AiToolResult.ok('${content.substring(0, 20000)}\n…（结果已截断；请增加筛选条件后再查）');
}

/// 只投影列出的 JSON 标量，嵌套记录必须单独选字段。
Map<String, Object?> cliAiScalarFields(Object? row, List<String> keys) => {
  if (row is Map)
    for (final key in keys)
      if (row.containsKey(key) && (row[key] == null || row[key] is String ||
          row[key] is num || row[key] is bool)) key: row[key],
};

class CliAiToolDescriptor {
  const CliAiToolDescriptor({
    required this.spec,
    this.invocation,
    this.resolveInvocation,
    this.requiresAccount = true,
    this.cachedByDefault = false,
    this.projectResult,
  });

  final AiToolSpec spec;
  final CliAiToolInvocation Function(Map<String, dynamic> arguments)? invocation;
  final CliAiToolAsyncInvocation? resolveInvocation;
  final bool requiresAccount;
  final bool cachedByDefault;
  final CliAiToolProjection? projectResult;
}

CliAiToolInvocation emptyCliAiToolInvocation(Map<String, dynamic> arguments) =>
    (positionals: const [], flags: const {});

/// The single execution gate shared by top-level dispatch and embedded AI tools.
Future<CliCommandResult> executeCliCommand(
  CliCommand command,
  CliRunContext context, {
  Duration? timeout,
}) async {
  if (context.offline) {
    switch (command.cachedModeFor(context.options)) {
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
  final limit = timeout ??
      Duration(seconds: context.options.intOpt('timeout') ?? 90);
  try {
    return await command.run(context).timeout(limit, onTimeout: () {
      context._timedOut = true;
      context._timeoutSignal?.complete();
      final confirmed = context._confirmedWriteTimeoutResult;
      if (confirmed != null) return confirmed;
      throw TimeoutException('Command timed out', limit);
    });
  } on TimeoutException {
    final uncertainOutcome = context._remoteWriteTimeout;
    if (uncertainOutcome != null) throw uncertainOutcome;
    throw CliException(
      CliErrorCode.network,
      '命令超时（${limit.inSeconds}s）。',
      hint: '网络慢时可加 --timeout 增加时限；离线读取请加 --cached。',
    );
  }
}

CliException classifyCliError(Object error, {bool verbose = false}) {
  if (error is CliException) return error;
  if (error is PathAccessException) {
    return CliException(
      CliErrorCode.unavailable,
      '没有权限访问本地文件或目录。',
      hint: '请检查文件和数据目录的访问权限。',
    );
  }
  if (error is KernelDataUnavailableError) {
    return CliException(CliErrorCode.unavailable, error.message);
  }
  if (error is LocalDataBusyException) {
    return CliException(
      CliErrorCode.unavailable,
      error.message,
      hint: '先退出 GUI，或使用独立的 --data-dir 再执行。',
    );
  }
  if (error is KernelNetworkError) {
    return CliException(CliErrorCode.network, error.message,
        hint: '检查网络连接后重试。');
  }
  if (error is PublicQueryLocationDirectoryException) {
    return CliException(CliErrorCode.network, error.message,
        hint: '检查网络连接后重试。');
  }
  if (error is KernelChallengeError) {
    return CliException(CliErrorCode.network, error.message);
  }
  if (error is ChaoxingChallengedException) {
    return CliException(CliErrorCode.network, '学习通暂时限制访问，请等待冷却后再试。');
  }
  if (error case KernelAuthError(:final message, sessionProblem: final AuthSessionProblem? problem) ||
      ChaoxingCasSessionException(:final message, sessionProblem: final AuthSessionProblem? problem)) {
    if (problem != null) {
      final (reason, hint) = switch (problem) {
        AuthSessionProblem.missingSession => (
          'missing_session',
          '已有保存口令时，用 `sjxufe login --saved --user <学号>`；否则用 `--password-stdin` 登录。',
        ),
        AuthSessionProblem.missingCredentials => (
          'missing_credentials',
          '用 `sjxufe login --user <学号> --password-stdin` 重新登录。',
        ),
        AuthSessionProblem.mfaRequired => (
          'mfa_required',
          '在 App 完成二次验证，或用 '
              '`sjxufe login --user <学号> --password-stdin --mfa sms` 重新登录。',
        ),
        AuthSessionProblem.renewedSessionRejected => (
          'renewed_session_rejected',
          '重新登录后仍出现此错误时，请检查门户或稍后再试。',
        ),
      };
      return CliException(CliErrorCode.auth, message,
          hint: hint, details: {'reason': reason});
    }
    return CliException(CliErrorCode.auth, message,
        hint: '登录态已失效：跑一次 `sjxufe login --user <学号>`。');
  }
  final text = '$error';
  const authMarkers = [
    'KernelAuthError', '凭证已失效', '重新登录', 'TGC', 'MFA', '未经授权',
  ];
  if (authMarkers.any(text.contains)) {
    return CliException(CliErrorCode.auth, text,
        hint: '登录态已失效：跑一次 `sjxufe login --user <学号>`。');
  }
  const networkMarkers = [
    'SocketException', 'DioException', 'Connection', 'timed out', '超时',
    'HandshakeException',
  ];
  if (networkMarkers.any(text.contains)) {
    return CliException(CliErrorCode.network, text,
        hint: '网络请求失败：检查网络或使用 --cached。');
  }
  return CliException(CliErrorCode.internal, '内部错误：$text',
      hint: verbose ? null : '加 --verbose 查看本机诊断。');
}
