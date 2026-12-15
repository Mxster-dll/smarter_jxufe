import 'dart:async';

import 'package:dartz/dartz.dart' hide State;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/auth/data/account_repository.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_repository_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_for_account_provider.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_screen.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_state.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_viewmodel.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_provider.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_scope.dart';

const _account = Account(cardNumber: '2202500001', password: 'Test123456');

class _ManualLogin extends LoginViewModel {
  @override
  LoginState build() => const LoginState();
  void succeed() => state = const LoginState(loginSuccess: true);
}

class _Accounts implements AccountRepository {
  _Accounts(this.account);
  Account? account;
  @override
  Either<Failure, Account?> getCurrentAccount() => Right(account);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements AuthRepository {
  _Auth(this.restoring);
  final Future<Either<Failure, void>> restoring;
  int calls = 0;
  String? cachedAccount;
  @override
  Future<void> cacheCredentials(String username, String password) async {
    cachedAccount = username;
  }
  @override
  Future<Either<Failure, void>> restoreSession() {
    calls++;
    return restoring;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Home extends StatefulWidget {
  const _Home();
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int clicks = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () => setState(() => clicks++),
      child: Text('主页已可用 $clicks'),
    ),
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Future<AccountRepository> accounts,
  _Auth? auth,
}) async {
  final container = ProviderContainer(
    overrides: [
      accountRepositoryProvider.overrideWith((ref) => accounts),
      loginViewModelProvider.overrideWith(_ManualLogin.new),
      if (auth != null)
        authRepositoryForAccountProvider(
          _account.cardNumber,
        ).overrideWith((ref) async => auth),
      studentInfoRepositoryProvider.overrideWith(
        (ref) async => throw StateError('离线学籍'),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: HomeStartupScope(child: _Home())),
    ),
  );
  return container;
}

void main() {
  testWidgets('账号读盘未完成时主页首帧已在且可交互', (tester) async {
    final pending = Completer<AccountRepository>();
    await _pump(tester, accounts: pending.future);
    expect(find.text('主页已可用 0'), findsOneWidget);
    expect(find.text('正在恢复账号与登录状态…'), findsOneWidget);
    await tester.tap(find.text('主页已可用 0'));
    await tester.pump();
    expect(find.text('主页已可用 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无保存账号时停留主页，只显示主动登录入口', (tester) async {
    final container = await _pump(
      tester,
      accounts: Future.value(_Accounts(null)),
    );
    await tester.pump();
    expect(find.text('主页已可用 0'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(container.read(currentAccountProvider), isEmpty);
    expect(container.read(homeStartupProvider).phase, HomeStartupPhase.guest);
  });

  testWidgets('会话恢复不重挂主页，保留用户操作状态', (tester) async {
    final pending = Completer<Either<Failure, void>>();
    final auth = _Auth(pending.future);
    final container = await _pump(
      tester,
      accounts: Future.value(_Accounts(_account)),
      auth: auth,
    );
    await tester.pump();
    await tester.pump();
    final element = tester.element(find.byType(_Home));
    expect(container.read(currentAccountProvider), _account.cardNumber);
    expect(auth.cachedAccount, _account.cardNumber);
    await tester.tap(find.text('主页已可用 0'));
    await tester.pump();
    pending.complete(const Right(null));
    await tester.pump();
    expect(tester.element(find.byType(_Home)), same(element));
    expect(find.text('主页已可用 1'), findsOneWidget);
    expect(find.text('正在恢复账号与登录状态…'), findsNothing);
    expect(container.read(homeStartupProvider).phase, HomeStartupPhase.ready);
  });

  testWidgets('恢复失败保留账号与主页，提供重试和登录而不跳转', (tester) async {
    final auth = _Auth(Future.value(Left(UnknownFailure('网络不可用'))));
    final container = await _pump(
      tester,
      accounts: Future.value(_Accounts(_account)),
      auth: auth,
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('主页已可用 0'), findsOneWidget);
    expect(find.text('登录状态暂未恢复，可继续浏览主页'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(container.read(currentAccountProvider), _account.cardNumber);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    expect(auth.calls, 2);
  });

  testWidgets('主动登录成功返回原主页，不再创建第二个主页', (tester) async {
    final accounts = _Accounts(null);
    final container = await _pump(
      tester,
      accounts: Future.value(accounts),
      auth: _Auth(Future.value(const Right(null))),
    );
    await tester.pump();
    await tester.tap(find.text('主页已可用 0'));
    await tester.pump();
    final homeElement = tester.element(find.byType(_Home));
    await tester.tap(find.text('登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LoginScreen), findsOneWidget);
    accounts.account = _account;
    container.read(currentAccountProvider.notifier).state = _account.cardNumber;
    (container.read(loginViewModelProvider.notifier) as _ManualLogin).succeed();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(LoginScreen), findsNothing);
    expect(tester.element(find.byType(_Home)), same(homeElement));
    expect(find.text('主页已可用 1'), findsOneWidget);
    expect(container.read(homeStartupProvider).phase, HomeStartupPhase.ready);
    expect(tester.takeException(), isNull);
  });

  testWidgets('读盘期间用户已选新账号，迟到的旧账号不会覆盖它', (tester) async {
    final pending = Completer<AccountRepository>();
    final container = await _pump(tester, accounts: pending.future);
    container.read(currentAccountProvider.notifier).state = '2202500002';
    pending.complete(_Accounts(_account));
    await tester.pump();
    await tester.pump();
    expect(container.read(currentAccountProvider), '2202500002');
    expect(find.text('主页已可用 0'), findsOneWidget);
    expect(find.text('正在恢复账号与登录状态…'), findsNothing);
  });

  testWidgets('旧账号迟到失败不会显示在手动切换的新账号上', (tester) async {
    final pending = Completer<Either<Failure, void>>();
    final container = await _pump(
      tester,
      accounts: Future.value(_Accounts(_account)),
      auth: _Auth(pending.future),
    );
    await tester.pump();
    await tester.pump();
    container.read(currentAccountProvider.notifier).state = '2202500002';
    pending.complete(Left(UnknownFailure('旧账号失败')));
    await tester.pump();
    expect(container.read(currentAccountProvider), '2202500002');
    expect(find.text('登录状态暂未恢复，可继续浏览主页'), findsNothing);
    expect(find.text('主页已可用 0'), findsOneWidget);
  });
}
