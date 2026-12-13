import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/account_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('offline human account list shows the GUI sign-in action', () async {
    const current = 'fixture-current';
    const other = 'fixture-other';
    final dir = await Directory.systemTemp.createTemp(
      'sjx_cli_account_actions_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: dir.path);
    addTearDown(kernel.close);
    final repo = await kernel.accountRepository();
    await repo.saveAccount(
      const Account(cardNumber: other, password: 'fixture'),
    );
    await repo.saveAccount(
      const Account(cardNumber: current, password: 'fixture'),
    );
    await kernel.setCurrentAccount(current);

    final result = await HttpOverrides.runZoned(
      () => AccountsCommand().run(
        CliRunContext(
          kernel: kernel,
          options: parseCliArgs([
            'accounts',
            'list',
            '--cached',
            '--human',
            '--account',
            other,
          ]),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      ),
      createHttpClient: (_) =>
          throw StateError('Account listing must stay offline'),
    );

    expect(
      result.human!.split('\n'),
      unorderedEquals(['$other（登录后切换）', '$current（当前）']),
    );
    expect((await kernel.currentAccountRecord())?.cardNumber, current);
  });
}
