/// CLI 的错误码与「给 agent 的错误信封」。
///
/// 设计目标（用户口径：**agent 优先**）：agent 不看 stderr 的故事，只看两样东西
/// —— `exit code` 与 `error.code`。因此这里的码表是**稳定契约**，改动要么加值、
/// 要么记进 `docs/agents/55-CLI入口与内核.md` 的变更表，不许悄悄改语义。
library;

import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// 稳定的错误码（出现在 JSON 信封的 `error.code`）。
enum CliErrorCode {
  /// 参数/用法错误（退出码 2）。
  usage('usage', 2),

  /// 没有登录态 / 没有选中账号（退出码 3）。
  notLoggedIn('not_logged_in', 3),

  /// 统一认证（CAS）失败：密码错、需要 MFA 等（退出码 4）。
  auth('auth_failed', 4),

  /// 网络/远端错误：超时、教务 502、解析失败等（退出码 4）。
  network('network_failed', 4),

  /// `--cached` 下本地没有可用数据（退出码 5）。
  cacheMiss('cache_miss', 5),

  /// 功能暂未实现/该数据源在本机不可用（退出码 6）。
  unavailable('unavailable', 6),

  /// 远端写请求可能已生效，必须核对而非重试（退出码 7）。
  outcomeUnknown('outcome_unknown', 7),

  /// A foreground operation was stopped by the caller (exit 130).
  cancelled('cancelled', 130),

  /// 其他内部错误（退出码 1）。
  internal('internal', 1);

  const CliErrorCode(this.wire, this.exitCode);

  /// JSON 里的字符串值。
  final String wire;

  /// 进程退出码。
  final int exitCode;
}

/// 一条可预期、应被翻译成 JSON 信封的失败。
///
/// ⚠ 必须 `extends AppException`（守卫 `test/core_conventions_test.dart` 盯着
/// 「全仓只有 core 基类允许 implements Exception」+「每个 `*Exception` 的根都是
/// AppException」）——它是**抛出侧**的类型，界面/CLI 都靠它拿干净的 message。
class CliException extends AppException {
  CliException(this.code, super.message, {this.hint, this.details});

  final CliErrorCode code;

  /// 给 agent/人的「下一步怎么办」（可选）。
  final String? hint;

  /// 可安全公开的结构化信息，原样进 error.details；禁止放入凭据或挑战状态。
  final Map<String, Object?>? details;

  /// 日志里带上错误码（面向人的文案仍走 [message] / `friendlyErrorText`）。
  @override
  String toString() => '${code.wire}: $message';
}

/// 参数/用法错误（退出码 2）的简写 —— 子命令里最常用的一条。
class CliUsageException extends CliException {
  CliUsageException(String message, {String? hint})
    : super(CliErrorCode.usage, message, hint: hint);
}
