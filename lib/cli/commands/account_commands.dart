/// 账号与会话类命令：`status` / `accounts` / `login` / `logout`。
///
/// 这几条是**所有其它命令的前置**：CLI 没有登录页，登录态要么复用 GUI 写下的
/// （`app_data/` 里 `auth` / `imsAuth` / `account` 三个 box），要么在这里显式登录一次。
library;

import 'dart:async';
import 'dart:io' show File, FileSystemEntity, FileSystemEntityType, FileSystemException, Platform;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/qr_login/data/datasources/mfa_login_remote_datasource.dart';
import 'package:smarter_jxufe/features/qr_login/domain/entities/qr_code_status.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// `sjxufe status` —— 一眼看清「现在能不能用」。
///
/// **不发任何网络请求**（`--probe` 才探活 CAS），因此它永远能跑：
/// agent 第一步就该跑它，用来判断要不要先 `login`。
class StatusCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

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
        'hasCachedCredentials': await kernel.hasCachedCredentials(account),
        'tgcAlive': null,
      };
      if (ctx.options.boolOf('probe') && !ctx.offline) {
        login['tgcAlive'] = await auth.isTgcAlive();
      }
      final session = await kernel.imsSession(account: account);
      final local = await session.localStatus();
      ims = {
        'hasSession': local.hasSession,
        'phase': local.phase.name,
        'issuedAt': local.issuedAt?.toIso8601String(),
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
      meta: {'source': 'local', 'probed': account.isNotEmpty && !ctx.offline && ctx.options.boolOf('probe')},
      human: _human(data),
    );
  }

  static Future<Map<String, Object?>> _cacheSummary(
    CliRunContext ctx,
    String account,
  ) async {
    final out = <String, Object?>{};
    try {
      final gradesBox = await ctx.kernel.accountBox(gradesCacheBoxName, account: account);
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
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'accounts';

  @override
  String get summary => '列出、切换本地账号，或从教务同步显示名';

  @override
  String get usage =>
      'sjxufe accounts                 列出账号\n'
      'sjxufe accounts use <学号>       只改本地当前账号，不验证会话\n'
      'sjxufe accounts sync-name [--account <学号>]  从本人教务学籍同步显示名，不切换账号\n'
      '需要验证会话后再切换，请用 sjxufe login --saved --user <学号>';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final sub = ctx.options.rest.isEmpty ? 'list' : ctx.options.rest.first;
    final kernel = ctx.kernel;

    if (sub == 'sync-name') {
      if (ctx.offline || ctx.options.rest.length != 1) {
        throw CliUsageException('用法：sjxufe accounts sync-name [--account <学号>]（需要联网）');
      }
      final target = await ctx.ensureAccount();
      final status = await kernel.syncAccountDisplayName(
        target,
        shouldApply: () => !ctx.timedOut,
      );
      ctx.ensureActive();
      return switch (status) {
        AccountNameSyncResult.updated => CliCommandResult(
          {'updated': true, 'account': target},
          meta: {'source': 'network'},
          human: '已同步账号显示名。',
        ),
        AccountNameSyncResult.accountNotFound => throw CliException(
          CliErrorCode.notLoggedIn, '指定账号未保存在本机。',
        ),
        AccountNameSyncResult.unavailable => throw CliException(
          CliErrorCode.unavailable, '未取得可核实的本人姓名，未更改显示名。',
        ),
        AccountNameSyncResult.fetchFailed => throw CliException(
          CliErrorCode.network, '未能读取教务学籍，未更改显示名。',
        ),
        AccountNameSyncResult.saveFailed => throw CliException(
          CliErrorCode.internal, '未能保存账号显示名。',
        ),
        AccountNameSyncResult.cancelled => throw CliException(
          CliErrorCode.cancelled, '已取消同步显示名。',
        ),
      };
    }

    if (ctx.offline && (sub == 'use' || sub == 'rm')) {
      throw CliUsageException('账号切换或删除会修改本地数据，不能与 --cached 一起使用。');
    }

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

    final snapshot = await kernel.readSavedAccountCards()
        .onError<SavedAccountsReadException>((error, _) {
          throw CliException(CliErrorCode.internal, error.message);
        });
    final accounts = snapshot.accounts;
    return CliCommandResult(
      {
        'currentAccount': snapshot.currentAccount,
        'count': accounts.length,
        'accounts': [
          for (final a in accounts)
            {
              'cardNumber': a.cardNumber,
              'displayName': a.displayName,
              'isCurrent': a.isCurrent,
              'canSignIn': a.canSignIn,
              'avatarKind': a.avatarInitial == null ? 'placeholder' : 'initial',
              'avatarInitial': a.avatarInitial,
            },
        ],
      },
      meta: {'source': 'local'},
      human: accounts.isEmpty
          ? '本地没有已保存的账号（先 `sjxufe login --user <学号>`）'
          : accounts
                .map(
                  (a) =>
                      '${a.cardNumber}${a.isCurrent ? '（当前）' : ''}'
                      '${a.displayName.isEmpty ? '' : ' ${a.displayName}'}'
                      '${a.canSignIn ? '（登录后切换）' : ''}',
                )
                .join('\n'),
    );
  }
}

