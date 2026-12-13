import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/ssp_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  Future<({int code, String text, String error})> run(
    _ReadingKernel kernel,
    List<String> flags, {
    bool screen = true,
    bool json = false,
  }) async {
    final output = StringBuffer();
    final errors = StringBuffer();
    final code = await runCli(
      ['jh-read', if (screen) 'screen', json ? '--json' : '--human', ...flags],
      out: output,
      err: errors,
      commands: [JhReadCommand()],
      openKernel: ({dataDir, account}) async => kernel,
    );
    return (code: code, text: output.toString(), error: errors.toString());
  }

  test('standalone records render once with identity hidden by default', () async {
    final kernel = _ReadingKernel(records: [_record]);
    final result = await run(kernel, [], screen: false);

    expect(JhReadCommand().usage.split('\n').first, contains('--human'));
    expect(result.code, 0);
    expect(result.text, '蛟湖阅读 · 1 学分\n入馆学习：未录入；借阅合格：是\n学工平台已生成该记录详单\n');
    expect(kernel.reads, 1);
  });

  test('standalone identity needs both flags before reading records', () async {
    final kernel = _ReadingKernel(records: [_record]);
    for (final flag in ['--show-sensitive', '--force']) {
      final rejected = await run(kernel, [flag], screen: false);
      expect(rejected.code, 2);
      expect(rejected.text, isEmpty);
    }
    expect(kernel.reads, 0);

    final confirmed = await run(kernel, ['--show-sensitive', '--force'], screen: false);
    expect(confirmed.code, 0);
    expect(confirmed.text, contains('学号：${_record.studentId}\n姓名：${_record.name}'));
    expect(confirmed.text, contains('学院：${_record.college}\n班级：${_record.className}'));
    expect(confirmed.text, isNot(contains(_record.detailId)));
    expect(kernel.reads, 1);
  });

  test('standalone empty records share the GUI message in text and JSON', () async {
    final kernel = _ReadingKernel();
    final result = await run(kernel, [], screen: false);
    const empty = jhReadRecordsEmptyState;
    expect(result.code, 0);
    expect(result.text, '${empty.title}\n${empty.message}\n');
    expect(kernel.reads, 1);

    final json = await run(kernel, [], screen: false, json: true);
    expect(json.code, 0);
    final envelope = jsonDecode(json.text) as Map;
    expect(envelope['data'], {
      'records': [],
      'emptyState': {'title': empty.title, 'message': empty.message},
    });
    expect(envelope['meta'], containsPair('source', 'network'));
    expect(kernel.reads, 2);
  });

  test('standalone SSP error stays on stderr without exposing server details', () async {
    final kernel = _ReadingKernel(sspFails: true);
    final result = await run(kernel, [], screen: false);
    expect(result.code, 4);
    expect(result.text, isEmpty);
    expect(result.error, contains('network_failed'));
    expect(result.error, contains('综合管理平台未能返回可用数据。'));
    expect(result.error, isNot(contains('synthetic-private-server-error')));
    expect(kernel.reads, 1);
  });

  test('offline overview keeps readable rules and explains missing live data', () async {
    final kernel = _ReadingKernel();
    final result = await run(kernel, ['--cached']);

    expect(result.code, 0);
    expect(result.text, startsWith('蛟湖阅读\n'));
    expect(result.text, contains('四部分进度\n离线模式仅提供学分说明。'));
    expect(result.text, contains('学分说明\n'));
    expect(result.text, contains('学工平台加分记录\n离线模式仅提供学分说明。'));
    expect(kernel.reads, 0);
  });

  test('live overview preserves progress when SSP fails', () async {
    final result = await run(_ReadingKernel(sspFails: true), []);

    expect(result.code, 0);
    expect(result.text, contains('阅读学分：获得学分'));
    expect(result.text, contains('学工平台未能返回可用记录。'));
    expect(result.text, isNot(contains('synthetic-private-server-error')));
  });

  test('signed-out overview explains why both live sections are unavailable', () async {
    final kernel = _ReadingKernel(signedIn: false);
    final result = await run(kernel, []);

    expect(result.code, 0);
    expect(result.text, contains('四部分进度\n没有可用的本机账号。'));
    expect(result.text, contains('学工平台加分记录\n没有可用的本机账号。'));
    expect(kernel.reads, 0);
  });

  test('empty SSP records do not hide known progress', () async {
    final result = await run(_ReadingKernel(), []);

    expect(result.code, 0);
    expect(result.text, contains('阅读学分：获得学分'));
    expect(result.text, contains('暂无加分记录'));
    expect(result.text, isNot(contains('未能返回可用记录')));
  });

  test('overview prints record identity only after both confirmations', () async {
    final kernel = _ReadingKernel(records: [_record]);
    final redacted = await run(kernel, []);
    expect(redacted.code, 0);
    expect(redacted.text, contains('入馆学习：未录入；借阅合格：是'));
    for (final identity in [_record.studentId, _record.name, _record.college, _record.className]) {
      expect(redacted.text, isNot(contains(identity)));
    }

    final before = kernel.reads;
    expect((await run(kernel, ['--show-sensitive'])).code, 2);
    expect((await run(kernel, ['--force'])).code, 2);
    expect(kernel.reads, before);

    final confirmed = await run(kernel, ['--show-sensitive', '--force']);
    expect(confirmed.code, 0);
    expect(confirmed.text, contains('姓名：同学甲'));
    expect(confirmed.text, contains('学工平台已生成该记录详单'));
    expect(confirmed.text, isNot(contains('<REDACTED>')));
  });
}

const _record = JhReadRecord(
  index: '1', studentId: '2202500001', name: '同学甲',
  college: '学院甲', className: '班级甲', bonusName: '', entryLearning: '',
  borrowQualified: '是', credit: '1', detailId: '<REDACTED>',
);

class _ReadingKernel implements AppKernel {
  _ReadingKernel({this.records = const [], this.sspFails = false, this.signedIn = true});

  final List<JhReadRecord> records;
  final bool sspFails;
  final bool signedIn;
  int reads = 0;

  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<String> resolveAccount({String? explicit}) async => '2202500001';

  @override
  Future<Account?> savedAccount(String account) async =>
      signedIn ? Account(cardNumber: account, password: '') : null;

  @override
  Future<ReadCreditProgressBundle> readCreditProgress({required String account}) async {
    reads++;
    return const ReadCreditProgressBundle(creditGranted: true);
  }

  @override
  Future<List<JhReadRecord>> jhReadRecords({required String account}) async {
    reads++;
    if (sspFails) throw const SspApiException('synthetic-private-server-error');
    return records;
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
