import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/electricity_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';

void main() {
  test('electricity selected-room records retry rejects a changed local room', () async {
    final data = await Directory.systemTemp.createTemp('sjxufe-electricity-detail-');
    addTearDown(() => data.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
    await (await kernel.accountRepository()).saveAccount(
      const Account(cardNumber: _account, password: 'Test123456'),
    );
    await kernel.setCurrentAccount(_account);
    final adapter = _ElectricityDetailAdapter();
    kernel.wxCourseDio.httpClientAdapter = adapter;

    Future<CliCommandResult> run(List<String> args) => ElectricityCommand().run(
      CliRunContext(
        kernel: kernel,
        options: parseCliArgs(args),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    final selected = await run([
      'electricity', 'select', '1', '2', '3', '4', '--with-room-reading',
    ]);
    final query = selected.data['query'] as Map;
    expect(query['status'], 'ok');
    expect(query['balance'], containsPair('value', '18.0'));
    expect(query['recordsStatus'], 'error');
    expect(query['records'], isNull);
    final retry = query['recordsRetry'] as Map;
    final argv = List<String>.from(retry['argv'] as List);
    expect(argv, ['electricity', 'records', '--expect-room', '4']);
    expect(retry['sameAccountRequired'], isTrue);
    expect(selected.human, contains(argv.join(' ')));
    expect(selected.human, isNot(contains(_account)));
    expect(jsonEncode(selected.data), isNot(contains(_account)));

    adapter.requests.clear();
    final screen = await run(['electricity', 'screen', '--account', _account]);
    expect(screen.data['balanceCard'], containsPair('value', '18.0'));
    expect(screen.data['rechargeOptionsAction'], {
      'label': '查看充值表单',
      'argv': ['electricity', 'recharge-options', 'form'],
      'readOnly': true,
      'sameAccountRequired': true,
    });
    expect(adapter.requests.map((request) => request.uri.pathSegments.last), [
      'findRoomBalance',
      'findRoomChargesRecord',
    ]);

    adapter.requests.clear();
    adapter.failRecords = false;
    final result = await run(argv);
    expect(result.data['roomSource'], 'local');
    expect(result.data['roomId'], 4);
    expect(result.data['total'], 1);
    expect(result.data['records'], [containsPair('amountYuan', 18.5)]);
    expect(adapter.requests.map((request) => request.uri.pathSegments.last), [
      'findRoomChargesRecord',
    ]);
    final form = adapter.requests.single.data as FormData;
    expect(Map.fromEntries(form.fields), {
      'username': _account, 'roomId': '4', 'pageNum': '1', 'pageSize': '20',
    });

    final remembered = (await kernel.electricityBinding(_account))!;
    final binding = await kernel.box('electricityBinding');
    await binding.put(_account, jsonEncode({...remembered.toJson(), 'roomId': 5}));
    adapter.requests.clear();
    await expectLater(
      run(argv),
      throwsA(isA<CliException>().having(
        (error) => error.details, 'details', containsPair('reason', 'room_changed'),
      )),
    );
    await expectLater(
      run(['electricity', 'records', '4']),
      throwsA(isA<CliUsageException>()),
    );
    expect(adapter.requests, isEmpty);
  });
}

class _ElectricityDetailAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool failRecords = true;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final action = options.uri.pathSegments.last;
    final Object result = switch (action) {
      'findCampusList' => [{'id': 1, 'campus': '示例校区'}],
      'findBuildingList' => [{'id': 2, 'name': '示例楼栋'}],
      'findFloorListByBuilding' => [{'id': 3, 'name': '示例楼层'}],
      'findRoomListByFloor' => [{'id': 4, 'name': '示例房间', 'roomManuCode': 'A004'}],
      'findRoomBalance' => {'roomNo': 'A004', 'balance': '18.0', 'unit': 'kWh'},
      'findRoomChargesRecord' => {
        'allCount': 1,
        'data': [{'money': 1850, 'payTypeName': '校园卡'}],
      },
      _ => throw StateError('Unexpected electricity action: $action'),
    };
    final body = action == 'findRoomChargesRecord' && failRecords
        ? {'code': -1, 'message': '示例查询失败'}
        : {'code': 1, 'result': result};
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}
