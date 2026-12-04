import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_repository_provider.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('GUI 账号 provider 与内核共享同一个本地账号仓库', () async {
    final dir = await Directory.systemTemp.createTemp('sjx_account_kernel_');
    addTearDown(() => dir.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: dir.path);
    addTearDown(kernel.close);
    final gui = ProviderContainer();
    addTearDown(gui.dispose);

    final repositories = await Future.wait([
      gui.read(accountRepositoryProvider.future),
      kernel.accountRepository(),
    ]);
    final fromGui = repositories.first;
    expect(fromGui, same(repositories.last));

    await fromGui.saveAccount(const Account(
      cardNumber: '2202500001',
      password: 'Test123456',
      displayName: '同学甲',
    ));
    expect((await kernel.currentAccountRecord())?.cardNumber, '2202500001');
    final widgetAccounts = await gui.read(accountLocalDataSourceProvider.future);
    expect(widgetAccounts, same(await kernel.accountLocalDataSource()));
    expect(widgetAccounts.getCurrentAccount()?.displayName, '同学甲');
  });
}
