import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/my_mail/data/datasources/my_mail_remote_datasource.dart';

/// 我的邮箱：读取 GUI 同一接口返回的邮箱地址与初始密码。
class MailCommand extends CliCommand {
  @override
  String get name => 'mail';

  @override
  String get summary => '读取本人邮箱地址和初始密码';

  @override
  String get usage =>
      'sjxufe mail [--account ID] [--show-password]\n'
      '  --show-password    在结果中显示学校下发的初始密码（默认掩码）';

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
    } on MyMailApiException catch (e) {
      if (e.message.contains('GUID') || e.message.contains(kMyMailNeedGuid)) {
        throw CliException(
          CliErrorCode.unavailable,
          e.message,
          hint: '在 App 中先完成微信平台标识配置，再重试 sjxufe mail。',
        );
      }
      throw CliException(
        CliErrorCode.network,
        e.message,
        hint: '检查网络连接后重试。',
      );
    }
  }
}
