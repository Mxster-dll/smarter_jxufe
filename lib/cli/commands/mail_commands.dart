import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart';

/// 我的邮箱：读取 GUI 同一接口返回的邮箱地址与初始密码。
class MailCommand extends CliCommand {
  @override
  String get name => 'mail';

  @override
  String get summary => '读取本人邮箱地址、初始密码与邮箱使用说明';

  @override
  String get usage =>
      'sjxufe mail [--account ID] [--show-password]\n'
      'sjxufe mail info [--cached]\n'
      '  --show-password    在结果中显示学校下发的初始密码（默认掩码）';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'info' ? CliCachedMode.readOnly : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    const allowed = {
      'account',
      'data-dir',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
      'timeout',
      'show-password',
    };
    if (ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final rest = ctx.options.rest;
    if (rest.isNotEmpty) {
      if (rest.length != 1 || rest.single != 'info' ||
          ctx.options.has('show-password')) {
        throw CliUsageException(usage);
      }
      return CliCommandResult(
        const {
          'webHost': myMailWebHost,
          'campusNetworkOnly': myMailCampusNetworkOnly,
          'passwordKind': myMailPasswordKind,
          'text': myMailGuidanceText,
        },
        meta: const {'source': 'bundled', 'account': null},
        human: myMailGuidanceText,
      );
    }

    final account = await ctx.ensureAccount();
    try {
      final mailbox = await ctx.kernel.myMailbox(account: account);
      final reveal = ctx.options.boolOf('show-password');
      return CliCommandResult(
        {
          'email': mailbox.email,
          'password': reveal ? mailbox.password : mailbox.maskedPassword,
          'maskedPassword': mailbox.maskedPassword,
          'passwordRevealed': reveal,
        },
        meta: const {'source': 'network'},
        human: '${mailbox.email}\n${reveal ? mailbox.password : mailbox.maskedPassword}',
      );
    } on MyMailAccountMismatchException catch (e) {
      throw CliException(
        CliErrorCode.unavailable,
        e.message,
        hint: '确认所选账号，并检查本机配置的微信平台标识是否属于本人。',
        details: const {'reason': 'account_mismatch'},
      );
    } on MyMailGuidRequiredException catch (e) {
      throw CliException(
        CliErrorCode.unavailable,
        e.message,
        hint: '用 sjxufe settings guid status 检查配置；用 sjxufe settings guid set --stdin 配置本人标识。',
      );
    } on MyMailApiException {
      // The upstream error text can echo credentials from the request or response.
      throw CliException(
        CliErrorCode.network,
        '未能从学校服务读取邮箱账号。',
        hint: '检查网络连接及微信平台标识后重试。',
      );
    }
  }
}
