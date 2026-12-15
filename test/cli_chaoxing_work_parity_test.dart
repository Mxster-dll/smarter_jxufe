import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/chaoxing_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _course = ChaoxingCourse(
  courseId: '1', classId: '2', cpi: '', name: '示例课',
);
final _work = ChaoxingWork(
  workId: '3',
  title: '示例作业',
  courseId: '1',
  courseName: '示例课',
  startAt: DateTime(2026, 8, 15, 9),
  dueAt: DateTime(2026, 8, 16, 10),
  status: ChaoxingWorkStatus.done,
  score: 95,
);

void main() {
  test('chaoxing work submit displays only an explicit rejection', () async {
    final dir = await Directory.systemTemp.createTemp('chaoxing-work-receipt-');
    addTearDown(() async {
      await dir.delete(recursive: true);
    });
    final values = File.fromUri(dir.uri.resolve('answers.json'));
    await values.writeAsString(jsonEncode({'4': 'synthetic-private-answer'}));

    for (final (receipt, code, wire, message) in <(Object?, int, String, String)>[
      (
        {
          'msg': ' 作业已截止 ',
          'url': 'https://example.invalid/synthetic-private-redirect',
          'token': 'synthetic-private-receipt-token',
        },
        6, 'unavailable', '学习通说：作业已截止',
      ),
      ({'msg': '作业\n已截止'}, 6, 'unavailable', '学习通说：作业 已截止'),
      (
        {'msg': ' ', 'stuStatus': 3, 'token': 'synthetic-private-receipt-token'},
        7, 'outcome_unknown', '作业写入可能已发出，但没有收到明确回执。',
      ),
      (null, 7, 'outcome_unknown', '作业写入可能已发出，但没有收到明确回执。'),
      (
        'synthetic-private-unparseable-body',
        7, 'outcome_unknown', '作业写入可能已发出，但没有收到明确回执。',
      ),
    ]) {
      for (final format in ['--json', '--human']) {
        final out = StringBuffer();
        final err = StringBuffer();
        final repository = _WorkRepository(
          const ChaoxingWorkGate(open: true), true, true,
        )..receipt = receipt;
        final exit = await runCli([
          'chaoxing', 'work', _work.key, 'submit', '--live',
          '--course-key', _course.key, '--account', _account,
          '--values', values.path, '--force', format,
        ], out: out, err: err, commands: [ChaoxingCommand()],
          openKernel: ({dataDir, account}) async => _WorkKernel(
            repository.gate, true, true, repository: repository,
          ),
        );
        expect(exit, code, reason: '$out\n$err');
        expect(repository.submissions, 1);
        expect('$out\n$err', isNot(contains('synthetic-private')));
        if (format == '--json') {
          final error = jsonDecode(out.toString())['error'];
          expect(error['code'], wire);
          expect(error['message'], message);
        } else {
          expect(err.toString(), contains('（$wire）：$message'));
        }
      }
    }
  });

  test('chaoxing work previews a writable form without exposing fields', () async {
    const gate = ChaoxingWorkGate(open: true);
    final text = await _readWork(gate, completeForm: true);
    expect(text, contains('当前题页可暂存或提交。'));
    expect(text, isNot(contains('synthetic-private')));
    final json = await _readWork(gate, completeForm: true, format: '--json');
    expect(jsonDecode(json)['data']['submission'], {
      'canDraft': true, 'canSubmit': true,
    });
    expect(json, isNot(contains('synthetic-private')));
  });

  test('chaoxing work distinguishes an open page without parseable questions', () async {
    final json = jsonDecode(await _readWork(
      const ChaoxingWorkGate(open: true), format: '--json', hasQuestions: false,
    ))['data'] as Map;
    expect(json['questionStatus'], 'no_parseable_questions');
    expect(json['questions'], isEmpty);
    expect(json, isNot(contains('answerProgress')));
    expect(json['submission']['canDraft'], isFalse);
    expect(json['submission']['canSubmit'], isFalse);
  });

  test('chaoxing work human shows detail metadata and respects answer visibility', () async {
    const open = ChaoxingWorkGate(open: true);
    final visible = await _readWork(open);
    final json = jsonDecode(await _readWork(open, format: '--json'))['data'] as Map;
    expect(json['questionStatus'], 'available');
    final attachments = json['attachments'] as List;
    final firstKey = attachments[0]['entryKey'] as String;
    final secondKey = attachments[1]['entryKey'] as String;
    expect(firstKey, matches(r'^cx-work:[a-f0-9]{64}$'));
    expect(secondKey, matches(r'^cx-work:[a-f0-9]{64}$'));
    expect(secondKey, isNot(firstKey));
    expect(visible.trim().split('\n'), [
      '示例作业',
      '示例课',
      '作业键：1/3',
      '课程键：1/2',
      '状态：已完成 95 分',
      '开始时间：2026-08-15 09:00',
      '截止时间：2026-08-16 10:00',
      '作答表单不完整，暂不可保存或提交。',
      '题目（1）',
      '已答 1 / 1 · 未答 0',
      '共 1 题，100 分',
      '第 1 题 · ID 4',
      '选择题',
      '示例题干',
      '· 示例选项',
      '我的作答：示例答案',
      '作业附件（2）',
      '参考资料.pdf · $firstKey',
      '参考资料.pdf · $secondKey',
      '仅名称.pdf',
    ]);

    final hidden = await _readWork(
      const ChaoxingWorkGate(open: true, notShowLastAnswer: true),
    );
    expect(hidden, contains('示例题干'));
    expect(hidden, contains('平台已隐藏上次作答。'));
    expect(hidden, contains('第 1 题 · ID 4'));
    expect(hidden, contains('参考资料.pdf · $firstKey'));
    expect(hidden, isNot(contains('示例答案')));
    expect(hidden, isNot(contains('已答')));
    expect(hidden, isNot(contains('未答')));

    final blocked = await _readWork(const ChaoxingWorkGate(finishStandard: 80));
    expect(blocked, contains('章节任务点未完成 80%，不能做作业。'));
    expect(blocked, isNot(contains('示例题干')));
    expect(blocked, isNot(contains('已答')));
    expect(blocked, isNot(contains('未答')));
    expect(blocked, contains('参考资料.pdf'));
    final blockedJson = await _readWork(
      const ChaoxingWorkGate(finishStandard: 80), format: '--json',
    );
    final data = jsonDecode(blockedJson)['data'] as Map;
    expect(data['questionStatus'], 'blocked');
    expect(data['questions'], isEmpty);
    expect(data['answerProgress'], isNull);
    expect(data['submission']['reason'], 'gate_blocked');
    expect(data['attachments'], isNotEmpty);
    expect(blockedJson, isNot(contains('示例题干')));
    expect(blockedJson, isNot(contains('示例答案')));
    expect(blockedJson, isNot(contains('共 1 题')));
  });
}

