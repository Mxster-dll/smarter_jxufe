import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_screen.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _room = RoomBindingRecord(
  campusId: 1, buildingId: 2, floorId: 3, roomId: 4,
  campusName: '合成校区', buildingName: '合成楼栋',
  floorName: '合成楼层', roomName: '合成房间',
);

void main() {
  late Directory dir;
  late AppKernel kernel;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('electricity_screen_test');
    kernel = await AppKernel.open(dataDir: dir.path);
    final box = await Hive.openBox<String>('electricityBinding');
    await box.put(_account, jsonEncode(_room.toJson()));
  });

  tearDown(() async {
    await kernel.close();
    await dir.delete(recursive: true);
  });

  testWidgets('充值记录失败可单独重试，只有成功才显示空态，换房丢弃旧结果', (tester) async {
    final remote = _ControlledSource();
    await _openScreen(tester, remote);
    expect(remote.balanceTargets, [(_account, 4)],
        reason: '进入详情页时应自动查询本机记住的宿舍');
    expect(find.text('剩余电量'), findsOneWidget);
    expect(find.text('18.0'), findsOneWidget);
    expect(find.text('kWh'), findsOneWidget);
    expect(find.text('充值电费'), findsOneWidget);
    expect(remote.recordTargets, [(_account, 4)]);
    expect(find.text('暂无充值记录'), findsNothing);

    remote.history.single.completeError(
      const ElectricityApiException(-1, '合成记录查询失败'),
    );
    await tester.pump();
    expect(find.text('18.0'), findsOneWidget);
    expect(find.text('未能查询充值记录'), findsOneWidget);
    expect(find.text('暂无充值记录'), findsNothing);

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(remote.recordTargets, [(_account, 4), (_account, 4)]);
    expect(remote.balanceTargets, [(_account, 4)]);
    expect(find.text('暂无充值记录'), findsNothing);
    remote.history.last.complete((const <ChargingRecord>[], 0));
    await tester.pump();
    expect(find.text('18.0'), findsOneWidget);
    expect(find.text('未能查询充值记录'), findsNothing);
    expect(find.text('暂无充值记录'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopenedRemote = _ControlledSource();
    await _openScreen(tester, reopenedRemote);
    expect(reopenedRemote.recordTargets, [(_account, 4)]);

    await tester.tap(find.text(_room.display).first);
    await tester.pumpAndSettle();
    expect(find.text('更换宿舍'), findsOneWidget);
    reopenedRemote.history.single.complete((const [ChargingRecord(
      amountYuan: 20, payTypeName: '', remark: '上一间房的记录', paidAt: null,
    )], 1));
    await tester.pumpAndSettle();
    expect(find.text('上一间房的记录'), findsNothing);
    expect(find.text('充值记录'), findsNothing);
  });
}

Future<void> _openScreen(WidgetTester tester, _ControlledSource remote) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentAccountProvider.overrideWith((ref) => _account),
      platformGuidProvider.overrideWith((ref) async => null),
      electricityRemoteDataSourceProvider.overrideWithValue(remote),
      myCampusStoreProvider.overrideWith((ref) => MyCampusStore()),
    ],
    child: const MaterialApp(home: ElectricityScreen()),
  ));
  await tester.pump();
}

class _ControlledSource extends ElectricityRemoteDataSource {
  _ControlledSource() : super(Dio());

  final balanceTargets = <(String, int)>[];
  final recordTargets = <(String, int)>[];
  final history = <Completer<(List<ChargingRecord>, int)>>[];

  @override
  Future<List<RoomNode>> fetchCampusList() async =>
      const [RoomNode(id: 1, name: '合成校区')];

  @override
  Future<List<RoomNode>> fetchBuildings(int campusId) async =>
      const [RoomNode(id: 2, name: '合成楼栋')];

  @override
  Future<ElectricityBalance> fetchBalance({
    required String username,
    required int roomId,
  }) async {
    balanceTargets.add((username, roomId));
    return const ElectricityBalance(roomNo: '4', balance: '18.0', unit: 'kWh');
  }

  @override
  Future<(List<ChargingRecord>, int)> fetchChargingRecords({
    required String username,
    required int roomId,
    int pageNum = 1,
    int pageSize = defaultElectricityChargingRecordsPageSize,
  }) {
    recordTargets.add((username, roomId));
    final pending = Completer<(List<ChargingRecord>, int)>();
    history.add(pending);
    return pending.future;
  }
}
