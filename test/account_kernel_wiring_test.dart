import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_repository_provider.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/student_info/presentation/account_screen.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  testWidgets('账号页安全显示读取错误，重试后呈现当前账号和登录动作', (tester) async {
    final kernel = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('sjx_account_cards_');
      addTearDown(() => dir.delete(recursive: true));
      final opened = await AppKernel.open(dataDir: dir.path);
      addTearDown(opened.close);
      await opened.accountRepository();
      await (await opened.openAccountRecordsBox()).put(
        'accounts', 'synthetic-private-account-storage',
      );
      return opened;
    }))!;
    final gui = ProviderContainer();
    addTearDown(gui.dispose);
    Future<void> settleAccountPage() async {
      await tester.pump();
      // The kernel reuses the Hive open future, created outside the widget zone.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(UncontrolledProviderScope(
      container: gui,
      child: const MaterialApp(home: AccountScreen()),
    ));
    await settleAccountPage();
    expect(find.text('无法读取本地账户列表。'), findsOneWidget);
    expect(find.textContaining('synthetic-private-account-storage'), findsNothing);
    expect(find.text('暂无账户'), findsNothing);

    await tester.runAsync(() async {
      await (await kernel.openAccountRecordsBox()).delete('accounts');
      final repo = await kernel.accountRepository();
      await repo.saveAccount(const Account(
        cardNumber: '2202500001', password: 'Test123456', displayName: '同学甲',
      ));
      await repo.saveAccount(const Account(
        cardNumber: '2202500002', password: 'Test123456',
      ));
    });
    await tester.tap(find.text('重试'));
    await settleAccountPage();
    expect(find.text('当前登录'), findsNothing);
    expect(find.text('登录'), findsNWidgets(2));

    gui.read(currentAccountProvider.notifier).state = '2202500001';
    await settleAccountPage();
    expect(find.text('当前登录'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('同'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