Future<String> _readWork(ChaoxingWorkGate gate, {
  String format = '--human', bool completeForm = false, bool hasQuestions = true,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli([
    'chaoxing', 'work', _work.key, '--live', '--course-key', _course.key,
    '--account', _account, format,
  ], out: out, err: err, commands: [ChaoxingCommand()],
    openKernel: ({dataDir, account}) async => _WorkKernel(gate, completeForm, hasQuestions),
  );
  expect(code, 0, reason: '$out\n$err');
  return out.toString();
}

class _WorkKernel implements AppKernel {
  _WorkKernel(this.gate, this.completeForm, this.hasQuestions, {this.repository});

  final ChaoxingWorkGate gate;
  final bool completeForm;
  final bool hasQuestions;

  final _WorkRepository? repository;

  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? _account;

  @override
  Future<Account?> savedAccount(String account) async =>
      account == _account ? const Account(cardNumber: _account, password: '') : null;

  @override
  Future<ChaoxingRepository> chaoxingRepository({required String account}) async =>
      repository ?? _WorkRepository(gate, completeForm, hasQuestions);

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WorkRepository implements ChaoxingRepository {
  _WorkRepository(this.gate, this.completeForm, this.hasQuestions);

  final ChaoxingWorkGate gate;
  final bool completeForm;
  final bool hasQuestions;
  Object? receipt;
  int submissions = 0;

  @override
  Future<ChaoxingWorkSubmitResult> submitWork({
    required ChaoxingWorkSubmitRequest request,
    required String referer,
    void Function()? beforeSend,
  }) async {
    beforeSend?.call();
    submissions++;
    return ChaoxingWorkSubmitResult.fromJson(receipt, draft: request.draft);
  }

  @override
  Future<({ChaoxingCourse course, ChaoxingWork work})> learningSpaceWork(
    String courseKey, String workKey,
  ) async {
    expect(courseKey, _course.key);
    expect(workKey, _work.key);
    return (course: _course, work: _work);
  }

  @override
  Future<ChaoxingWorkPaper> workPaper(
    ChaoxingCourse course, ChaoxingWork work,
  ) async => ChaoxingWorkPaper(
    gate: gate,
    pageUrl: 'https://example.invalid/synthetic-private',
    formFields: completeForm ? const {
      'courseId': '1', 'classId': '2', 'workRelationId': '3',
      'totalQuestionNum': '1', 'answertype4': '4', 'enc_work': 'synthetic-private',
    } : const {},
    scoreText: '共 1 题，100 分',
    attachments: const ['参考资料.pdf', '仅名称.pdf'],
    attachmentFiles: const [
      ChaoxingWorkAttachment(name: '参考资料.pdf', url: 'https://example.invalid/one.pdf'),
      ChaoxingWorkAttachment(name: '参考资料.pdf', url: 'https://example.invalid/two.pdf'),
    ],
    questions: hasQuestions ? const [
      ChaoxingWorkQuestion(
        id: '4',
        index: 1,
        typeName: '选择题',
        stems: ['示例题干'],
        options: ['示例选项'],
        myAnswer: '<p>示例答案</p>',
      ),
    ] : const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
