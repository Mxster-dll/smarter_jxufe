/// 电费类命令：`electricity`（宿舍剩余电量 + 可选充值记录）。
///
/// 数据链路与 GUI 的电费页**同一条**：`ElectricityRemoteDataSource`（内核给）
/// + 「学号 → 已绑定宿舍」的本地记忆（`electricityBinding` box，key = 学号）。
///
/// ⚠ 这里**只读**：充值要唤起微信支付，属 GUI 的活（CLI 不做支付）。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';

/// `sjxufe electricity` —— 宿舍剩余电量（可带充值记录）。
class ElectricityCommand extends CliCommand {
  @override
  String get name => 'electricity';

  @override
  String get summary => '宿舍剩余电量（可带最近充值记录）';

  @override
  String get usage =>
      'sjxufe electricity [--records] [--record-count 5]\n'
      '  --records          同时返回最近充值记录\n'
      '  --record-count N   记录条数（默认 5）\n'
      '⚠ 需要先在 App 的电费页绑定过宿舍（绑定记在本地，服务端仍会校验）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final binding = await ctx.kernel.electricityBinding(account);
    if (binding == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '本机没有这个账号的电费房间绑定。',
        hint: '先在 App 的「电费」页选一次宿舍（绑定会记进 app_data，之后 CLI 就能直接查）。'
            '也可以用 `sjxufe electricity --data-dir <GUI 用的那份目录>`。',
      );
    }

    final ds = await ctx.kernel.electricityDataSource();
    ElectricityBalance balance;
    try {
      balance = await ds.fetchBalance(username: account, roomId: binding.roomId);
    } on ElectricityApiException catch (e) {
      // code -1 = 服务端说「没绑定该房间」——通常是换了宿舍，或绑定已失效。
      throw CliException(
        CliErrorCode.unavailable,
        '查电量失败：${e.message}（服务端 code=${e.code}）',
        hint: '在 App 里重新绑定一次宿舍；若 `--account` 指的不是本人账号也会这样。',
      );
    }

    final records = <Map<String, Object?>>[];
    if (ctx.options.boolOf('records')) {
      final count = ctx.options.intOpt('record-count') ?? 5;
      try {
        final (list, total) = await ds.fetchChargingRecords(
          username: account,
          roomId: binding.roomId,
          pageSize: count,
        );
        for (final r in list.take(count)) {
          records.add({
            'amountYuan': r.amountYuan,
            'payType': r.payTypeName,
            'remark': r.remark,
            'paidAt': r.paidAt?.toIso8601String(),
          });
        }
        ctx.log('充值记录：${list.length}/$total 条');
      } catch (e) {
        // 记录是附加信息：取不到不影响余额结论。
        ctx.log('充值记录取数失败：$e');
      }
    }

    final data = <String, Object?>{
      'room': {
        'display': binding.display,
        'campus': binding.campusName,
        'building': binding.buildingName,
        'floor': binding.floorName,
        'room': binding.roomName,
        'roomId': binding.roomId,
      },
      'balance': {
        'value': balance.balance,
        'unit': balance.unit,
        'roomNo': balance.roomNo,
      },
      if (ctx.options.boolOf('records')) 'records': records,
    };

    return CliCommandResult(
      data,
      meta: {'source': 'network'},
      human: '${binding.display}：${balance.balance} ${balance.unit}'
          '${records.isEmpty ? '' : '\n最近充值：${records.map((r) => '${r['paidAt'] ?? ''} ${r['amountYuan']} 元').join('；')}'}',
    );
  }
}
