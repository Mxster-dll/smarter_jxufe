/// 账号与会话类命令：`status` / `accounts` / `login` / `logout`。
///
/// 这几条是**所有其它命令的前置**：CLI 没有登录页，登录态要么复用 GUI 写下的
/// （`app_data/` 里 `auth` / `imsAuth` / `account` 三个 box），要么在这里显式登录一次。
library;

import 'dart:io';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_local_datasource.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';

/// `sjxufe status` —— 一眼看清「现在能不能用」。
///
/// **不发任何网络请求**（`--probe` 才探活 CAS），因此它永远能跑：
/// agent 第一步就该跑它，用来判断要不要先 `login`。
class StatusCommand extends CliCommand {
  @override
  String get name => 'status';

  @override
  String get summary => '看本地登录态 / 账号 / 缓存（默认不联网）';

  @override
  String get usage =>
      'sjxufe status [--probe] [--json|--human]\n'
      '  --probe   顺便探一次 CAS（TGC 是否还有效），会联网';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final kernel = ctx.kernel;
    final accounts = await kernel.accounts();
    final current = await kernel.currentAccountRecord();
    final account = await kernel.resolveAccount(
      explicit: ctx.options.opt('account'),
    );

    Map<String, Object?> login = {
      'hasTgc': false,
      'trustDevice': false,
      'hasCachedCredentials': false,
      'tgcAlive': null,
    };
    Map<String, Object?> ims = {
      'hasSession': false,
      'phase': ImsSessionPhase.empty.name,
      'issuedAt': null,
    };

    if (account.isNotEmpty) {
      final auth = await kernel.authRepository(account: account);
      login = {
        'hasTgc': auth.hasTgc,
        'trustDevice': auth.isTrustDevice(account),
        'hasCachedCredentials': _hasCachedPassword(await kernel.box(authBoxName), account),
        'tgcAlive': null,
      };
      if (ctx.options.boolOf('probe') && !ctx.offline) {
        login['tgcAlive'] = await auth.isTgcAlive();
      }
      final session = await kernel.imsSession(account: account);
      final peeked = await session.peek();
      ims = {
        'hasSession': (peeked ?? '').isNotEmpty,
        'phase': session.phase.name,
        'issuedAt': session.issuedAt?.toIso8601String(),
      };
    }

    final data = <String, Object?>{
      'dataDir': kernel.dataDir,
      'account': account.isEmpty ? null : account,
      'currentAccount': current?.cardNumber,
      'accounts': [
        for (final a in accounts)
          {
            'cardNumber': a.cardNumber,
            'displayName': a.displayName,
            'isCurrent': a.cardNumber == current?.cardNumber,
          },
      ],
      'login': login,
      'ims': ims,
      'cache': await _cacheSummary(ctx, account),
      'ready': account.isNotEmpty && (login['hasTgc'] == true || ims['hasSession'] == true),
    };

    return CliCommandResult(
      data,
      meta: {'source': 'local', 'probed': ctx.options.boolOf('probe')},
      human: _human(data),
    );
  }

  static bool _hasCachedPassword(dynamic box, String account) {
    // AuthLocalDataSource 的键口径是唯一出处（`CACHEDPASS|<账号>`）。
    final v = box.get(AuthLocalDataSource.cachedPassKey(account));
    return v is String && v.isNotEmpty;
  }

  static Future<Map<String, Object?>> _cacheSummary(
    CliRunContext ctx,
    String account,
  ) async {
    final out = <String, Object?>{};
    try {
      final gradesBox = await ctx.kernel.accountBox('gradesCache', account: account);
      out['gradesTerms'] = gradesBox.keys.length;
    } catch (_) {
      out['gradesTerms'] = null;
    }
    try {
      final schedule = await ctx.kernel.box('scheduleCache');
      out['scheduleEntries'] = schedule.keys.length;
    } catch (_) {
      out['scheduleEntries'] = null;
    }
    return out;
  }

  static String? _human(Map<String, Object?> data) {
    final lines = <String>['数据目录：${data['dataDir']}'];
    final account = data['account'];
    lines.add(account == null ? '当前账号：未登录/未选中' : '当前账号：$account');
    final accounts = data['accounts'] as List;
    if (accounts.isNotEmpty) {
      lines.add('本地账号：${accounts.map((a) => (a as Map)['cardNumber']).join('、')}');
    }
    final login = data['login'] as Map;
    final ims = data['ims'] as Map;
    lines.add(
      '登录态：TGC=${login['hasTgc'] == true ? '有' : '无'}'
      ' / 教务会话=${ims['hasSession'] == true ? '有' : '无'}'
      '${login['tgcAlive'] == null ? '' : ' / TGC 有效=${login['tgcAlive']}'}',
    );
    lines.add('可直接使用：${data['ready'] == true ? '是' : '否（先 sjxufe login）'}');
    return lines.join('\n');
  }
}

