import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/net_fee_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test(
    'net-fee discovers recharge options only with a usable account',
    () async {
      const account = 'fixture-net-fee';
      const options = ['net-fee', 'recharge-options', '--cached'];
      final dir = await Directory.systemTemp.createTemp(
        'sjx_cli_net_fee_action_',
      );
      addTearDown(() => dir.delete(recursive: true));
      final kernel = await AppKernel.open(dataDir: dir.path);
      addTearDown(kernel.close);
      final repo = await kernel.accountRepository();
      await repo.saveAccount(
        const Account(cardNumber: account, password: 'fixture'),
      );
      await kernel.setCurrentAccount(account);

      Future<CliCommandResult> read(
        List<String> args, {
        bool balanceCardOnly = false,
      }) => HttpOverrides.runZoned(
        () => NetFeeCommand(balanceCardOnly: balanceCardOnly).run(
          CliRunContext(
            kernel: kernel,
            options: parseCliArgs(args),
            verbose: false,
            diagnostics: StringBuffer(),
          ),
        ),
        createHttpClient: (_) =>
            throw StateError('The cached card must stay offline'),
      );

      for (final username in [null, '  ', account]) {
        await const NetFeeSummaryCache().write(
          account,
          null,
          NetFeeSummary(
            source: NetFeeSource.portal,
            hasGuid: false,
            balance: 30,
            username: username,
          ),
        );
        final result = await read(['net-fee', '--cached']);
        final enabled = username == account;
        expect(result.data['rechargeAction'], {
          'label': '充值',
          'enabled': enabled,
          'optionsArgv': enabled ? options : null,
        });
        expect(
          result.human,
          contains(enabled ? '充值：sjxufe ${options.join(' ')}' : '充值：暂无可用网费账号'),
        );
      }

      final dashboard = await read([
        'net-fee',
        '--cached',
      ], balanceCardOnly: true);
      expect(dashboard.data, isNot(contains('rechargeAction')));
      expect((await read(options)).data['paymentMethods'], isNotEmpty);
    },
  );
}
