import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/data_center/data/providers/data_center_providers.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_screen.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

const _account = '2202500001';
const _otherAccount = '2202500002';
const _guid = 'synthetic-guid-a';
const _otherGuid = 'synthetic-guid-b';

void main() {
  testWidgets('未配置实时源且没有余额时不声称正在显示门户余额', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        platformGuidProvider.overrideWith((ref) async => null),
        netFeeSummaryProvider.overrideWith((ref) async => const NetFeeSummary(
          source: NetFeeSource.none, hasGuid: false,
        )),
        networkAccountProvider.overrideWith((ref) async {
          throw const NetworkServiceException(kNetworkServiceNeedGuid, needGuid: true);
        }),
      ],
      child: const MaterialApp(home: NetFeeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('启用实时源'), findsOneWidget);
    expect(find.textContaining('当前无法查询实时计费'), findsOneWidget);
    expect(find.textContaining('当前余额来自门户个人数据中心'), findsNothing);
    expect(find.text('充值问题'), findsOneWidget);
    expect(find.text('充值问题答疑'), findsOneWidget);
    expect(find.text('充值成功但余额为 0 / 充错账号 / 报错与套餐 / 连上路由器仍不能上网'),
        findsOneWidget);
    expect(find.text('网费充值须知'), findsOneWidget);
    expect(find.text('充值前必读：所有套餐计费周期都是 30 个日历日'), findsOneWidget);
  });

  testWidgets('余额先显示缓存，成功展示差额，重刷失败保留新余额并停止流光', (
    tester,
  ) async {
    final (:remote, container: _) = await _mount(tester);
    expect(remote.requests, hasLength(1));
    expect(_balance('31'), findsOneWidget);
    expect(find.text('实时源配置'), findsOneWidget);
    expect(find.textContaining('未配置微信平台标识，当前'), findsNothing);
    expect(find.text('账号 $_account'), findsOneWidget);
    expect(find.text('正在更新…'), findsOneWidget);
    expect(_refreshPulse, findsOneWidget);
    expect(find.text('校园网充值'), findsOneWidget);
    expect(find.text('2026-01-02 03:04'), findsOneWidget);
    expect(find.text('+12.5 元'), findsOneWidget);

    remote.requests.single.succeed(34);
    await tester.pumpAndSettle();
    expect(_balance('34'), findsOneWidget);
    expect(_balance('31'), findsNothing);
    expect(find.text('较上次增加 3 元'), findsOneWidget);
    expect(find.text('正在更新…'), findsNothing);

    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    ).onRefresh;
    final retry = refresh();
    await tester.pump();
    final overlappingRetry = refresh();
    await tester.pump();
    expect(remote.requests, hasLength(2));
    expect(_balance('34'), findsOneWidget);
    expect(_balance('31'), findsNothing);
    expect(find.text('正在更新…'), findsOneWidget);
    expect(find.text('较上次增加 3 元'), findsNothing);
    expect(_refreshPulse, findsOneWidget);

    remote.requests.last.result.completeError(
      const NetFeeApiException('合成网络故障'),
    );
    await tester.pumpAndSettle();
    await Future.wait([retry, overlappingRetry]);
    expect(_balance('34'), findsOneWidget);
    expect(find.text('账号 $_account'), findsOneWidget);
    expect(find.text('更新失败，当前显示缓存余额'), findsOneWidget);
    expect(find.text('正在更新…'), findsNothing);
    expect(_refreshPulse, findsNothing);
  });

  testWidgets('切换账号后等待新余额时不显示旧账号或旧余额', (tester) async {
    final (:remote, :container) = await _mount(tester);
    remote.requests.single.succeed(34);
    await tester.pumpAndSettle();
    expect(_balance('34'), findsOneWidget);
    expect(find.text('账号 $_account'), findsOneWidget);

    container.read(currentAccountProvider.notifier).state = _otherAccount;
    await tester.pump();
    await tester.pump();
    expect(remote.requests, hasLength(2));
    expect(remote.requests.last.account, _otherAccount);
    expect(_balance('34'), findsNothing);
    expect(_balance('31'), findsNothing);
    expect(find.text('账号 $_account'), findsNothing);
    expect(find.text('正在读取校园网余额…'), findsOneWidget);

    remote.requests.last.succeed(18);
    await tester.pumpAndSettle();
    expect(_balance('18'), findsOneWidget);
    expect(find.text('账号 $_otherAccount'), findsOneWidget);
    expect(find.text('账号 $_account'), findsNothing);
    expect(find.byKey(const Key('netfee_balance_change')), findsNothing);
  });
}

