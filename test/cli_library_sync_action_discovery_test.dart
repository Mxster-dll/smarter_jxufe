import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test(
    'library sync discovers offline actions and gives a cloud failure fallback',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'sjxufe_sync_discovery_',
      );
      addTearDown(() => temp.delete(recursive: true));
      final kernel = await AppKernel.open(dataDir: temp.path);
      addTearDown(kernel.close);
      await _checkDiscovery(kernel);
    },
  );
}

Future<void> _checkDiscovery(AppKernel kernel) async {
  const active = '00000001';
  const selected = '00000002';
  final cloudAccounts = <String>[];
  final command = LibrarySyncCommand(
    serviceFactory: (_, account) async {
      cloudAccounts.add(account);
      throw StateError('synthetic cloud failure');
    },
  );
  CliRunContext context(List<String> args) => CliRunContext(
    kernel: kernel,
    options: parseCliArgs(['library-sync', ...args]),
    verbose: false,
    diagnostics: StringBuffer(),
    now: DateTime.utc(2026, 12, 14),
  );
  Future<CliCommandResult> overview() =>
      command.run(context(['local-status', '--cached', '--account', selected]));
  Map<String, String> actions(CliCommandResult result) =>
      result.data['actionCommands'] as Map<String, String>;

  expect(actions(await overview()), isEmpty);
  final storage = await kernel.libspSyncStorage();
  await storage.setEnabled(true);
  final disable = actions(await overview());
  expect(disable, {'toggleAutomaticSync': 'sjxufe library-sync disable'});
  await storage.setEnabled(false);

  await (await kernel.accountRepository()).saveAccount(
    const Account(cardNumber: active, password: ''),
  );
  await kernel.setCurrentAccount(active);
  final local = await overview();
  const expected = {
    'toggleAutomaticSync': 'sjxufe library-sync enable --cached',
    'cloudStatus': 'sjxufe library-sync status',
    'upload': 'sjxufe library-sync upload',
    'restore': 'sjxufe library-sync restore',
    'clear': 'sjxufe library-sync clear --cached',
  };
  final discovered = actions(local);
  expect(discovered, expected);
  for (final command in expected.values) {
    expect(local.human, contains(command));
  }
  expect(cloudAccounts, isEmpty);

  for (final action in ['status', 'restore']) {
    await expectLater(
      command.run(context([action])),
      throwsA(
        isA<CliException>()
            .having((error) => error.code, 'code', CliErrorCode.network)
            .having(
              (error) => error.message,
              'message',
              kLibspRestorePreviewFailed,
            )
            .having(
              (error) => error.hint,
              'hint',
              contains('library-sync local-status --cached'),
            ),
      ),
    );
  }
  expect(cloudAccounts, [active, active]);
}
