import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/cxstar_commands.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('human overview adds the GUI session panel actions', () async {
    final result = await CxstarCommand().run(_context(json: false));

    expect(result.human, contains('阅读会话 · 个人账号'));
    expect(result.human, contains('重新获取个人会话：sjxufe cxstar session renew'));
    expect(result.human, contains('手工令牌：sjxufe cxstar session set-token'));
  });

  test('JSON keeps its structured session actions', () async {
    final result = await CxstarCommand().run(_context(json: true));
    expect(result.human, isNull);
    expect((result.data['sessionPanel'] as Map)['actions'], {
      'renew': '重新获取个人会话',
      'setToken': '手工令牌',
      'clearToken': null,
    });
  });
}

CliRunContext _context({required bool json}) => CliRunContext(
  kernel: _CxstarKernel(),
  options: parseCliArgs([if (json) '--json']),
  verbose: false,
  diagnostics: StringBuffer(),
);

class _CxstarKernel implements AppKernel {
  @override
  Future<String> resolveAccount({String? explicit}) async => 'synthetic-account';

  @override
  Future<Account?> savedAccount(String account) async =>
      const Account(cardNumber: 'synthetic-account', password: 'synthetic');

  @override
  Future<CxstarOverview> cxstarOverview({required String account}) async =>
      const CxstarOverview(
        user: CxstarUser(userName: 'synthetic'),
        summary: CxstarReadSummary(),
        records: [],
        source: CxstarSessionSource.unifiedAuth,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