/// `sjxufe login` —— 用统一认证（CAS）显式登录一次。
///
/// MFA 验证与提交在同一次 CAS 会话中完成；不输出挑战凭据。
class LoginCommand extends CliCommand {
  @override
  String get name => 'login';

  @override
  String get summary => '用统一认证登录（写入与 GUI 共用的登录态）';

  @override
  String get usage =>
      'sjxufe login --user <学号> [--saved | --password <口令> | --password-stdin]\n'
      '            [--mfa sms | --mfa qr --qr-out <新文件>] [--trust-device]\n'
      '  --saved           对已有账号先验证会话，失效时用其已保存口令重登，成功才切换\n'
      '  --password        口令（也可用环境变量 SJXUFE_PASSWORD）\n'
      '  --password-stdin  从 stdin 读一行口令（推荐：不落 shell 历史）\n'
      '  --mfa sms         仅在 CAS 要求 MFA 时向绑定手机发码，从 stdin 读一行验证码\n'
      '  --mfa qr          CAS 要求 MFA 时保存二维码到 --qr-out，等待手机扫码确认\n'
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
    final saved = ctx.options.boolOf('saved');
    if (ctx.options.has('saved') && !saved) {
      throw CliUsageException('--saved 不接受参数。');
    }
    if (saved && (ctx.options.has('password') || ctx.options.has('password-stdin'))) {
      throw CliUsageException('--saved 不能与 --password 或 --password-stdin 同时使用。');
    }
    final method = ctx.options.opt('mfa');
    if (ctx.options.has('mfa-state')) {
      throw CliUsageException('MFA 必须在同一次登录中完成，请使用 --mfa sms 或 --mfa qr。');
    }
    if (ctx.options.has('mfa') && method != 'sms' && method != 'qr') {
      throw CliUsageException('--mfa 只接受 sms 或 qr。');
    }
    final qrPath = ctx.options.opt('qr-out');
    File? qrOutput;
    if (method == 'qr') {
      if (qrPath == null || qrPath.trim().isEmpty) {
        throw CliUsageException('--mfa qr 需要 --qr-out <新文件>。');
      }
      if (await FileSystemEntity.type(qrPath, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw CliUsageException('--qr-out 已存在，请指定新文件。');
      }
      qrOutput = File(qrPath);
    } else if (ctx.options.has('qr-out')) {
      throw CliUsageException('--qr-out 只能与 --mfa qr 一起使用。');
    }
    final lines = ctx.inputLines;
    final input = ctx.readSecretLine == null && lines != null
        ? StreamIterator(lines)
        : null;
    final read = ctx.readSecretLine ?? (input == null
        ? ctx.readInputLine
        : () async => await input.moveNext() ? input.current : null);
    try {
      return await _login(ctx, user, method, read, qrOutput, saved: saved);
    } on AuthLoginException catch (e) {
      throw switch (e.problem) {
        AuthLoginProblem.accountNotFound => CliException(CliErrorCode.notLoggedIn, e.message),
        AuthLoginProblem.missingPassword => CliException(
          CliErrorCode.auth, e.message, hint: '请用 login --user <学号> --password-stdin 登录。',
        ),
        AuthLoginProblem.prepare => CliException(
          CliErrorCode.network, e.message, hint: '确认本机能访问 ssl.jxufe.edu.cn（校园网/VPN）。',
        ),
        AuthLoginProblem.invalidCredentials || AuthLoginProblem.rejected => CliException(
          CliErrorCode.auth, e.message, hint: '确认学号/口令；连续失败可能触发 CAS 风控，稍后再试。',
        ),
        AuthLoginProblem.detectMfa || AuthLoginProblem.cancelled => CliException(CliErrorCode.auth, e.message),
      };
    } finally {
      await input?.cancel();
    }
  }

