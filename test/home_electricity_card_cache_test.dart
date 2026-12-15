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
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/home/data/providers/electricity_card_state.dart';
import 'package:smarter_jxufe/features/home/presentation/dashboard_metrics.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_usage_card_provider.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _secondAccount = '2202500002';
const _thirdAccount = '2202500003';
const _bindingBoxName = 'electricityBinding';

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = await Directory.systemTemp.createTemp('home_electricity_card_cache');
    Hive.init(hiveDir.path);
    await Hive.openBox<String>(_bindingBoxName);
    await Hive.openBox<String>('electricityBalanceCardCache');
  });

  tearDownAll(() {
    // Widget test teardown can hang while closing Hive; remove the synthetic
    // temp directory if the open box no longer holds its files.
    if (hiveDir.existsSync()) {
      try {
        hiveDir.deleteSync(recursive: true);
      } catch (_) {
        // Windows may keep an open box locked until the test process exits.
      }
    }
  });

  test('首页和 CLI 内核将损坏的宿舍记忆识别为没有有效绑定', () async {
    final box = Hive.box<String>(_bindingBoxName);
    await box.put(_thirdAccount, '{');
    addTearDown(() => box.delete(_thirdAccount));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = dashboardElectricityBindingProvider(_thirdAccount);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);

    expect(await AppKernel.instance.electricityBinding(_thirdAccount), isNull);
    expect(await container.read(provider.future), isNull);
  });

  testWidgets(
    '远端成功后重建首页仍先展示缓存，挂起更新时保留余额并显示轻量加载',
    (tester) async {
      const record = RoomBindingRecord(
        campusId: 1,
        buildingId: 2,
        floorId: 3,
        roomId: 4321,
        campusName: '合成校区',
        buildingName: '合成楼栋',
        floorName: '合成楼层',
        roomName: '合成房间',
      );
      await tester.runAsync(() async {
        await Hive.box<String>(_bindingBoxName).put(
          _account,
          _encodeBinding(record),
        );
      });

      final firstRemote = _ControlledElectricitySource();
      final firstContainer = _container(firstRemote);
      await tester.pumpWidget(_app(firstContainer));
      await _pumpUntil(tester, () => firstRemote.requests.isNotEmpty);
      firstRemote.requests.single.complete(
        const ElectricityBalance(roomNo: '4321', balance: '18.0', unit: 'kWh'),
      );
      await _pumpUntil(
        tester,
        () => firstContainer.read(electricityCardStateProvider).balance == '18.0' &&
            !firstContainer.read(electricityCardStateProvider).loading,
      );
      expect(_electricityBalance(tester, '18.0'), findsOneWidget);

      // A fresh provider container and widget tree simulate a later home visit;
      // the Hive directory remains the same while the remote refresh is held.
      await tester.pumpWidget(const SizedBox.shrink());
      firstContainer.dispose();
      final nextRemote = _ControlledElectricitySource();
      final nextContainer = _container(nextRemote);
      await tester.pumpWidget(_app(nextContainer));
      await _pumpUntil(tester, () => nextRemote.requests.isNotEmpty);

      expect(_electricityBalance(tester, '18.0'), findsOneWidget);
      expect(_electricityPulse, findsOneWidget);

      nextRemote.requests.single.complete(
        const ElectricityBalance(roomNo: '4321', balance: '18.0', unit: 'kWh'),
      );
      await _pumpUntil(tester, () => _electricityPulse.evaluate().isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      nextContainer.dispose();
    },
  );

  testWidgets('刷新失败时首页保留缓存余额并明确标记缓存来源', (tester) async {
    await _primeElectricityCard(tester, account: _account, roomId: 4321, balance: '26.0');
    await _saveBinding(tester, _account, _binding(roomId: 4321));

    final remote = _ControlledElectricitySource();
    final container = _container(remote);
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container));
    await _pumpUntil(tester, () => remote.requests.isNotEmpty);

    remote.requests.single.completeError(StateError('合成离线故障'));
    await _pumpUntil(
      tester,
      () => _cardText(tester, '更新失败，当前显示缓存电量').evaluate().isNotEmpty,
    );

    expect(_electricityBalance(tester, '26.0'), findsOneWidget);
    expect(_cardText(tester, '更新失败，当前显示缓存电量'), findsOneWidget);
    expect(_electricityPulse, findsNothing);
  });

  testWidgets('切换账号或更换绑定房间时不展示前一身份的缓存余额', (tester) async {
    await _primeElectricityCard(
      tester, account: _secondAccount, roomId: 4321, balance: '41.0',
    );
    await _saveBinding(tester, _secondAccount, _binding(roomId: 4321));
    await _saveBinding(tester, _thirdAccount, _binding(roomId: 4321));

    final otherAccountRemote = _ControlledElectricitySource();
    final otherAccountContainer = _container(
      otherAccountRemote,
      account: _thirdAccount,
    );
    await tester.pumpWidget(_app(otherAccountContainer));
    await _pumpUntil(tester, () => otherAccountRemote.requests.isNotEmpty);
    expect(otherAccountRemote.requests.single.roomId, 4321);
    expect(_electricityBalance(tester, '41.0'), findsNothing);
    expect(_electricityPulse, findsOneWidget);

    otherAccountRemote.requests.single.complete(
      const ElectricityBalance(roomNo: '4321', balance: '52.0', unit: 'kWh'),
    );
    await _pumpUntil(tester, () => _electricityBalance(tester, '52.0').evaluate().isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    otherAccountContainer.dispose();

    await _primeElectricityCard(
      tester, account: _thirdAccount, roomId: 4321, balance: '52.0',
    );
    await _saveBinding(tester, _thirdAccount, _binding(roomId: 4321));
    await _saveBinding(tester, _thirdAccount, _binding(roomId: 8765));
    final otherRoomRemote = _ControlledElectricitySource();
    final otherRoomContainer = _container(otherRoomRemote, account: _thirdAccount);
    await tester.pumpWidget(_app(otherRoomContainer));
    await _pumpUntil(tester, () => otherRoomRemote.requests.isNotEmpty);

    expect(otherRoomRemote.requests.single.roomId, 8765);
    expect(_electricityBalance(tester, '52.0'), findsNothing);
    expect(_electricityPulse, findsOneWidget);

    otherRoomRemote.requests.single.complete(
      const ElectricityBalance(roomNo: '8765', balance: '35.0', unit: 'kWh'),
    );
    await _pumpUntil(tester, () => _electricityBalance(tester, '35.0').evaluate().isNotEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    otherRoomContainer.dispose();
  });

  testWidgets('同房间同单位余额变化提示差额，同值刷新不提示变化', (tester) async {
    await _primeElectricityCard(tester, account: _account, roomId: 5432, balance: '20.0');
    await _saveBinding(tester, _account, _binding(roomId: 5432));

    final decreasedRemote = _ControlledElectricitySource();
    final decreasedContainer = _container(decreasedRemote);
    await tester.pumpWidget(_app(decreasedContainer));
    await _pumpUntil(tester, () => decreasedRemote.requests.isNotEmpty);
    decreasedRemote.requests.single.complete(
      const ElectricityBalance(roomNo: '5432', balance: '17.5', unit: 'kWh'),
    );
    await _pumpUntil(
      tester,
      () => decreasedContainer.read(electricityCardStateProvider).balance == '17.5',
    );

    final decreasedState = decreasedContainer.read(electricityCardStateProvider);
    expect(
      decreasedState.balance,
      '17.5',
      reason: 'loading=${decreasedState.loading}, failed=${decreasedState.failed}, '
          'error=${decreasedState.error}, remoteRequests=${decreasedRemote.requests.length}',
    );

    expect(_electricityBalance(tester, '17.5'), findsOneWidget);
    expect(_cardText(tester, '较上次减少 2.5 kWh'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    decreasedContainer.dispose();

    final sameRemote = _ControlledElectricitySource();
    final sameContainer = _container(sameRemote);
    await tester.pumpWidget(_app(sameContainer));
    await _pumpUntil(tester, () => sameRemote.requests.isNotEmpty);
    sameRemote.requests.single.complete(
      const ElectricityBalance(roomNo: '5432', balance: '17.5', unit: 'kWh'),
    );
    await _pumpUntil(
      tester,
      () => _cardText(tester, '更新于').evaluate().isNotEmpty,
    );

    expect(_electricityBalance(tester, '17.5'), findsOneWidget);
    expect(_cardText(tester, '较上次减少 2.5 kWh'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    sameContainer.dispose();
  });
}

Future<void> _primeElectricityCard(
  WidgetTester tester, {
  required String account,
  required int roomId,
  required String balance,
}) async {
  await _saveBinding(tester, account, _binding(roomId: roomId));
  final remote = _ControlledElectricitySource();
  final container = _container(remote, account: account);
  await tester.pumpWidget(_app(container));
  await _pumpUntil(tester, () => remote.requests.isNotEmpty);
  expect(remote.requests.single.roomId, roomId);
  remote.requests.single.complete(
    ElectricityBalance(roomNo: '$roomId', balance: balance, unit: 'kWh'),
  );
  await _pumpUntil(tester, () => _electricityBalance(tester, balance).evaluate().isNotEmpty);
  await tester.pumpWidget(const SizedBox.shrink());
  container.dispose();
}

RoomBindingRecord _binding({required int roomId}) => RoomBindingRecord(
  campusId: 1,
  buildingId: 2,
  floorId: 3,
  roomId: roomId,
  campusName: '合成校区',
  buildingName: '合成楼栋',
  floorName: '合成楼层',
  roomName: '合成房间$roomId',
);

Future<void> _saveBinding(
  WidgetTester tester,
  String account,
  RoomBindingRecord record,
) async {
  await tester.runAsync(() async {
    await Hive.box<String>(_bindingBoxName).put(account, _encodeBinding(record));
  });
}

String _encodeBinding(RoomBindingRecord record) =>
    '{"campusId":${record.campusId},"buildingId":${record.buildingId},'
    '"floorId":${record.floorId},"roomId":${record.roomId},'
    '"campusName":"${record.campusName}","buildingName":"${record.buildingName}",'
    '"floorName":"${record.floorName}","roomName":"${record.roomName}"}';

ProviderContainer _container(
  _ControlledElectricitySource remote, {
  String account = _account,
}) =>
    ProviderContainer(
      overrides: [
        currentAccountProvider.overrideWith((ref) => account),
        electricityRemoteDataSourceProvider.overrideWithValue(remote),
        dashboardVolunteerHoursProvider.overrideWith(
          (ref) async => volunteerHoursStats(const [], xn: 2026),
        ),
        netFeeCachedSummaryProvider.overrideWith((ref) async => null),
        netFeeSummaryProvider.overrideWith(
          (ref) async => const NetFeeSummary(
            source: NetFeeSource.wxLive,
            hasGuid: true,
            balance: 12.5,
          ),
        ),
        platformGuidProvider.overrideWith((ref) => 'synthetic-electricity-guid'),
        networkAccountProvider.overrideWith((ref) async => _syntheticNetworkAccount),
        networkUsageCardStateProvider.overrideWith(
          (ref) => const NetworkUsageCardState.fixture(useFlow: 3072),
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

Widget _app(ProviderContainer container) => UncontrolledProviderScope(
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
);

Finder _electricityBalance(WidgetTester tester, String value) =>
    find.descendant(
      of: find.byKey(const Key('dashElectricityCard')),
      matching: find.text(value),
    );

Finder _cardText(WidgetTester tester, String text) => find.descendant(
  of: find.byKey(const Key('dashElectricityCard')),
  matching: find.textContaining(text),
);

Finder get _electricityPulse => find.descendant(
  of: find.byKey(const Key('dashElectricityCard')),
  matching: find.byType(AppLoadingPulse),
);

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 40 && !condition(); attempt++) {
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    });
  }
  await tester.pump();
}

final _syntheticNetworkAccount = NetworkAccount.fromUserJson({
  'userName': _account,
  'useFlow': 3072,
  'useTime': 125,
  'userGroup': {'payStyle': 3, 'userGroupName': '包月'},
  'serviceDefault': {'defaultName': '合成校园网套餐'},
});

class _ControlledElectricitySource extends Fake
    implements ElectricityRemoteDataSource {
  final requests = <_PendingBalance>[];

  @override
  Future<ElectricityBalance> fetchBalance({
    required String username,
    required int roomId,
  }) {
    final pending = _PendingBalance(username, roomId);
    requests.add(pending);
    return pending.result.future;
  }
}

class _PendingBalance {
  _PendingBalance(this.username, this.roomId);

  final String username;
  final int roomId;
  final result = Completer<ElectricityBalance>();

  void complete(ElectricityBalance balance) => result.complete(balance);

  void completeError(Object error) => result.completeError(error);
}

class _EmptyHomeworkRepository extends Fake implements ChaoxingRepository {
  @override
  Future<ChaoxingSnapshot?> cached() async => ChaoxingSnapshot.empty;
}
