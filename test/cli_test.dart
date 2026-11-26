/// CLI 入口的守卫测试（2026-11-04 · CLI 第一批）。
///
/// 只跑**离线**路径：不碰教务、不需要登录态。覆盖三件事：
/// 1. 输出契约（JSON 信封的键、退出码）；
/// 2. 参数解析（`--k v` / `--k=v` / `--` / 子命令）；
/// 3. 未登录 / 未知命令 / 用法错误各自退出码不同（agent 靠它分流）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 抓输出的小工具。
class _Buf implements StringSink {
  final _sb = StringBuffer();
  @override
  void write(Object? obj) => _sb.write(obj);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _sb.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _sb.writeCharCode(charCode);
  @override
  void writeln([Object? obj = '']) => _sb.writeln(obj);
  @override
  String toString() => _sb.toString();
}

void main() {
  late Directory tmp;
  KernelOpener opener() => ({String? dataDir, String? account}) =>
      AppKernel.open(dataDir: dataDir ?? tmp.path, account: account);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('sjxufe_cli_test');
  });

  tearDown(() async {
    try {
      await AppKernel.current?.close();
    } catch (_) {}
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<({int code, String out, String err})> run(
    List<String> argv, {
    bool stdoutIsTerminal = false,
  }) async {
    final out = _Buf();
    final err = _Buf();
    final code = await runCli(
      argv,
      out: out,
      err: err,
      openKernel: opener(),
      now: DateTime(2026, 11, 4, 10, 0),
      stdoutIsTerminal: stdoutIsTerminal,
    );
    return (code: code, out: out.toString(), err: err.toString());
  }

  /// 在临时数据目录里「造一个已保存的账号」（不登录、不联网）。
  ///
  /// 用来测「登录了但缺某块本地数据」这类分支：`--cached` 该报 cache_miss、
  /// 电费该报「没绑定」、培养方案该报「没学籍」。
  Future<void> seedAccount({
    String cardNumber = '2202500001',
    String password = 'Test123456',
  }) async {
    final kernel = await AppKernel.open(dataDir: tmp.path);
    final repo = await kernel.accountRepository();
    await repo.saveAccount(
      Account(cardNumber: cardNumber, password: password),
    );
    await kernel.setCurrentAccount(cardNumber);
  }

  test('help --json 列出全部命令与版本', () async {
    final r = await run(['help', '--json']);
    expect(r.code, 0);
    expect(r.out, contains('"ok": true'));
    expect(r.out, contains('"command": "help"'));
    expect(r.out, contains('"version": "$kCliVersion"'));
    for (final name in [
      'status',
      'accounts',
      'login',
      'logout',
      'grades',
      'weighted',
      'schedule',
      'today',
      'student',
      'terms',
      'timetable',
      'free-classroom',
      'electricity',
      'curriculum',
      'rules',
      'calendar',
      'ehall',
    ]) {
      expect(r.out, contains('"name": "$name"'), reason: 'help 里应列出 $name');
    }
  });

  test('无参数：非终端（agent）默认 JSON 帮助', () async {
    final r = await run([]);
    expect(r.code, 0);
    expect(r.out, contains('"globalOptions"'));
  });

  test('无参数：终端里默认人读帮助', () async {
    final r = await run([], stdoutIsTerminal: true);
    expect(r.code, 0);
    expect(r.out, contains('用法：sjxufe <命令>'));
    expect(r.out, contains('退出码：0 成功'));
  });

  test('version 命令', () async {
    final r = await run(['version']);
    expect(r.code, 0);
    expect(r.out, contains('"cli": "$kCliVersion"'));
  });

  test('未知命令 → usage + 退出码 2', () async {
    final r = await run(['不存在的命令']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('"code": "usage"'));
    expect(r.out, contains('"ok": false'));
  });

  test('未登录时 grades → not_logged_in + 退出码 3', () async {
    final r = await run(['grades']);
    expect(r.code, CliErrorCode.notLoggedIn.exitCode);
    expect(r.out, contains('"code": "not_logged_in"'));
  });

  group('ehall request', () {
    test('帮助列出参数', () async {
      final r = await run(['ehall', 'request', '--help']);
      expect(r.code, 0);
      expect(r.out, contains('--max-body-bytes'));
    });

    test('用法错误先于账号检查', () async {
      for (final args in <List<String>>[
        [],
        ['request', 'https://example.com/'],
        ['request', 'https://ssl.jxufe.edu.cn/cas/login'],
        ['request', '--url'],
        ['request', 'http://ehall.jxufe.edu.cn/', '--url=http://ehall.jxufe.edu.cn/'],
        ['request', '--max-body-bytes'],
        ['request', '--max-body-bytes=-1'],
      ]) {
        final r = await run(['ehall', ...args]);
        expect(r.code, CliErrorCode.usage.exitCode, reason: '$args');
      }
    });

    test('默认 URL 需要已登录账号', () async {
      final r = await run(['ehall', 'request']);
      expect(r.code, CliErrorCode.notLoggedIn.exitCode);
    });

    test('--cached 不触发登录或网络请求', () async {
      final r = await run(['ehall', 'request', '--cached']);
      expect(r.code, CliErrorCode.cacheMiss.exitCode);
    });

    test('账号存在但没有统一认证会话时返回安全的认证错误', () async {
      await seedAccount();
      final r = await run(['ehall', 'request', '--verbose']);
      expect(r.code, CliErrorCode.auth.exitCode);
      expect(r.out, contains('"code": "auth_failed"'));
      expect(r.err, isEmpty);
    });
  });

  test('登录后但没有课表缓存：today --cached → cache_miss（退出码 5）', () async {
    await seedAccount();
    final r = await run(['today', '--cached']);
    expect(r.code, CliErrorCode.cacheMiss.exitCode);
    expect(r.out, contains('"code": "cache_miss"'));
  });

  test('登录后但没有电费房间绑定：electricity → unavailable（退出码 6）', () async {
    await seedAccount();
    final r = await run(['electricity']);
    expect(r.code, CliErrorCode.unavailable.exitCode);
    expect(r.out, contains('"code": "unavailable"'));
    expect(r.out, contains('绑定'));
  });

  test('登录后但没有学籍缓存：curriculum → unavailable（退出码 6）', () async {
    await seedAccount();
    final r = await run(['curriculum']);
    expect(r.code, CliErrorCode.unavailable.exitCode);
    expect(r.out, contains('学籍'));
  });

  test('空数据目录的 status：能跑、ready=false、不发网络', () async {
    final r = await run(['status']);
    expect(r.code, 0);
    expect(r.out, contains('"dataDir"'));
    expect(r.out, contains('"ready": false'));
    expect(r.out, contains('"accounts": []'));
  });

  test('accounts 在空数据目录下是空列表', () async {
    final r = await run(['accounts']);
    expect(r.code, 0);
    expect(r.out, contains('"count": 0'));
  });

  test('login 缺 --user → usage', () async {
    final r = await run(['login']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('--user'));
  });

  test('login 有账号没口令 → usage（提示三种给口令的方式）', () async {
    final r = await run(['login', '--user', '2202500001']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('SJXUFE_PASSWORD'));
  });

  test('rules：校规库随包资产（完全离线，不需要登录）', () async {
    final r = await run(['rules', 'list']);
    expect(r.code, 0);
    expect(r.out, contains('"docs"'));
    expect(r.out, contains('"source": "assets"'));
  });

  test('rules search 缺关键词 → usage', () async {
    final r = await run(['rules', 'search']);
    expect(r.code, CliErrorCode.usage.exitCode);
    expect(r.out, contains('关键词'));
  });

  test('calendar --no-fetch 只用内置快照（离线可跑）', () async {
    final r = await run(['calendar', '--no-fetch']);
    expect(r.code, 0);
    expect(r.out, contains('"currentTerm"'));
    expect(r.out, contains('"teachingWeek"'));
    expect(r.out, contains('"source": "snapshot"'));
    // 2026-11-04 落在 261 学期第 9 教学周（与 GUI 同一套推算）。
    expect(r.out, contains('"week": 9'));
  });

  test('--human 走人读排版而不是 JSON', () async {
    final r = await run(['calendar', '--no-fetch', '--human']);
    expect(r.code, 0);
    expect(r.out, contains('当下学期：'));
    expect(r.out, isNot(contains('"ok": true')));
  });

  test('命令级 --help 只打该命令的用法', () async {
    final r = await run(['grades', '--help']);
    expect(r.code, 0);
    expect(r.out, contains('"usage"'));
    expect(r.out, contains('sjxufe grades'));
  });

  test('每个错误码都有稳定的退出码且互不相同（agent 靠它分流）', () {
    final codes = {
      for (final c in CliErrorCode.values) c.wire: c.exitCode,
    };
    expect(codes['usage'], 2);
    expect(codes['not_logged_in'], 3);
    expect(codes['auth_failed'], 4);
    expect(codes['network_failed'], 4);
    expect(codes['cache_miss'], 5);
    expect(codes['unavailable'], 6);
    expect(codes['internal'], 1);
  });

  group('参数解析', () {
    test('--k v / --k=v / 布尔 / 位置参数', () {
      final o = parseCliArgs(['grades', '--term', 'all', '--cached', '--x=1']);
      expect(o.command, 'grades');
      expect(o.opt('term'), 'all');
      expect(o.boolOf('cached'), isTrue);
      expect(o.opt('x'), '1');
    });

    test('-- 之后全当位置参数', () {
      final o = parseCliArgs(['timetable', '--', '--class', 'X1']);
      expect(o.command, 'timetable');
      expect(o.rest, ['--class', 'X1']);
      expect(o.flags, isEmpty);
    });

    test('紧随选项的下一个 token 若以 - 开头则不当值', () {
      final o = parseCliArgs(['--cached', '--json']);
      expect(o.boolOf('cached'), isTrue);
      expect(o.boolOf('json'), isTrue);
      expect(o.positionals, isEmpty);
    });
  });

  group('错误分类（数据层异常 → agent 能用的错误码）', () {
    test('登录态失效 → auth_failed', () {
      final e = classifyCliError(StateError('凭证已失效，请重新登录！'));
      expect(e.code, CliErrorCode.auth);
      expect(e.hint, contains('sjxufe login'));
    });

    test('KernelAuthError → auth_failed', () {
      final e = classifyCliError(KernelAuthError('取教务回跳地址失败：TGC 过期'));
      expect(e.code, CliErrorCode.auth);
    });

    test('网络异常 → network_failed', () {
      final e = classifyCliError(StateError('DioException: connection timeout'));
      expect(e.code, CliErrorCode.network);
    });

    test('其余 → internal，且提示 --verbose', () {
      final e = classifyCliError(StateError('随便什么'));
      expect(e.code, CliErrorCode.internal);
      expect(e.hint, contains('--verbose'));
    });
  });
}