/// `sjxufe accounts` —— 本地多账号列表 / 切换当前账号。
class AccountsCommand extends CliCommand {
  @override
  String get name => 'accounts';

  @override
  String get summary => '列出本地已保存的账号，或切换当前账号';

  @override
  String get usage =>
      'sjxufe accounts                 列出账号\n'
      'sjxufe accounts use <学号>       把「当前账号」切成它（写磁盘，GUI 也用同一处）';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final sub = ctx.options.rest.isEmpty ? 'list' : ctx.options.rest.first;
    final kernel = ctx.kernel;

    if (sub == 'use') {
      if (ctx.options.rest.length < 2) {
        throw CliUsageException('缺少学号：`sjxufe accounts use <学号>`');
      }
      final target = ctx.options.rest[1];
      await kernel.setCurrentAccount(target);
      return CliCommandResult(
        {'currentAccount': target},
        meta: {'source': 'local'},
        human: '当前账号已切到 $target',
      );
    }

    if (sub == 'rm') {
      if (ctx.options.rest.length < 2) {
        throw CliUsageException('缺少学号：`sjxufe accounts rm <学号>`');
      }
      final target = ctx.options.rest[1];
      final repo = await kernel.accountRepository();
      final result = await repo.deleteAccount(target);
      result.fold(
        (f) => throw CliException(CliErrorCode.internal, '删除账号失败：${f.message}'),
        (_) {},
      );
      return CliCommandResult(
        {'removed': target},
        meta: {'source': 'local'},
        human: '已从本地删除账号 $target',
      );
    }

    final accounts = await kernel.accounts();
    final current = await kernel.currentAccountRecord();
    return CliCommandResult(
      {
        'currentAccount': current?.cardNumber,
        'count': accounts.length,
        'accounts': [
          for (final a in accounts)
            {
              'cardNumber': a.cardNumber,
              'displayName': a.displayName,
              'isCurrent': a.cardNumber == current?.cardNumber,
            },
        ],
      },
      meta: {'source': 'local'},
      human: accounts.isEmpty
          ? '本地没有已保存的账号（先 `sjxufe login --user <学号>`）'
          : accounts
                .map(
                  (a) =>
                      '${a.cardNumber}${a.cardNumber == current?.cardNumber ? '（当前）' : ''}'
                      '${a.displayName.isEmpty ? '' : ' ${a.displayName}'}',
                )
                .join('\n'),
    );
  }
}

/// `sjxufe login` —— 用统一认证（CAS）显式登录一次。
///
/// ⚠ MFA：服务端要求二次验证时，CLI 无法弹窗。此时命令以 `auth_failed` 退出，
/// 并在 `error.details.mfaState` 里给出 state —— 用户在手机/浏览器上完成验证后，
/// 带上 `--mfa-state <state>` 重跑即可（state 在同一次 CAS 会话内有效）。
class LoginCommand extends CliCommand {
  @override
  String get name => 'login';

  @override
  String get summary => '用统一认证登录（写入与 GUI 共用的登录态）';

  @override
  String get usage =>
      'sjxufe login --user <学号> [--password <口令>] [--password-stdin]\n'
      '            [--mfa-state <state>] [--trust-device]\n'
      '  --password        口令（也可用环境变量 SJXUFE_PASSWORD）\n'
      '  --password-stdin  从 stdin 读一行口令（推荐：不落 shell 历史）\n'
      '  --mfa-state       需要 MFA 时，带上上一次返回的 state 重跑\n'
      '  --trust-device    在 CAS 侧登记「信任此设备」';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final user = (ctx.options.opt('user') ?? ctx.options.opt('account') ?? '')
        .trim();
    if (user.isEmpty) {
      throw CliUsageException('缺少账号：`sjxufe login --user <学号>`');
    }
    final password = await _readPassword(ctx);
    if (password.isEmpty) {
      throw CliUsageException(
        '缺少口令：用 `--password`、环境变量 `SJXUFE_PASSWORD` 或 `--password-stdin` 提供。',
      );
    }