Finder _balance(String amount) => find.descendant(
  of: find.byKey(const Key('netfee_balance')),
  matching: find.text(amount),
);

Finder get _refreshPulse => find.descendant(
  of: find.byType(AppRefreshIndicator),
  matching: find.byType(AppLoadingPulse),
);

Future<({ProviderContainer container, _OfflineNetFeeSource remote})> _mount(
  WidgetTester tester,
) async {
  final remote = _OfflineNetFeeSource();
  final cache = _MemoryNetFeeCache();
  final container = ProviderContainer(overrides: [
    currentAccountProvider.overrideWith((ref) => _account),
    platformGuidProvider.overrideWith((ref) async {
      return ref.watch(currentAccountProvider) == _account ? _guid : _otherGuid;
    }),
    netFeeRemoteDataSourceProvider.overrideWithValue(remote),
    netFeeSummaryCacheProvider.overrideWithValue(cache),
    networkAccountProvider.overrideWith((ref) async {
      throw const NetworkServiceException(kNetworkServiceNeedGuid, needGuid: true);
    }),
    dataCenterRepositoryProvider.overrideWith((ref) async {
      throw StateError('离线测试不访问门户');
    }),
  ]);
  addTearDown(container.dispose);

  await container.read(platformGuidProvider.future);
  final key = container.read(netFeeSnapshotKeyProvider)!;
  await cache.write(
    _account,
    _guid,
    NetFeeSummary(
      source: NetFeeSource.wxLive,
      hasGuid: true,
      balance: 31,
      username: _account,
      records: [
        NetFeeRecord(
          payId: 7,
          feeType: '储值业务',
          businessType: '校园网',
          payMoney: 12.5,
          account: _account,
          paidAt: DateTime(2026, 1, 2, 3, 4, 5),
        ),
      ],
      fetchedAt: DateTime.now().subtract(const Duration(minutes: 1)),
      snapshotKey: key,
    ),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: NetFeeScreen()),
    ),
  );
  await tester.pump();
  return (container: container, remote: remote);
}

class _MemoryNetFeeCache implements NetFeeSummaryCache {
  final _snapshots = <(String, String?), NetFeeSummary>{};

  @override
  Future<NetFeeSummary?> read(String account, String? guid) async =>
      _snapshots[(account, guid)];

  @override
  Future<void> write(String account, String? guid, NetFeeSummary summary) async {
    // Keep only fields that survive the real cache's model round trip.
    _snapshots[(account, guid)] = NetFeeSummary.fromJson(summary.toJson())
        .copyWith(fetchedAt: summary.fetchedAt, snapshotKey: summary.snapshotKey);
  }
}

class _OfflineNetFeeSource extends Fake implements NetFeeRemoteDataSource {
  final requests = <_PendingBalance>[];

  @override
  Future<String> fetchEncUserId(String guid) async => switch (guid) {
    _guid => _account,
    _otherGuid => _otherAccount,
    _ => throw ArgumentError.value(guid),
  };

  @override
  Future<NetFeeAccount> fetchBalance(String enc) {
    final pending = _PendingBalance(enc);
    requests.add(pending);
    return pending.result.future;
  }

  @override
  Future<List<NetFeeRecord>> fetchRecords(
    String enc, {
    DateTime? from,
    DateTime? to,
  }) async => const [];
}

class _PendingBalance {
  _PendingBalance(this.account);

  final String account;
  final result = Completer<NetFeeAccount>();

  void succeed(double balance) =>
      result.complete(NetFeeAccount(balance: balance, username: account));
}
