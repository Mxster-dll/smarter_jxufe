import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_repository.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';

void main() {
  test('read-credit score human shows the platform outcome, date and counts', () async {
    const score = ReadCreditScore(creditText: '未获得学分', items: [
      ReadCreditItem(
        kind: ReadCreditKind.ordinary,
        passed: true,
        statusText: '通过',
        updatedAt: '2026年11月01日',
        counts: [ReadCreditCount('电子阅读', 2), ReadCreditCount('纸质阅读', 0)],
      ),
      ReadCreditItem(kind: ReadCreditKind.libraryEdu, passed: false),
      ReadCreditItem(kind: ReadCreditKind.culture),
    ]);

    expect((await _runScore(score, ['score', '--human'])).trim().split('\n'), [
      '阅读学分：未获得学分',
      '普通阅读 · 通过 · 更新于 2026年11月01日 · 电子阅读：2 · 纸质阅读：0',
      '入馆教育 · 未通过',
      '蛟湖文化活动 · 未提供',
    ]);

    final result = jsonDecode(await _runScore(score, ['score', '--json']));
    expect(result['data'], readCreditScoreJson(score));
  });

  test('read-credit human without a subcommand shows unknown and empty platform data', () async {
    final output = await _runScore(const ReadCreditScore(), ['--human']);
    expect(output.trim().split('\n'), [
      '阅读学分：学分状态未取得',
      '平台暂无分项状态',
    ]);
  });
}

Future<String> _runScore(ReadCreditScore score, List<String> args) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(['read-credit', ...args, '--account', _account],
    out: out,
    err: err,
    commands: [ReadCreditCommand()],
    openKernel: ({dataDir, account}) async => _ScoreKernel(score),
  );
  expect(code, 0, reason: '$out\n$err');
  return out.toString();
}

class _ScoreKernel implements AppKernel {
  _ScoreKernel(this.score);

  final ReadCreditScore score;

  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? _account;

  @override
  Future<Account?> savedAccount(String account) async => account == _account
      ? const Account(cardNumber: _account, password: '')
      : null;

  @override
  Future<ReadCreditRepository> readCreditRepository({required String account}) async {
    expect(account, _account);
    return _ScoreRepository(score);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ScoreRepository implements ReadCreditRepository {
  _ScoreRepository(this.score);

  final ReadCreditScore score;

  @override
  Future<ReadCreditScore> fetchScore(String account) async {
    expect(account, _account);
    return score;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
