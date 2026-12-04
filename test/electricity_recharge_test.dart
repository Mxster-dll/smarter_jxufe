import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_recharge_sheet.dart';
import 'package:smarter_jxufe/features/electricity/presentation/widgets/electricity_widgets.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.responses);

  final Map<String, String> responses;
  final List<RequestOptions> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    final response = responses.entries
        .where((entry) => options.uri.toString().contains(entry.key))
        .map((entry) => entry.value)
        .firstOrNull;
    return ResponseBody.fromString(
      response ?? '{}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('电费充值金额', () {
    test('显示整数或实际的小数位，不显示占位符', () {
      expect(electricityAmountText(18), '18');
      expect(electricityAmountText(18.50), '18.5');
      expect(electricityAmountText(18.05), '18.05');
    });

    test('接受有效金额并按分规整', () {
      expect(electricityRechargeAmountError('10'), isNull);
      expect(electricityRechargeAmountError('0.01'), isNull);
      expect(electricityNormalizeAmount(10.126), 10.13);
    });

    test('拒绝金额边界外或超过两位小数', () {
      expect(electricityRechargeAmountError('0'), isNotNull);
      expect(electricityRechargeAmountError('0.009'), isNotNull);
      expect(electricityRechargeAmountError('500.01'), isNotNull);
      expect(electricityRechargeAmountError('1.001'), isNotNull);
      expect(
        electricityRechargeAmountError('2', minAmount: 5),
        contains('最低充值'),
      );
    });
  });

  group('电费充值接口', () {
    test('渠道解析采用当前 API 的 dictKey/dictValue/memo 结构', () async {
      final adapter = _FakeAdapter({
        'findPayTypeList':
            '{"code":1,"result":[{"dictKey":"weixin","dictValue":"/pay/miniAppPay","memo":"微信支付"},{"dictKey":"card","dictValue":"/pay/cardPay","memo":"校园卡支付"}]}',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://wxcourse.jxufe.cn'))
        ..httpClientAdapter = adapter;
      final source = ElectricityRemoteDataSource(dio);

      final types = await source.fetchRechargeTypes();
      expect(types.map((type) => type.key), ['weixin', 'card']);
      expect(types.last.path, '/pay/cardPay');
      expect(types.last.name, '校园卡支付');
      expect(adapter.calls.single.method, 'POST');
      expect(adapter.calls.single.data, isA<Map>());
    });

    test('先用加密 userId POST 解出供电服务账号', () async {
      final adapter = _FakeAdapter({
        '/1585799510593/pay/account':
            '{"code":"E00","username":"SYNTHETIC_ACCOUNT","balance":"42.0"}',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://wxcourse.jxufe.cn'))
        ..httpClientAdapter = adapter;
      final source = ElectricityRemoteDataSource(dio);

      final account = await source.fetchRechargeAccount(
        const ElectricityRechargeIdentity(
          userId: 'SYNTHETIC_USER_ID',
          openId: 'SYNTHETIC_OPEN_ID',
        ),
      );

      expect(account, 'SYNTHETIC_ACCOUNT');
      final call = adapter.calls.single;
      expect(call.method, 'POST');
      expect(call.contentType, Headers.formUrlEncodedContentType);
      expect(call.data['username'], 'SYNTHETIC_USER_ID');
    });

    test('充值前按平台 userId 取服务端绑定房间及最低金额', () async {
      final adapter = _FakeAdapter({
        'findUserBindedRoom':
            '{"code":1,"success":true,"result":{"id":987,"longName":"示例校区 示例楼 101","min_money":15}}',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://wxcourse.jxufe.cn'))
        ..httpClientAdapter = adapter;
      final source = ElectricityRemoteDataSource(dio);

      final room = await source.fetchBoundRechargeRoom(
        username: 'SYNTHETIC_ACCOUNT',
        identity: const ElectricityRechargeIdentity(
          userId: 'SYNTHETIC_USER_ID',
          openId: 'SYNTHETIC_OPEN_ID',
        ),
      );

      expect(room.id, 987);
      expect(room.displayName, '示例校区 示例楼 101');
      expect(room.minAmount, 15);
      final call = adapter.calls.single;
      expect(call.method, 'GET');
      expect(call.queryParameters['username'], 'SYNTHETIC_ACCOUNT');
      expect(call.queryParameters['userId'], 'SYNTHETIC_USER_ID');
    });

    test('解析 openId 时保留 base64 加号', () async {
      final adapter = _FakeAdapter({
        'checkAppAuth':
            '{"code":200,"result":{"username":"SYNTHETIC_ENC","pageUrl":"/dfcz?openId=A+B%3D"}}',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://wxcourse.jxufe.cn'))
        ..httpClientAdapter = adapter;
      final source = ElectricityRemoteDataSource(dio);

      final identity = await source.fetchRechargeIdentity('SYNTHETIC-GUID');
      expect(identity, isA<ElectricityRechargeIdentity>());
      expect(identity.userId, 'SYNTHETIC_ENC');
      expect(identity.openId, 'A+B=');
    });

    test('校园卡请求只在确认服务端 success 后返回结果，不暴露身份字段', () async {
      final adapter = _FakeAdapter({
        '/pay/cardPay':
            '{"code":0,"success":true,"result":"{\\"remark\\":\\"已受理\\"}"}',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://wxcourse.jxufe.cn'))
        ..httpClientAdapter = adapter;
      final source = ElectricityRemoteDataSource(dio);
      const payType = ElectricityPayType(
        key: 'card',
        path: '/pay/cardPay',
        name: '校园卡支付',
      );

      final remark = await source.payByCampusCard(
        identity: const ElectricityRechargeIdentity(
          userId: 'SYNTHETIC_USER',
          openId: 'SYNTHETIC_OPENID',
        ),
        roomId: 123,
        amount: 10,
        payType: payType,
      );
      expect(remark, '已受理');
      final call = adapter.calls.single;
      expect(call.method, 'POST');
      expect(call.data['username'], 'SYNTHETIC_USER');
      expect(call.data['roomId'], 123);
      expect(call.data['money'], '10.00');
      expect(call.uri.path, '/electricity_charges/pay/cardPay');
    });

    test('拒绝非校园卡渠道，避免绕过微信支付 SDK', () async {
      final source = ElectricityRemoteDataSource(Dio());
      expect(
        () => source.payByCampusCard(
          identity: const ElectricityRechargeIdentity(
            userId: 'SYNTHETIC_USER',
            openId: 'SYNTHETIC_OPENID',
          ),
          roomId: 123,
          amount: 10,
          payType: const ElectricityPayType(
            key: 'weixin',
            path: '/pay/miniAppPay',
            name: '微信支付',
          ),
        ),
        throwsA(isA<ElectricityApiException>()),
      );
    });
  });

  testWidgets('充值明细显示备注或缺省标题，以及分钟级支付时间', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => Column(children: [
        elBuildRecordRow(context, const ChargingRecord(
          amountYuan: 18.5, payTypeName: '校园卡', remark: '示例充值',
        )),
        elBuildRecordRow(context, ChargingRecord(
          amountYuan: 20, payTypeName: '', remark: '',
          paidAt: DateTime(2026, 11, 3, 8, 4, 59),
        )),
      ]))),
    ));

    expect(find.text('示例充值'), findsOneWidget);
    expect(find.text('校园卡'), findsOneWidget);
    expect(find.text('电费充值'), findsOneWidget);
    expect(find.text('2026-11-03 08:04'), findsOneWidget);
  });

  testWidgets('充值面板默认校园卡，微信在没有原生能力时不可选', (tester) async {
    const card = ElectricityPayType(
      key: 'card',
      path: '/pay/cardPay',
      name: '校园卡支付',
    );
    const weixin = ElectricityPayType(
      key: 'weixin',
      path: '/pay/miniAppPay',
      name: '微信支付',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElectricityRechargeSheet(
            account: 'SYNTHETIC_ACCOUNT',
            room: '示例校区 · 示例楼 · 101',
            minAmount: 0.01,
            channels: ElectricityRechargeChannels.fromPayTypes([weixin, card]),
          ),
        ),
      ),
    );
    expect(find.text('微信支付（暂不可用）'), findsOneWidget);
    final payTypes = tester.widget<AppSegmentedControl<String>>(
      find.byType(AppSegmentedControl<String>),
    );
    expect(
      payTypes.segments.singleWhere((segment) => segment.value == 'weixin').enabled,
      isFalse,
    );
    expect(payTypes.selected, {'card'});
    expect(
      find.byKey(const Key('electricityRechargeContinue')),
      findsOneWidget,
    );
  });

  testWidgets('房间最低金额禁用较低档位且不擅自提高默认金额', (tester) async {
    const card = ElectricityPayType(
      key: 'card', path: '/pay/cardPay', name: '校园卡支付',
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ElectricityRechargeSheet(
        account: 'SYNTHETIC_ACCOUNT',
        room: '校方绑定房间 #987',
        minAmount: 15,
        channels: ElectricityRechargeChannels.fromPayTypes([card]),
      )),
    ));
    final amounts = tester.widget<AppSegmentedControl<double>>(
      find.byType(AppSegmentedControl<double>),
    );
    expect(amounts.selected, isEmpty);
    expect(amounts.segments.where((entry) => entry.enabled).map((entry) => entry.value),
        [20, 50, 100, 200, 500]);
    final continueButton = find.byKey(const Key('electricityRechargeContinue'));
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    await tester.tap(find.byKey(const Key('electricityRechargeAmount20')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNotNull);
  });

  testWidgets('渠道地址不符或重复时不进入校园卡确认', (tester) async {
    const card = ElectricityPayType(
      key: 'card', path: '/pay/cardPay', name: '校园卡支付',
    );
    const unexpected = ElectricityPayType(
      key: 'card', path: '/pay/unexpected', name: '校园卡支付',
    );
    for (final types in [[unexpected], [card, card]]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElectricityRechargeSheet(
              account: 'SYNTHETIC_ACCOUNT',
              room: '示例校区 · 示例楼 · 101',
              minAmount: 0.01,
              channels: ElectricityRechargeChannels.fromPayTypes(types),
            ),
          ),
        ),
      );
      expect(find.text('校园卡支付（暂不可用）'), findsOneWidget);
      final payTypes = tester.widget<AppSegmentedControl<String>>(
        find.byType(AppSegmentedControl<String>),
      );
      expect(payTypes.segments.single.enabled, isFalse);
      expect(payTypes.selected, isEmpty);
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('electricityRechargeContinue')),
      );
      expect(button.onPressed, isNull);
    }
  });
}
