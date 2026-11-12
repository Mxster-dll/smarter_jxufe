import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_session_provider.dart';
import 'package:smarter_jxufe/features/ims/menu/domain/ims_tab.dart';
import 'package:smarter_jxufe/features/ims/menu/presentation/ims_menu_screen.dart';
import 'package:smarter_jxufe/features/ims/splash/presentation/ims_splash_screen.dart';

const _failureText = '教务会话暂未准备好，仍可查看本账号本地缓存。';

class _ControlledStore implements ImsSessionStore {
  _ControlledStore({this.reading});

  String? token;
  final Future<String?>? reading;
  final List<String> reads = [];

  @override
  Future<String?> read(String account) async {
    reads.add(account);
    return reading == null ? token : await reading;
  }

  @override
  Future<void> write(String account, String jsessionId) async => token = jsessionId;

  @override
  Future<String?> migrateLegacy(String account) async => null;

  @override
  Future<void> forget(String account) async => token = null;
}

ImsSession _session(
  _ControlledStore store, {
  String account = '2202500001',
  void Function()? onRenew,
}) => ImsSession(
  account: account,
  dio: Dio(),
  store: store,
  resolveRedirect: () async {
    onRenew?.call();
    throw StateError('测试会话不可用');
  },
);

Widget _app(ImsSession session) => ProviderScope(
  overrides: [imsSessionProvider.overrideWith((ref) => session)],
  child: const MaterialApp(home: ImsSplashScreen()),
);

void main() {
  testWidgets('恢复会话期间菜单、功能入口和导航已显示，完成后保留同一页面', (tester) async {
    final reading = Completer<String?>();
    final store = _ControlledStore(reading: reading.future);
    var renews = 0;
    final session = _session(store, onRenew: () => renews++);

    await tester.pumpWidget(_app(session));
    final menuElement = tester.element(find.byType(ImsMenuScreen));
    expect(find.text('选择要使用的功能'), findsOneWidget);
    for (final tab in ImsTab.values) {
      expect(find.text(tab.title), findsOneWidget);
    }
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(BottomNavClaim), findsOneWidget);
    expect(find.byType(AppRefreshIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(store.reads, ['2202500001']);

    reading.complete('SESSION-A');
    await tester.pump();

    expect(find.byType(AppRefreshIndicator), findsNothing);
    expect(tester.element(find.byType(ImsMenuScreen)), same(menuElement));
    expect(session.jsessionId, 'SESSION-A');
    expect(renews, 0, reason: '本地有会话时不得换票');
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有内存会话首帧不闪准备提示，也不重读磁盘或换票', (tester) async {
    final store = _ControlledStore();
    var renews = 0;
    final session = _session(store, onRenew: () => renews++);
    await session.adopt('SESSION-A');

    await tester.pumpWidget(_app(session));

    expect(find.byType(ImsMenuScreen), findsOneWidget);
    expect(find.byType(AppRefreshIndicator), findsNothing);
    expect(store.reads, isEmpty);
    expect(renews, 0);
  });

  testWidgets('准备失败保留菜单，重试成功只消除提示', (tester) async {
    final store = _ControlledStore();
    var renews = 0;
    final session = _session(store, onRenew: () => renews++);
    await tester.pumpWidget(_app(session));
    await tester.pump();
    final menuElement = tester.element(find.byType(ImsMenuScreen));

    expect(find.text(_failureText), findsOneWidget);
    expect(find.byTooltip('重试准备教务会话'), findsOneWidget);
    expect(renews, 1);

    store.token = 'SESSION-A';
    await tester.tap(find.byTooltip('重试准备教务会话'));
    await tester.pump();

    expect(find.text(_failureText), findsNothing);
    expect(find.byType(AppRefreshIndicator), findsNothing);
    expect(tester.element(find.byType(ImsMenuScreen)), same(menuElement));
    expect(session.jsessionId, 'SESSION-A');
    expect(renews, 1, reason: '重试仍经 ensureReady，不能无条件换票');
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭失败提示只影响提示，不伪造可用认证会话', (tester) async {
    final session = _session(_ControlledStore());
    await tester.pumpWidget(_app(session));
    await tester.pump();
    final menuElement = tester.element(find.byType(ImsMenuScreen));

    await tester.tap(find.byTooltip('关闭提示'));
    await tester.pump();

    expect(find.text(_failureText), findsNothing);
    expect(tester.element(find.byType(ImsMenuScreen)), same(menuElement));
    expect(session.hasSession, isFalse);
    expect(session.phase, ImsSessionPhase.failed);
  });

  for (final oldToken in <String?>[null, 'SESSION-A']) {
    testWidgets('切号后旧会话的迟到${oldToken == null ? '失败' : '成功'}不影响新账号', (
      tester,
    ) async {
      final oldReading = Completer<String?>();
      final newReading = Completer<String?>();
      final oldStore = _ControlledStore(reading: oldReading.future);
      final newStore = _ControlledStore(reading: newReading.future);
      final a = _session(oldStore);
      final b = _session(newStore, account: '2202500002');
      final sessions = {'2202500001': a, '2202500002': b};
      final container = ProviderContainer(overrides: [
        currentAccountProvider.overrideWith((ref) => '2202500001'),
        imsSessionProvider.overrideWith(
          (ref) => sessions[ref.watch(currentAccountProvider)]!,
        ),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ImsSplashScreen()),
      ));
      final oldMenuElement = tester.element(find.byType(ImsMenuScreen));

      container.read(currentAccountProvider.notifier).state = '2202500002';
      await tester.pump();
      final newMenuElement = tester.element(find.byType(ImsMenuScreen));
      expect(newMenuElement, isNot(same(oldMenuElement)));
      expect(find.byType(AppRefreshIndicator), findsOneWidget);
      expect(newStore.reads, ['2202500002']);

      oldReading.complete(oldToken);
      await tester.pump();

      expect(find.text(_failureText), findsNothing);
      expect(find.byType(AppRefreshIndicator), findsOneWidget);
      expect(b.hasSession, isFalse);
      expect(tester.element(find.byType(ImsMenuScreen)), same(newMenuElement));

      newReading.complete('SESSION-B');
      await tester.pump();

      expect(find.byType(AppRefreshIndicator), findsNothing);
      expect(find.text(_failureText), findsNothing);
      expect(b.jsessionId, 'SESSION-B');
      expect(oldStore.reads, ['2202500001']);
      expect(tester.takeException(), isNull);
    });
  }
}
