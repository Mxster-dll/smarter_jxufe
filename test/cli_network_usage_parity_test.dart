import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/network_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('overview and usage render the shared card without personal fields', () async {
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
    for (final result in [overview, usage, cached, stale]) {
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

class _UsageKernel implements AppKernel {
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
