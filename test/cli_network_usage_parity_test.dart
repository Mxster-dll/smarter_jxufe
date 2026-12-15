import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/network_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_account_services.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('plans distinguishes same-name tariffs by their institution ID', () async {
    final result = await NetworkCommand().run(CliRunContext(
      kernel: _TariffKernel(),
      options: parseCliArgs(['network', 'plans']),
      verbose: false,
      diagnostics: StringBuffer(),
    ));

    expect(result.data['items'], [
      for (final id in ['00101', '00102'])
        {'id': id, 'name': '示例套餐', 'description': '相同说明', 'selectable': false},
    ]);
    expect(result.human, contains('资费 00101'));
    expect(result.human, contains('资费 00102'));
  });

  test('services retains the GUI entries when the card is unavailable', () async {
    final kernel = _UsageKernel();
    final card = await kernel.human('services');
    expect(card, contains('账号状态：正常'));
    expect(card, contains('余额 42.50 元'));
    expect(card, contains('当前套餐：测试套餐'));
    expect(card, contains('计费周期：自 2026-12-01 起'));
    kernel.failRefresh = true;
    final failed = await kernel.human('services');
    expect(failed, contains('校园网服务请求失败'));
    expect(failed, isNot(contains('测试套餐')));
    for (final text in [card, failed]) {
      for (final entry in NetworkAccountServiceEntry.values) {
        expect(text, contains(entry.title));
        expect(text, contains(entry.description));
      }
      expect(text, contains('绑定运营商账号（不可用）'));
      expect(text, contains('sjxufe network status-options'));
      expect(text, contains('sjxufe network package-options'));
      expect(text, isNot(contains('synthetic-')));
    }
    expect(kernel.overviewReads, 2);
  });

  test('individual device lists use the same redacted rows as the GUI sections', () async {
    final kernel = _UsageKernel();
    expect(await kernel.human('sessions'), '当前在线\n$networkNoOnlineDevicesText');
    expect(await kernel.human('devices'), '已绑定设备\n$networkNoBoundDevicesText');
    kernel.online.add(NetworkOnlineSession.fromJson({
      'terminalType': '#PC', 'loginTime': '09:05', 'ip': 'synthetic-ip',
      'mac': 'synthetic-mac', 'sessionId': 'synthetic-id',
    }));
    kernel.bound.add(NetworkDevice.fromRow([
      '0', 'synthetic-mac', '#移动终端', '11:15', 'synthetic-ip',
    ]));
    final sessions = await kernel.human('sessions');
    final devices = await kernel.human('devices');
    expect(sessions, contains('PC · 在线\n    上线 09:05'));
    expect(devices, contains('移动终端 · 离线\n    最近登录 11:15'));
    expect(sessions, isNot(contains('synthetic-')));
    expect(devices, isNot(contains('synthetic-')));
    expect(kernel.deviceReads, ['sessions', 'devices', 'sessions', 'devices']);
    expect(await kernel.human('device-screen'), startsWith('$sessions\n$devices'));
  });

  test('overview shows the verified account while usage omits identity', () async {
    final kernel = _UsageKernel();
    Future<CliCommandResult> read(List<String> args, {bool fallback = false}) =>
        NetworkCommand(allowUsageCacheFallback: fallback).run(CliRunContext(
          kernel: kernel,
          options: parseCliArgs(['network', ...args, '--human']),
          verbose: false,
          diagnostics: StringBuffer(),
        ));

    final overview = await read(['overview']);
    expect(overview.human, contains('网络服务 · 正常'));
    expect(overview.human, contains('账户余额：42.50 元'));
    expect(overview.human, contains('计费方式：包月 · 测试说明'));
    expect(overview.human, contains('本周期时长：1 小时 13 分'));
    expect(overview.human, contains('本周期流量：1.50 GB'));
    expect(overview.human, contains('适用范围：测试校区'));
    expect(overview.human, contains('计费周期：自 2026-12-01 起'));
    expect(overview.data['userName'], 'synthetic-login');
    expect(overview.human, contains('上网账号：synthetic-login'));
    for (final hidden in ['synthetic-name', 'synthetic-guid', 'synthetic-error']) {
      expect(overview.human, isNot(contains(hidden)));
      expect(overview.data.values, isNot(contains(hidden)));
    }
    final usage = await read(['usage']);
    expect(usage.data['usedFlowMb'], 1536);
    expect(usage.human, contains('1.50 GB · 本计费周期已用流量 · 套餐 测试套餐'));
    expect(usage.human, contains('已用 1 小时 13 分 · 流量已更新 · 更新于 09:05:03'));

    kernel.failRefresh = true;
    final cached = await read(['usage', '--cached']);
    expect(kernel.overviewReads, 2);
    expect(cached.human, contains('512 MB · 本计费周期已用流量 · 本地缓存'));
    expect(cached.human, contains('计费周期：至 2026-12-31'));
    expect(cached.human, isNot(contains('套餐')));
    final stale = await read(['usage'], fallback: true);
    expect(stale.human, contains('流量更新失败，当前显示缓存'));
    expect(stale.meta, contains('refreshError'));
    for (final result in [usage, cached, stale]) {
      expect(result.data, isNot(contains('userName')));
      expect(result.human, isNot(contains('synthetic-')));
    }
  });

  test('empty usage results expose all GUI ranges and query the selected one',
      () async {
    final kernel = _UsageKernel();
    final result = await NetworkCommand().run(CliRunContext(
      kernel: kernel,
      options: parseCliArgs(['network', 'records', '--range', 'last-year']),
      now: DateTime(2026, 12, 13),
      verbose: false,
      diagnostics: StringBuffer(),
    ));

    expect(result.data['rangeOptions'], [
      {
        'key': 'recent-year',
        'label': '近一年',
        'from': '2025-12-13',
        'to': '2026-12-13',
      },
      {
        'key': 'this-year',
        'label': '今年',
        'from': '2026-01-01',
        'to': '2026-12-31',
      },
      {
        'key': 'last-year',
        'label': '去年',
        'from': '2025-01-01',
        'to': '2025-12-31',
      },
    ]);
    expect(result.data['range'], 'last-year');
    expect(result.data['emptyReason'], 'no_records');
    expect(kernel.queries, [(DateTime(2025), DateTime(2025, 12, 31))]);
  });
}

