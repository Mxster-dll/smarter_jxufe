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

  bool boolOf(String name) => flags[name] == 'true';

  int? intOpt(String name) => int.tryParse(opt(name) ?? '');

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

/// 把 `argv` 解析成 [CliOptions]。
///
/// 规则细节：
/// - `--` 之后的全部 token 都当位置参数（值里带 `-` 时用得上）；
/// - 紧随 `--key` 的下一个 token **只有当它不以 `-` 开头时**才算它的值
///   （否则 `--cached true` 会被误读成 `cached=true` 而 `true` 消失）；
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
      final next = i + 1 < argv.length ? argv[i + 1] : null;
      if (next != null && !next.startsWith('-') && next.isNotEmpty) {
        flags[body] = next;
        i++;
      } else {
        flags[body] = 'true';
      }
      continue;
    }
    if (token.startsWith('-') && token.length > 1 && token != '-') {
      // 短选项：`-h` 只支持单个字符（不支持 `-abc` 合并）
      final body = token.substring(1);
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
