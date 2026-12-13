import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/chaoxing_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _course = ChaoxingCourse(
  courseId: '1', classId: '2', cpi: '', name: '示例课',
);

void main() {
  test('cached notice rows open detail only for IDs unique in the snapshot', () async {
    for (final args in [
      ['chaoxing', 'notices', '--cached', '--query', '示例'],
      ['chaoxing', 'detail', _course.key, '--cached', '--section', 'overview'],
    ]) {
      final data = await _run(args);
      final rows = (data['notices'] as List).cast<Map<String, dynamic>>();
      final row = rows.singleWhere((row) => row['id'] == '-example');
      final argv = (row['detailArgv'] as List).cast<String>();
      expect(argv, ['chaoxing', 'notice', '--cached', '--', '-example']);
      expect((await _run(argv))['body'], [{'type': 'text', 'text': '示例正文'}]);
      final ambiguous = rows.singleWhere((row) => row['id'] == 'duplicate');
      expect(ambiguous.containsKey('detailArgv'), isFalse);
    }
  });
}

Future<Map<String, dynamic>> _run(List<String> args) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(
    ['--json', '--account', _account, ...args],
    out: out,
    err: err,
    commands: [ChaoxingCommand()],
    openKernel: ({dataDir, account}) async => _Kernel(),
  );
  expect(code, 0, reason: '$out\n$err');
  return jsonDecode(out.toString())['data'] as Map<String, dynamic>;
}

class _Kernel implements AppKernel {
  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? _account;

  @override
  Future<Account?> savedAccount(String account) async =>
      account == _account ? const Account(cardNumber: _account, password: '') : null;

  @override
  Future<ChaoxingStore> chaoxingStore(String account) async => _Store();

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store implements ChaoxingStore {
  @override
  Future<ChaoxingSnapshot?> load() async => const ChaoxingSnapshot(
    courses: [_course],
    notices: [
      ChaoxingNotice(
        id: '-example', title: '示例通知', content: '示例正文', sender: '', courseId: '1',
      ),
      ChaoxingNotice(
        id: 'duplicate', title: '示例重号', content: '', sender: '', courseId: '1',
      ),
      ChaoxingNotice(
        id: 'duplicate', title: '另一门课', content: '', sender: '', courseId: '9',
      ),
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
