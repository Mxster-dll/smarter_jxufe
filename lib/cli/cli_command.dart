/// CLI 子命令的公共契约（`CliCommand` / `CliCommandResult` / `CliRunContext`）。
///
/// 新增一个功能域的形状（见 `docs/agents/55-CLI入口与内核.md` 的「加一个命令」）：
/// 1. 在 `lib/kernel/app_kernel.dart` 里加该域的 repository getter（装配口径抄对应
///    provider）；
/// 2. 在 `lib/cli/commands/` 新建一个文件，`extends CliCommand`，把领域对象翻成
///    **稳定 JSON**；
/// 3. 在 `lib/cli/cli_app.dart` 的 `defaultCliCommands` 里登记。
library;

import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 一次命令执行的上下文。
class CliRunContext {
  CliRunContext({
    required this.kernel,
    required this.options,
    required this.verbose,
    DateTime? now,
  }) : now = now ?? DateTime.now();

  /// 应用内核（GUI 用的是同一个类，见 `lib/kernel/app_kernel.dart`）。
  final AppKernel kernel;

  /// 本次调用的解析结果。
  final CliOptions options;

  /// `--verbose`：诊断写 stderr（**stdout 只留给 JSON**）。
  final bool verbose;

  /// 「现在」——可注入，便于测试固定时间。
  final DateTime now;

  /// `--cached`：只读本地缓存，**不许发任何网络请求**。
  bool get offline => options.boolOf('cached');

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
    // ignore: avoid_print
    print('[sjxufe] $message');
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

  /// 执行并返回结果。失败请抛 [CliException]（**不要自己 `exit()`**）。
  Future<CliCommandResult> run(CliRunContext ctx);
}
