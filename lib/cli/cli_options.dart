/// CLI 参数解析（**手写**，不引 `args` 依赖）。
///
/// 为什么不引 `args`：本仓有「`pubspec.yaml` 只保留真被 import 的包」的守卫
/// （`test/repo_hygiene_test.dart`），而 CLI 的语法就这么几种（子命令 + 双横线选项），
/// 手写 40 行比多背一个依赖划算。
///
/// 支持的写法（与常见 Unix CLI 一致）：
/// - `--key=value` / `--key value` / `--key`（布尔，值为 `'true'`）
/// - `-h` / `-v` 这类单字母短选项
/// - 位置参数（子命令名与子命令自己的参数）
/// - **全局选项可以出现在任何位置**（`sjxufe grades --json` 与 `sjxufe --json grades` 等价）
library;

import 'package:smarter_jxufe/cli/cli_error.dart';

DateTime? parseCliCalendarDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final date = DateTime.tryParse(value);
  if (date == null || date.year == 0 || !date.toIso8601String().startsWith('${value}T')) {
    return null;
  }
  return date;
}

/// 解析后的一次调用。
class CliOptions {
  CliOptions({required this.flags, required this.positionals});

  /// 选项名（**不带**前导横线）→ 值。布尔选项的值是 `'true'`。
  final Map<String, String> flags;

  /// 位置参数（第一个通常是子命令名）。
  final List<String> positionals;

  bool has(String name) => flags.containsKey(name);

  String? opt(String name) {
    final v = flags[name];
    if (v == null || v == 'true') return null;
    return v;
  }

  String optOr(String name, String fallback) => opt(name) ?? fallback;

  bool boolOf(String name) => flags[name] == 'true' ||
      (name == 'cached' && flags['no-refresh'] == 'true');

  int? intOpt(String name) => int.tryParse(opt(name) ?? '');

  DateTime? calendarDateOpt(String name) {
    if (!has(name)) return null;
    final date = parseCliCalendarDate(opt(name)?.trim() ?? '');
    if (date == null) throw CliUsageException('--$name 必须是有效的 YYYY-MM-DD。');
    return date;
  }

  double? doubleOpt(String name) => double.tryParse(opt(name) ?? '');

  /// 子命令名（第一个位置参数），没有则返回 null。
  String? get command => positionals.isEmpty ? null : positionals.first;

  /// 子命令之后的参数。
  List<String> get rest => positionals.length <= 1
      ? const []
      : positionals.sublist(1);

  @override
  String toString() => 'CliOptions(flags: $flags, positionals: $positionals)';
}

const _booleanFlags = {
  'if-changed',
  'preview',
  'with-editor',
  'account-defaults', 'all', 'cached', 'clear-final-score', 'confirm-disclosure', 'continue', 'favorites', 'force', 'from-cache', 'full', 'guest', 'h', 'help', 'hot', 'human', 'json',
  'live', 'live-degradations', 'live-reasoning', 'live-tools', 'no-effects', 'no-fetch', 'no-refresh', 'only-failed', 'password-stdin',
  'prefer-cache', 'probe', 'purge', 'recharge-room', 'record', 'records', 'refresh', 'refresh-curriculum', 'refresh-tice', 'refresh-volunteer', 'stdin', 'team-total', 'titles-only', 'trust-device', 'verbose',
  'template', 'use-defaults', 'values-stdin', 'version', 'with-credit-targets', 'with-data-center', 'with-terms', 'with-practice', 'show-password', 'show-sensitive',
  'interactive', 'push-preview', 'reconcile-filters', 'saved', 'with-awards', 'with-credit-gap', 'with-drop-status', 'with-fallback-context', 'with-room-reading', 'with-reports', 'with-student-context',
  'apply-preset', 'open', 'profile-cards', 'qr-inline', 'with-approvals', 'with-wechat-link',
  'confirm-other-recipient', 'use-cached-network-account', 'verify-network-account',
};

// These switches influence a confirmed remote write; a bare flag is not consent.
const _explicitValueFlags = {
  'buy-book', 'retake', 'recommend-selection', 'allow-time-conflict', 'answer', 'own-network-account',
};

/// 把 `argv` 解析成 [CliOptions]。
///
/// 规则细节：
/// - `--` 之后的全部 token 都当位置参数（值里带 `-` 时用得上）；
/// - 已知布尔选项不吞后面的命令名或位置参数，显式值用 `--key=value`；
/// - 其他选项可用下一个非 `-` 开头的 token 作为值；
/// - 不认识的选项**不报错**（各子命令自己校验），未知选项统一进 [CliOptions.flags]。
CliOptions parseCliArgs(List<String> argv) {
  final flags = <String, String>{};
  final positionals = <String>[];
  var onlyPositionals = false;

  for (var i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (onlyPositionals) {
      positionals.add(token);
      continue;
    }
    if (token == '--') {
      onlyPositionals = true;
      continue;
    }
    if (token.startsWith('--')) {
      final body = token.substring(2);
      if (body.isEmpty) continue;
      final eq = body.indexOf('=');
      if (eq >= 0) {
        flags[body.substring(0, eq)] = body.substring(eq + 1);
        continue;
      }
      if (_booleanFlags.contains(body)) {
        flags[body] = 'true';
        continue;
      }
      final next = i + 1 < argv.length ? argv[i + 1] : null;
      if (next != null && !next.startsWith('-') && next.isNotEmpty) {
        flags[body] = next;
        i++;
      } else {
        flags[body] = _explicitValueFlags.contains(body) ? '' : 'true';
      }
      continue;
    }
    if (token.startsWith('-') && token.length > 1 && token != '-') {
      // 短选项：`-h` 只支持单个字符（不支持 `-abc` 合并）
      final body = token.substring(1);
      if (_booleanFlags.contains(body)) {
        flags[body] = 'true';
        continue;
      }
      if (body.length == 1) {
        final next = i + 1 < argv.length ? argv[i + 1] : null;
        if (next != null && !next.startsWith('-') && next.isNotEmpty) {
          flags[body] = next;
          i++;
        } else {
          flags[body] = 'true';
        }
      } else {
        flags[body] = 'true';
      }
      continue;
    }
    positionals.add(token);
  }

  return CliOptions(flags: flags, positionals: positionals);
}