class _TariffKernel extends _UsageKernel {
  @override
  Future<List<NetworkPlan>> networkPlans(String account, String guid, {Dio? dio}) async => [
    for (final id in ['00101', '00102'])
      NetworkPlan(id: id, name: '示例套餐', description: '相同说明', selectable: false),
  ];
}

class _UsageKernel implements AppKernel {
  final online = <NetworkOnlineSession>[];
  final bound = <NetworkDevice>[];
  final deviceReads = <String>[];

  Future<String?> human(String view) async {
    final result = await NetworkCommand().run(CliRunContext(
      kernel: this,
      options: parseCliArgs(['network', view, '--human']),
      verbose: false,
      diagnostics: StringBuffer(),
    ));
    return result.human;
  }

  @override
  Future<NetworkAccount> networkAccount(String account, String guid, {Dio? dio}) =>
      networkOverview(account, guid);

  @override
  Future<List<NetworkOnlineSession>> networkOnlineSessions(
    String account, String guid, {Dio? dio}
  ) async {
    deviceReads.add('sessions');
    return online;
  }

  @override
  Future<List<NetworkDevice>> networkDevices(String account, String guid, {Dio? dio}) async {
    deviceReads.add('devices');
    return bound;
  }

  final queries = <(DateTime, DateTime)>[];
  int overviewReads = 0;
  bool failRefresh = false;

  @override
  Future<NetworkAccount> networkOverview(String account, String guid) async {
    overviewReads++;
    if (failRefresh) throw const FormatException('synthetic-error');
    return NetworkAccount.fromUserJson({
      'userName': account,
      'userRealName': 'synthetic-name',
      'leftMoney': 42.5,
      'useFlow': 1536,
      'useTime': 73,
      'useFlag': 1,
      'startDate': DateTime(2026, 12).millisecondsSinceEpoch,
      'userGroup': {'payStyle': 3, 'userGroupDescription': '测试说明'},
      'serviceDefault': {'defaultName': '测试套餐', 'extend': '测试校区'},
    });
  }

  @override
  Future<({({double mb, int? start, int? end}) value, DateTime savedAt})?>
      cachedNetworkUsage(String account, String guid) async => (
    value: (mb: 512.0, start: null, end: DateTime(2026, 12, 31).millisecondsSinceEpoch),
    savedAt: DateTime(2026, 12, 13, 9, 5, 3),
  );

  @override
  Future<String> resolveAccount({String? explicit}) async => 'synthetic-login';

  @override
  Future<Account?> savedAccount(String account) async =>
      Account(cardNumber: account, password: '');

  @override
  Future<String?> platformGuid() async => 'synthetic-guid';

  @override
  Future<List<NetworkUsageRecord>> networkUsageRecords(
    String account,
    String guid, {
    required DateTime from,
    required DateTime to,
    Dio? dio,
  }) async {
    queries.add((from, to));
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    // Device lists can render without actionable keys.
    if (invocation.memberName == #networkDeviceKey ||
        invocation.memberName == #networkSessionKey) {
      return null;
    }
    return super.noSuchMethod(invocation);
  }
}
