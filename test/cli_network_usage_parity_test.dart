import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/network_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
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
