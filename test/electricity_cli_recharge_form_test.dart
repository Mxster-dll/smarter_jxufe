import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/electricity_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_recharge_sheet.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _card = {'dictKey': 'card', 'dictValue': '/pay/cardPay', 'memo': '校园卡'};
const _weixin = {'dictKey': 'weixin', 'dictValue': '/pay/miniAppPay', 'memo': '微信'};

void main() {
  test('electricity recharge-options form reads the initial continue state', () async {
    final data = await Directory.systemTemp.createTemp('sjxufe-electricity-form-');
    addTearDown(() => data.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: _account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(_account);
    expect(await kernel.setPlatformGuid('00000000-0000-4000-8000-000000000001'), isTrue);

    final adapter = _RechargeFormAdapter();
    kernel.wxCourseDio.httpClientAdapter = adapter;

    Future<CliCommandResult> options({required bool form}) => ElectricityCommand().run(
      CliRunContext(
        kernel: kernel,
        options: CliOptions(
          flags: const {},
          positionals: ['electricity', 'recharge-options', if (form) 'form'],
        ),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    expect((await options(form: false)).data.containsKey('form'), isFalse);
    for (final (minimum, channels, status) in [
      (10, [_card], 'ready'),
      (15, [_card], 'amount_required'),
      (501, [_card], 'amount_unavailable'),
      (10, [_weixin], 'no_available_campus_card'),
      (10, [_card, _card], 'no_available_campus_card'),
      (10, <Map<String, String>>[], 'no_channels'),
    ]) {
      adapter.minimum = minimum;
      adapter.channels = channels;
      adapter.actions.clear();
      final result = await options(form: true);
      final form = result.data['form'] as Map;
      expect(form['status'], status);
      expect(form['continueEnabled'], status == 'ready');
      expect(result.human, contains(form['message']));
      expect(adapter.actions, [
        'checkAppAuth', 'account', 'findUserBindedRoom', 'findPayTypeList',
      ]);
    }
  });

  testWidgets('other amount must be valid before Continue enables', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ElectricityRechargeSheet(
        account: _account,
        room: '示例房间',
        minAmount: 15,
        channels: ElectricityRechargeChannels.fromPayTypes(const [
          ElectricityPayType(key: 'card', path: '/pay/cardPay', name: '校园卡'),
        ]),
      )),
    ));
    final button = find.byKey(const Key('electricityRechargeContinue'));
    final input = find.byKey(const Key('electricityRechargeCustom'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    for (final (amount, enabled) in [('15.000', false), ('15.01', true)]) {
      await tester.enterText(input, amount);
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed != null, enabled);
    }
  });
}

class _RechargeFormAdapter implements HttpClientAdapter {
  int minimum = 10;
  List<Map<String, String>> channels = [_card];
  final actions = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final action = options.uri.pathSegments.last;
    actions.add(action);
    final body = switch (action) {
      'checkAppAuth' => {'code': 200, 'result': {
        'username': 'SYNTHETIC_ENCRYPTED_ID', 'pageUrl': '/dfcz?openId=SYNTHETIC_OPEN_ID',
      }},
      'account' => {'code': 'E00', 'username': _account},
      'findUserBindedRoom' => {'success': true, 'result': {
        'id': 987, 'longName': '示例房间', 'min_money': minimum,
      }},
      'findPayTypeList' => {'code': 1, 'result': channels},
      _ => throw StateError('Unexpected electricity action: $action'),
    };
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}
