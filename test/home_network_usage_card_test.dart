import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_dependencies.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/home/presentation/dashboard_metrics.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

const _accountA = '2202500001';
const _accountB = '2202500002';
const _accountC = '2202500003';
const _accountD = '2202500004';
const _accountE = '2202500005';
const _guid = 'synthetic-network-usage-guid';
const _cacheBoxName = 'networkUsageCardCache';
const _increaseText = '本周期流量增加 1.00 GB';
const _updatedText = '流量已更新';
const _failureText = '流量更新失败，当前显示缓存';
const _syntheticPassword = 'Test123456';
const _syntheticIdNumber = '110101200001010010';

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = await Directory.systemTemp.createTemp('home_network_usage_card');
    Hive.init(hiveDir.path);
    // 先开好测试 box：widget 假异步区里不能承担首次真实文件 I/O。
    await Hive.openBox<String>(_cacheBoxName);
  });

  tearDownAll(() {
    // Widget 测试收尾阶段调 Hive.close() 会挂住；不关闭，只尽力清理临时目录。
    if (hiveDir.existsSync()) {
      try {
        hiveDir.deleteSync(recursive: true);
      } catch (_) {
        // Windows 上文件仍被占用时留给系统回收，不影响用例结论。
      }
    }
  });

  testWidgets('同一缓存目录重启：远端挂起时仍显示 1.00 GB 和更新流光', (tester) async {
    final firstSource = _NetworkSource();
    final firstContainer = _container(source: firstSource, account: _accountA);
    await _pumpDashboard(tester, firstContainer);

    await _succeedNetwork(
      tester,
      () => firstSource.succeed(_accountA, useFlow: 1024),
      expectedText: '1.00 GB',
    );
    expect(_flowText('1.00 GB'), findsOneWidget);

    // 模拟进程内页面销毁后重开：旧容器必须消失，新容器只靠同一 Hive 目录取缓存。
    await tester.pumpWidget(const SizedBox.shrink());
    firstContainer.dispose();

    final cached = await _readPersistedCache(tester);
    expect(cached, isNotEmpty);
    final raw = cached.join('\n');
    expect(raw, contains('1024'));
    expect(raw, isNot(contains(_guid)));
    expect(raw, isNot(contains(_syntheticPassword)));
    expect(raw, isNot(contains(_syntheticIdNumber)));

    final secondSource = _NetworkSource();
    final secondContainer = _container(
      source: secondSource,
      account: _accountA,
    );
    addTearDown(() async {
      await _flushCache(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      secondContainer.dispose();
    });
    await _pumpDashboard(tester, secondContainer);

    expect(_flowText('1.00 GB'), findsOneWidget);
    expect(_cardPulse, findsWidgets);
    expect(secondSource.requestsFor(_accountA), hasLength(1));
  });

  testWidgets('同计费周期增加 1.00 GB，失败后保留新值并标记缓存', (tester) async {
    final source = _NetworkSource();
    final container = _container(source: source, account: _accountB);
    addTearDown(() async {
      await _flushCache(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    await _pumpDashboard(tester, container);
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountB, useFlow: 1024),
      expectedText: '1.00 GB',
    );
    expect(_flowText('1.00 GB'), findsOneWidget);
    expect(source.requestsFor(_accountB), hasLength(1));

    container.invalidate(networkAccountProvider);
    unawaited(container.read(networkAccountProvider.future));
    await tester.pump();
    expect(source.requestsFor(_accountB), hasLength(2));
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountB, useFlow: 2048),
      expectedText: '2.00 GB',
    );

    expect(_flowText('2.00 GB'), findsOneWidget);
    expect(_flowText('1.00 GB'), findsNothing);
    expect(_statusContaining(_increaseText), findsOneWidget);

    container.invalidate(networkAccountProvider);
    unawaited(container.read(networkAccountProvider.future));
    await tester.pump();
    await _failNetwork(tester, () => source.fail(_accountB));

    expect(_flowText('2.00 GB'), findsOneWidget);
    expect(_statusContaining(_failureText), findsOneWidget);
  });

  testWidgets('本周期相同用量不报变化，保留原流量说明', (tester) async {
    final source = _NetworkSource();
    final container = _container(source: source, account: _accountC);
    addTearDown(() async {
      await _flushCache(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    await _pumpDashboard(tester, container);
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountC, useFlow: 1024),
      expectedText: '1.00 GB',
    );
    expect(source.requestsFor(_accountC), hasLength(1));
    expect(
      container.read(networkAccountProvider).valueOrNull?.userName,
      _accountC,
    );
    container.invalidate(networkAccountProvider);
    unawaited(container.read(networkAccountProvider.future));
    await tester.pump();
    expect(source.requestsFor(_accountC), hasLength(2));
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountC, useFlow: 1024),
      expectedText: '1.00 GB',
    );

    expect(_flowText('1.00 GB'), findsOneWidget);
    expect(_statusContaining('本计费周期已用流量'), findsOneWidget);
    expect(_statusContaining('本周期流量增加'), findsNothing);
    expect(_statusContaining(_updatedText), findsNothing);
  });

  testWidgets('跨计费周期只报流量已更新，不伪造增减', (tester) async {
    final source = _NetworkSource();
    final container = _container(source: source, account: _accountD);
    addTearDown(() async {
      await _flushCache(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
    final now = DateTime.now();
    final previousStart = DateTime(now.year, now.month - 1);
    final previousEnd = DateTime(now.year, now.month);

    await _pumpDashboard(tester, container);
    await _succeedNetwork(
      tester,
      () => source.succeed(
        _accountD,
        useFlow: 1024,
        cycleStart: previousStart,
        cycleEnd: previousEnd,
      ),
      expectedText: '1.00 GB',
    );
    expect(_flowText('1.00 GB'), findsOneWidget);

    container.invalidate(networkAccountProvider);
    unawaited(container.read(networkAccountProvider.future));
    await tester.pump();
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountD, useFlow: 2048),
      expectedText: '2.00 GB',
    );

    expect(_flowText('2.00 GB'), findsOneWidget);
    expect(_statusContaining(_updatedText), findsOneWidget);
    expect(_statusContaining('本周期流量增加'), findsNothing);
  });

  testWidgets('同 GUID 切号时不显示上一账号的流量', (tester) async {
    final source = _NetworkSource();
    final container = _container(source: source, account: _accountA);
    addTearDown(() async {
      await _flushCache(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    await _pumpDashboard(tester, container);
    await _succeedNetwork(
      tester,
      () => source.succeed(_accountA, useFlow: 1024),
      expectedText: '1.00 GB',
    );
    expect(_flowText('1.00 GB'), findsOneWidget);

    // 同一个 GUID，只切当前账号：新请求尚未完成时不得复用 A 的流量。
    container.read(currentAccountProvider.notifier).state = _accountE;
    await tester.pump();
    await tester.pump();
    expect(source.requestsFor(_accountE), hasLength(1));
    expect(_flowText('1.00 GB'), findsNothing);

    await _succeedNetwork(
      tester,
      () => source.succeed(_accountE, useFlow: 512),
      expectedText: '512 MB',
    );
    expect(_flowText('512 MB'), findsOneWidget);
    expect(_flowText('1.00 GB'), findsNothing);
  });
}

Finder get _networkCard => find.byKey(const Key('dashNetFeeCard'));

Finder _flowText(String text) =>
    find.descendant(of: _networkCard, matching: find.text(text));

Finder get _cardPulse =>
    find.descendant(of: _networkCard, matching: find.byType(AppLoadingPulse));

/// 更新摘要允许放在正文或 Tooltip；两者都是用户可见反馈。
Finder _statusContaining(String text) => find.descendant(
  of: _networkCard,
  matching: find.byWidgetPredicate(
    (widget) =>
        (widget is Text && (widget.data?.contains(text) ?? false)) ||
        (widget is Tooltip && (widget.message?.contains(text) ?? false)),
  ),
);

Future<void> _succeedNetwork(
  WidgetTester tester,
  void Function() succeed, {
  required String expectedText,
}) async {
  succeed();
  for (var attempt = 0; attempt < 20; attempt++) {
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    if (_flowText(expectedText).evaluate().isNotEmpty &&
        _cardPulse.evaluate().isEmpty) {
      return;
    }
  }
}

Future<void> _failNetwork(WidgetTester tester, void Function() fail) async {
  fail();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _flushCache(WidgetTester tester) async {
  await tester.runAsync(() async {
    try {
      await Hive.box<String>(
        _cacheBoxName,
      ).flush().timeout(const Duration(seconds: 1));
    } catch (_) {
      // 用例已经给出 UI 结论；测试清理不让超时改写结果。
    }
  });
}

/// Widget 测试的真文件 I/O 必须走 runAsync；flush 后读取持久化 box 内容。
Future<List<String>> _readPersistedCache(WidgetTester tester) async {
  late List<String> values;
  await tester.runAsync(() async {
    final box = Hive.box<String>(_cacheBoxName);
    await box.flush();
    values = box.values.toList(growable: false);
  });
  return values;
}

Future<void> _pumpDashboard(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: appLightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Consumer(
              builder: (context, ref, _) => dashboardMetrics(context, ref),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
  await tester.pump();
}

ProviderContainer _container({
  required _NetworkSource source,
  required String account,
}) {
  return ProviderContainer(
    overrides: [
      currentAccountProvider.overrideWith((ref) => account),
      platformGuidProvider.overrideWith((ref) async => _guid),
      networkAccountProvider.overrideWith(
        (ref) => source.request(ref.watch(currentAccountProvider)),
      ),
      netFeeSummaryProvider.overrideWith(
        (ref) async => const NetFeeSummary(
          source: NetFeeSource.wxLive,
          hasGuid: true,
          balance: 12.5,
        ),
      ),
      netFeeCachedSummaryProvider.overrideWith((ref) async => null),
      dashboardElectricityProvider.overrideWith((ref) async => null),
      dashboardVolunteerHoursProvider.overrideWith(
        (ref) async => volunteerHoursStats(const [], xn: 2026),
      ),
      weightedGradeRankingProvider(1).overrideWith((ref) async => null),
      homeworkDeadlinePrefsProvider.overrideWith(
        (ref) => HomeworkDeadlinePrefsStore(skipPersistence: true),
      ),
      chaoxingRepositoryProvider.overrideWith(
        (ref) async => _EmptyHomeworkRepository(),
      ),
    ],
  );
}

class _NetworkSource {
  final Map<String, List<Completer<NetworkAccount>>> _requests = {};

  Future<NetworkAccount> request(String account) {
    final pending = Completer<NetworkAccount>();
    _requests.putIfAbsent(account, () => []).add(pending);
    return pending.future;
  }

  List<Completer<NetworkAccount>> requestsFor(String account) =>
      _requests[account] ?? const [];

  void succeed(
    String account, {
    required double useFlow,
    DateTime? cycleStart,
    DateTime? cycleEnd,
  }) {
    final pending = _latest(account);
    if (!pending.isCompleted) {
      pending.complete(
        _networkAccount(
          account,
          useFlow: useFlow,
          cycleStart: cycleStart,
          cycleEnd: cycleEnd,
        ),
      );
    }
  }

  void fail(String account) {
    final pending = _latest(account);
    if (!pending.isCompleted) {
      pending.completeError(StateError('synthetic network offline'));
    }
  }

  Completer<NetworkAccount> _latest(String account) {
    final requests = _requests[account];
    if (requests == null || requests.isEmpty) {
      throw StateError('No pending request for $account');
    }
    return requests.last;
  }
}

NetworkAccount _networkAccount(
  String account, {
  required double useFlow,
  DateTime? cycleStart,
  DateTime? cycleEnd,
}) {
  final now = DateTime.now();
  final start = cycleStart ?? DateTime(now.year, now.month);
  final end = cycleEnd ?? DateTime(now.year, now.month + 1);
  return NetworkAccount.fromUserJson({
    'useFlag': 1,
    'leftMoney': 12.5,
    'useFlow': useFlow,
    'useTime': 125,
    'ipCount': 1,
    'multiLogin': 1,
    'userName': account,
    'userRealName': '同学甲',
    'userPassword': _syntheticPassword,
    'userIdNumber': _syntheticIdNumber,
    'startDate': start.millisecondsSinceEpoch,
    'stopDate': end.millisecondsSinceEpoch,
    'serviceDefault': {'defaultName': '合成校园网套餐'},
    'userGroup': {'payStyle': 3, 'ipMaxCount': 3, 'userGroupName': '包月'},
  });
}

class _EmptyHomeworkRepository extends Fake implements ChaoxingRepository {
  @override
  Future<ChaoxingSnapshot?> cached() async => ChaoxingSnapshot.empty;
}