  Future<CliCommandResult> _login(
    CliRunContext ctx,
    String user,
    String? method,
    Future<String?> Function()? read,
    File? qrOutput, {
    required bool saved,
  }) async {
    final trustDevice = ctx.options.boolOf('trust-device');
    Future<bool> verifyMfa(String state) async {
      if (qrOutput != null) {
        await _verifyQr(ctx, state, qrOutput);
      } else if (method == 'sms' && read != null) {
        await _verifySms(ctx, state, read);
      } else {
        throw CliException(
          CliErrorCode.auth,
          '这个账号需要二次验证（MFA），尚未发起验证。',
          hint: '使用 --mfa sms 并从 stdin 输入验证码，或使用 --mfa qr --qr-out <新文件>。',
          details: {'mfaRequired': true, 'methods': ['sms', 'qr']},
        );
      }
      return trustDevice;
    }

    ctx.ensureActive();
    if (saved) {
      ctx.log('验证已保存账号的 CAS 会话…');
      final result = await ctx.kernel.switchSavedAccount(
        user,
        verifyMfa: verifyMfa,
        trustDevice: trustDevice,
        checkActive: ctx.ensureActive,
      );
      await ctx.kernel.syncAccountDisplayName(
        user,
        shouldApply: () => !ctx.timedOut,
      );
      ctx.ensureActive();
      final methodLabel = result.reusedSession ? '复用会话' : '重新登录';
      return CliCommandResult(
        {
          'loggedIn': true,
          'account': user,
          'reusedSession': result.reusedSession,
          'hasTgc': result.hasTgc,
          'trustDevice': result.trustDevice,
        },
        meta: {'source': 'network'},
        human: '已切换到 $user（$methodLabel）',
      );
    }

    final password = await _readPassword(ctx, read);
    if (password.isEmpty) {
      throw CliUsageException(
        '缺少口令：用 `--password`、环境变量 `SJXUFE_PASSWORD` 或 `--password-stdin` 提供。',
      );
    }
    final auth = await ctx.kernel.authRepository(account: user);
    ctx.log('开始 CAS 口令登录…');
    await auth.authenticatePassword(
      username: user,
      password: password,
      verifyMfa: verifyMfa,
      trustDevice: trustDevice,
      checkActive: ctx.ensureActive,
    );

    ctx.ensureActive();
    // 落盘：凭据（TGC 过期后静默重登用）+ 账号记录 + 当前账号。
    await auth.cacheCredentials(user, password);
    ctx.ensureActive();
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

  static Future<void> _verifySms(
    CliRunContext ctx,
    String state,
    Future<String?> Function() read,
  ) async {
    final mfa = ctx.kernel.mfaLoginRemoteDataSource;
    try {
      ctx.ensureActive();
      final (server, gid, _) = await mfa.initSecurePhone(state);
      ctx.ensureActive();
      await mfa.sendSecurePhoneCode(server, gid);
      ctx.ensureActive();
      ctx.diagnostics.writeln('已请求短信验证码，请输入验证码后回车（空行取消）。');
      final code = (await _readUntilTimeout(ctx, read))?.trim() ?? '';
      ctx.ensureActive();
      if (code.isEmpty) {
        throw CliException(CliErrorCode.auth, '已取消短信验证。');
      }
      if (!await mfa.validateSecurePhoneCode(server, gid, code)) {
        throw CliException(CliErrorCode.auth, '验证码无效或已过期。');
      }
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(CliErrorCode.auth, '未能完成短信验证，请稍后重试。');
    }
  }

  static Future<void> _verifyQr(
    CliRunContext ctx,
    String state,
    File output,
  ) async {
    final mfa = ctx.kernel.mfaLoginRemoteDataSource;
    try {
      ctx.ensureActive();
      final (server, gid) = await mfa.initQrCode(state);
      ctx.ensureActive();
      final qr = await mfa.requestQrImage(server, gid);
      ctx.ensureActive();
      await output.create(exclusive: true);
      await output.writeAsBytes(qr.image, flush: true);
      ctx.ensureActive();
      ctx.diagnostics.writeln('已保存登录二维码。请打开指定文件，用手机扫码确认。');
      ctx.diagnostics.writeln('手机端核对码：${qr.verifyCode}（请勿转发）。');
      while (true) {
        ctx.ensureActive();
        final status = await mfa.pollStatus(server, gid);
        ctx.ensureActive();
        switch (status) {
          case QrCodeStatus.authorized:
            return;
          case QrCodeStatus.cancelled:
            throw CliException(CliErrorCode.auth, '已在手机端取消扫码验证。');
          case QrCodeStatus.expired:
            throw CliException(CliErrorCode.auth, '二维码已过期，请重新登录并指定新文件。');
          case QrCodeStatus.error:
            throw CliException(CliErrorCode.auth, '未能确认扫码状态，请重新登录。');
          default:
            await Future.any<void>([
              Future<void>.delayed(MfaLoginRemoteDataSource.qrPollingInterval),
              ctx.whenTimedOut,
            ]);
        }
      }
    } on FileSystemException {
      throw CliException(CliErrorCode.unavailable, '无法保存二维码，请指定可写入的新文件。');
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(CliErrorCode.auth, '未能发起扫码验证，请稍后重试。');
    }
  }

  static Future<String?> _readUntilTimeout(
    CliRunContext ctx,
    Future<String?> Function() read,
  ) => Future.any<String?>([read(), ctx.whenTimedOut.then((_) => null)]);

  static Future<String> _readPassword(
    CliRunContext ctx,
    Future<String?> Function()? read,
  ) async {
    final direct = ctx.options.opt('password');
    if (direct != null && direct.isNotEmpty) return direct;
    if (ctx.options.boolOf('password-stdin')) {
      if (read == null) return '';
      if (ctx.inputIsTerminal) ctx.diagnostics.writeln('请输入统一认证口令：');
      final password = await _readUntilTimeout(ctx, read);
      ctx.ensureActive();
      return password ?? '';
    }
    return Platform.environment['SJXUFE_PASSWORD'] ?? '';
  }
}

/// `sjxufe logout` —— 退出登录。
///
/// 两种粒度（默认只退会话，**不动 GUI 的账号记录**）：
/// - 默认：清掉该账号的教务会话（JSESSIONID）+ TGC（下次要重新登录）；
/// - `--purge`：连本地账号记录与缓存凭据一起删。
class LogoutCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.writes;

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
    final purged = ctx.options.boolOf('purge');
    final result = await ctx.kernel.logout(account: account, purge: purged);
    result.fold(
      (failure) => throw CliException(
        CliErrorCode.internal,
        '删除账号失败：${failure.message}',
      ),
      (_) {},
    );
    return CliCommandResult(
      {'loggedOut': true, 'account': account, 'purged': purged},
      meta: {'source': 'local'},
      human: '已退出：$account${purged ? '（账号记录已删除）' : ''}',
    );
  }
}
