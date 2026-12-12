import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/net_fee_commands.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  Future<CliCommandResult> preview(String recipient, {bool cacheHit = true, bool legacy = false}) {
    return NetFeeCommand().run(CliRunContext(
      kernel: _PreviewKernel(cacheHit, legacy),
      options: parseCliArgs([
        'net-fee', 'recharge-preview', recipient, '--amount', '12.50',
        '--payment-method', 'card', '--use-cached-network-account', '--cached',
      ]),
      verbose: false,
      diagnostics: StringBuffer(),
    ));
  }

  test('campus card preview confirms a match from the local billing snapshot', () async {
    final result = await preview('synthetic-owner');
    expect(result.data['paymentMethod'], {'key': 'card', 'label': '校园卡支付'});
    expect(result.data['recipient'], {
      'account': 'synthetic-owner',
      'ownAccount': 'synthetic-owner',
      'isOwn': true,
      'basis': 'billing_cache',
    });
    expect(result.data['charged'], false);
    expect(result.data['orderCreated'], false);
    final confirmation = netFeeCampusCardConfirmation(const NetFeeRechargeRequest(
      account: 'synthetic-owner',
      amount: 12.50,
      kind: NetFeeChargeKind.campusCard,
    ));
    expect(result.data['confirmation'], {
      'title': confirmation.title,
      'message': confirmation.message,
      'confirmLabel': confirmation.confirmLabel,
    });
    expect(result.human, contains('预览未实时核验本人身份'));
  });

  test('campus card preview blocks a known other recipient', () async {
    await expectLater(
      preview('synthetic-other'),
      throwsA(isA<CliException>()
          .having((error) => error.code, 'code', CliErrorCode.usage)
          .having((error) => error.details?['recipient'], 'recipient', {
            'account': 'synthetic-other',
            'ownAccount': 'synthetic-owner',
            'isOwn': false,
            'basis': 'billing_cache',
          })),
    );
  });

  test('campus card preview requires a snapshot when comparison is requested', () async {
    await expectLater(
      preview('synthetic-owner', cacheHit: false),
      throwsA(isA<CliException>()
          .having((error) => error.code, 'code', CliErrorCode.cacheMiss)),
    );
  });
  test('legacy display username does not prove billing identity', () async {
    await expectLater(
      preview('synthetic-owner', legacy: true),
      throwsA(isA<CliException>()
          .having((error) => error.code, 'code', CliErrorCode.unavailable)),
    );
  });
}

class _PreviewKernel implements AppKernel {
  _PreviewKernel(this.cacheHit, this.legacy);

  final bool cacheHit;
  final bool legacy;

  @override
  Future<String> resolveAccount({String? explicit}) async => 'synthetic-login';

  @override
  Future<String?> platformGuid() async => 'synthetic-guid';

  @override
  Future<NetFeeSummary?> cachedNetFeeSummary(
    String account,
    String? guid, {
    NetFeeApplicationService? service,
  }) async {
    expect(account, 'synthetic-login');
    expect(guid, 'synthetic-guid');
    if (!cacheHit) return null;
    final stored = NetFeeSummary(
      source: NetFeeSource.wxLive,
      hasGuid: true,
      username: legacy ? 'synthetic-owner' : 'synthetic-display',
      billingUsername: legacy ? null : 'synthetic-owner',
    ).toJson();
    return NetFeeSummary.fromJson(stored);
  }

  @override
  NetFeeRechargeRequest prepareNetFeeRecharge({
    required String account,
    required String amountInput,
    bool byTarget = false,
    double? balance,
    NetFeeChargeKind kind = NetFeeChargeKind.defaultKind,
  }) => prepareNetFeeRechargeRequest(
    account: account, amountInput: amountInput, byTarget: byTarget,
    balance: balance, kind: kind,
  );

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected kernel call: ${invocation.memberName}');
}