    final auth = await ctx.kernel.authRepository(account: user);
    ctx.log('取 CAS 登录页…');
    final prepared = await auth.prepareLogin();
    prepared.fold(
      (f) => throw CliException(
        CliErrorCode.network,
        '取统一认证登录页失败：${f.message}',
        hint: '确认本机能访问 ssl.jxufe.edu.cn（校园网/VPN）。',
      ),
      (_) {},
    );

    ctx.log('检测 MFA…');
    final mfa = await auth.detectMfa(user, password);
    final mfaState = mfa.fold<String?>((f) {
      throw CliException(CliErrorCode.auth, 'MFA 检测失败：${f.message}');
    }, (r) {
      if (r.needMfa) return null;
      return r.mfaState;
    });

    // needMfa == true 时 detectMfa 返回 mfaState（见 MfaResult），需要用户完成验证。
    final needMfa = mfa.fold((_) => false, (r) => r.needMfa);
    final state = ctx.options.opt('mfa-state') ?? mfaState ?? '';
    if (needMfa && ctx.options.opt('mfa-state') == null) {
      final serverState = mfa.fold((_) => '', (r) => r.mfaState);
      throw CliException(
        CliErrorCode.auth,
        '这个账号需要二次验证（MFA），CLI 里没法弹窗。',
        hint:
            '在手机上完成验证后，带 `--mfa-state $serverState` 重跑同一条命令；'
            '或者直接在 GUI 里登录一次（登录态是同一份）。',
        details: {'mfaRequired': true, 'mfaState': serverState},
      );
    }

    ctx.log('提交登录…');
    final trust = ctx.options.boolOf('trust-device') ? 'true' : '';
    final result = await auth.login(user, password, state, trustAgent: trust);
    final failure = result.fold<Object?>((f) => f, (_) => null);
    if (failure != null) {
      throw CliException(
        CliErrorCode.auth,
        '登录失败：${(failure as dynamic).message ?? failure}',
        hint: '确认学号/口令；连续失败可能触发 CAS 风控，稍后再试。',
      );
    }

    // 落盘：凭据（TGC 过期后静默重登用）+ 账号记录 + 当前账号。
    auth.cacheCredentials(user, password);
    final repo = await ctx.kernel.accountRepository();
    await repo.saveAccount(Account(cardNumber: user, password: password));
    await ctx.kernel.setCurrentAccount(user);

    return CliCommandResult(
      {
        'loggedIn': true,
        'account': user,
        'hasTgc': auth.hasTgc,
        'trustDevice': auth.isTrustDevice(user),
      },
      meta: {'source': 'network'},
      human: '已登录：$user（TGC ${auth.hasTgc ? '已拿到' : '未拿到'}）',
    );
  }

  static Future<String> _readPassword(CliRunContext ctx) async {
    final direct = ctx.options.opt('password');
    if (direct != null && direct.isNotEmpty) return direct;
    final env = Platform.environment['SJXUFE_PASSWORD'];
    if (env != null && env.isNotEmpty) return env;
    if (ctx.options.boolOf('password-stdin')) {
      final line = stdin.readLineSync();
      return (line ?? '').trim();
    }
    return '';
  }
}

/// `sjxufe logout` —— 退出登录。
///
/// 两种粒度（默认只退会话，**不动 GUI 的账号记录**）：
/// - 默认：清掉该账号的教务会话（JSESSIONID）+ TGC（下次要重新登录）；
/// - `--purge`：连本地账号记录与缓存凭据一起删。
class LogoutCommand extends CliCommand {
  @override
  String get name => 'logout';

  @override
  String get summary => '退出登录（默认只清会话与 TGC）';

  @override
  String get usage =>
      'sjxufe logout [--purge] [--account <学号>]\n'
      '  --purge   连本地账号记录、缓存凭据一起删掉';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final session = await ctx.kernel.imsSession(account: account);
    await session.forget();

    final local = AuthLocalDataSource(await ctx.kernel.box(authBoxName));
    await local.deleteTgc(account);

    var purged = false;
    if (ctx.options.boolOf('purge')) {
      final repo = await ctx.kernel.accountRepository();
      await repo.deleteAccount(account);
      // 缓存凭据在 **auth** box（`CACHEDUSER|` / `CACHEDPASS|`），不在 account box。
      final box = await ctx.kernel.box(authBoxName);
      await box.delete(AuthLocalDataSource.cachedPassKey(account));
      await box.delete(AuthLocalDataSource.cachedUserKey(account));
      purged = true;
    }

    return CliCommandResult(
      {'loggedOut': true, 'account': account, 'purged': purged},
      meta: {'source': 'local'},
      human: '已退出：$account${purged ? '（账号记录已删除）' : ''}',
    );
  }
}
