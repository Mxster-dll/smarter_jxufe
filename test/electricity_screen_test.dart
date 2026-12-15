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
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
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

  testWidgets('校方未绑定时仍显示本机记住房间，点击绑定后才写入', (tester) async {
    final remote = _ControlledSource()..rechargeBindingMissing = true;
    await _openScreen(tester, remote, guid: 'synthetic-guid');
    expect(find.text(_room.display), findsOneWidget);
    expect(find.text('绑定该宿舍并查询'), findsOneWidget);
    expect(remote.boundTargets, isEmpty);
    expect(remote.balanceTargets, isEmpty);

    await tester.tap(find.text('绑定该宿舍并查询'));
    await tester.pump();
    expect(remote.boundTargets, [(_account, 4)]);
    expect(remote.balanceTargets, [(_account, 987)]);
    remote.history.single.complete((const <ChargingRecord>[], 0));
    await tester.pumpAndSettle();
    expect(find.text('18.0'), findsOneWidget);
  });

  testWidgets('平台账号不匹配时不查询或绑定他人宿舍', (tester) async {
    final remote = _ControlledSource()..rechargeAccount = '2202500002';
    await _openScreen(tester, remote, guid: 'synthetic-guid');
    expect(find.text('当前微信平台标识与所选账号不一致。'), findsOneWidget);
    expect(find.text('绑定该宿舍并查询'), findsNothing);
    expect(remote.balanceTargets, isEmpty);
    expect(remote.boundTargets, isEmpty);
  });

  testWidgets('校园卡充值已受理后，余额失败仍可独立查看与重试同房记录', (tester) async {
    final remote = _ControlledSource();
    await _openScreen(tester, remote, guid: 'synthetic-guid');
    remote.history.single.complete((const <ChargingRecord>[], 0));
    await tester.pumpAndSettle();

    await tester.tap(find.text('充值电费'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('electricityRechargeContinue')));
    await tester.pumpAndSettle();
    remote.balanceFailed = true;
    await tester.tap(find.byKey(const Key('electricityCardPayConfirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('示例校园卡充值已受理'), findsOneWidget);
    expect(find.text('示例电量查询失败'), findsOneWidget);
    expect(find.text('正在查询充值记录…'), findsOneWidget);
    expect(remote.recordTargets, [(_account, 987), (_account, 987)]);

    remote.history.last.completeError(const ElectricityApiException(-1, '示例记录读取失败'));
    await tester.pump();
    expect(find.text('未能查询充值记录'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    remote.history.last.complete(([const ChargingRecord(
      amountYuan: 10, payTypeName: '校园卡', remark: '示例到账',
    )], 1));
    await tester.pumpAndSettle();

    expect(find.text('示例到账'), findsOneWidget);
    expect(find.text('示例电量查询失败'), findsOneWidget);
    expect(remote.recordTargets.last, (_account, 987));
    expect(remote.balanceTargets, [(_account, 987), (_account, 987)]);
    expect(remote.paymentRooms, [987]);
  });

  testWidgets('充值记录使用共享标题、详情与金额文案', (tester) async {
    final remote = _ControlledSource();
    await _openScreen(tester, remote);
    remote.history.single.complete(([ChargingRecord(
      amountYuan: 18.5,
      payTypeName: '校园卡',
      remark: '示例充值',
      paidAt: DateTime(2026, 11, 3, 8, 4, 59),
    )], 1));
    await tester.pumpAndSettle();

    expect(find.text('示例充值'), findsOneWidget);
    expect(find.text('校园卡 · 2026-11-03 08:04'), findsOneWidget);
    expect(find.text('+18.50 元'), findsOneWidget);
  });

  testWidgets('选房只显示有可选房间的楼层，读取失败时不报无房', (tester) async {
    final remote = _ControlledSource();
    await _openScreen(tester, remote);
    remote.history.single.complete((const <ChargingRecord>[], 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_room.display).first);
    await tester.pumpAndSettle();

    Future<void> pickBuilding() async {
      await tester.tap(find.text('点击选择楼栋'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('合成楼栋').last);
      await tester.pumpAndSettle();
    }

    remote.roomDirectoryFailed = true;
    await pickBuilding();
    expect(find.text('无法读取完整的宿舍目录，请稍后重试。'), findsOneWidget);
    await tester.tap(find.text('点击选择房间'));
    await tester.pumpAndSettle();
    expect(find.text('该楼栋暂无房间数据'), findsNothing);

    remote.roomDirectoryFailed = false;
    await tester.tap(find.text('合成楼栋').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('合成楼栋').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('点击选择房间'));
    await tester.pumpAndSettle();
    expect(find.text('选择房间'), findsOneWidget);
    expect(find.text('房号按楼层聚合'), findsOneWidget);
    expect(find.text('备用楼层'), findsOneWidget);
    expect(find.text('备用房间'), findsOneWidget);
    expect(find.text('空楼层'), findsNothing);
  });
}

Future<void> _openScreen(
  WidgetTester tester, _ControlledSource remote, {String? guid}
) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentAccountProvider.overrideWith((ref) => _account),
      platformGuidProvider.overrideWith((ref) async => guid),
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
  final boundTargets = <(String, int)>[];
  final paymentRooms = <int>[];
  bool balanceFailed = false;
  bool roomDirectoryFailed = false;
  bool rechargeBindingMissing = false;
  String rechargeAccount = _account;

  @override
  Future<ElectricityRechargeIdentity> fetchRechargeIdentity(String guid) async =>
      const ElectricityRechargeIdentity(userId: 'synthetic-user', openId: 'synthetic-open');

  @override
  Future<String> fetchRechargeAccount(ElectricityRechargeIdentity identity) async => rechargeAccount;

  @override
  Future<List<ElectricityPayType>> fetchRechargeTypes() async => const [
    ElectricityPayType(key: 'card', path: '/pay/cardPay', name: '校园卡'),
  ];

  @override
  Future<String?> payByCampusCard({
    required ElectricityRechargeIdentity identity,
    required int roomId,
    required double amount,
    required ElectricityPayType payType,
    void Function()? beforeSubmit,
  }) async {
    beforeSubmit?.call();
    paymentRooms.add(roomId);
    return '示例校园卡充值已受理';
  }

  @override
  Future<ElectricityBoundRechargeRoom> fetchBoundRechargeRoom({
    required String username,
    required ElectricityRechargeIdentity identity,
  }) async {
    if (rechargeBindingMissing) {
      throw const ElectricityApiException(-1, '校方未绑定该房间');
    }
    return const ElectricityBoundRechargeRoom(id: 987, displayName: '合成房间', minAmount: 1);
  }

  @override
  Future<void> bindRoom({
    required String username,
    required int roomId,
    void Function()? beforeSend,
  }) async {
    beforeSend?.call();
    boundTargets.add((username, roomId));
    rechargeBindingMissing = false;
  }

  @override
  Future<List<RoomNode>> fetchCampusList() async =>
      const [RoomNode(id: 1, name: '合成校区')];

  @override
  Future<List<RoomNode>> fetchBuildings(int campusId) async =>
      const [RoomNode(id: 2, name: '合成楼栋')];

  @override
  Future<List<FloorGroup>> fetchRoomsGroupedByFloor(int buildingId) async {
    if (roomDirectoryFailed) throw const ElectricityDirectoryResponseException();
    return const [
      FloorGroup(floorId: 3, floorName: '空楼层', rooms: []),
      FloorGroup(floorId: 5, floorName: '备用楼层', rooms: [
        RoomNode(id: 6, name: '备用房间'),
      ]),
    ];
  }

  @override
  Future<ElectricityBalance> fetchBalance({
    required String username,
    required int roomId,
  }) async {
    balanceTargets.add((username, roomId));
    if (balanceFailed) throw const ElectricityApiException(-1, '示例电量查询失败');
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
