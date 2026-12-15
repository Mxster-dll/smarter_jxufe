import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/course_selection_commands.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('credit-gap JSON exposes the shared selection detail labels', () async {
    const unknown = CreditGapLine(
      title: '示例要求',
      required: 2,
      earned: 0,
      recognized: false,
    );
    const pending = CompulsoryCourseState(
      code: 'EXAMPLE',
      name: '示例课程',
      credit: 3,
      earned: 0,
      category: '学科基础课',
      inProgress: true,
      attempted: true,
      score: 55,
    );
    final result = await _readGap(
      const CreditGap(
        remaining: 3,
        lines: [unknown],
        pendingCompulsory: [pending],
        curriculumReady: true,
        requirementsReady: true,
        practiceReady: true,
      ),
    );

    expect(result.data['lines'], [
      containsPair('detailText', unknown.detailText),
    ]);
    final line = (result.data['lines'] as List).single as Map;
    expect(line['detailStatusText'], '未识别该项口径');
    expect(line['detailText'], isNot(contains('已修')));
    expect(line['earned'], isNull);
    expect(result.data['pendingCompulsory'], [
      containsPair('detailText', '学科基础课 · EXAMPLE · 在修 · 挂科 55 分'),
    ]);
  });

  test('credit-gap JSON omits details when evidence is unavailable', () async {
    final result = await _readGap(CreditGap.empty);

    expect(result.data['ready'], isFalse);
    expect(result.data['remaining'], isNull);
    expect(result.data, isNot(contains('lines')));
    expect(result.data, isNot(contains('pendingCompulsory')));
  });

  for (final cached in [false, true]) {
    test(
      'credit-gap records local report receipt with cached=$cached',
      () async {
        late DateTime reportReadyAt;
        final result = await _readGap(
          CreditGap.empty,
          cached: cached,
          onReportReady: () => reportReadyAt = DateTime.now().toUtc(),
        );
        final finishedAt = DateTime.now().toUtc();

        final receivedAt = DateTime.parse(
          result.data['reportReceivedAt'] as String,
        );
        expect(receivedAt.isUtc, isTrue);
        expect(receivedAt.isBefore(reportReadyAt), isFalse);
        expect(receivedAt.isAfter(finishedAt), isFalse);
        expect(result.meta['source'], cached ? 'cache' : 'cache-or-network');
        expect(
          result.human,
          contains('本次报告接收时间：${receivedAt.toLocal().toIso8601String()}'),
        );
      },
    );
  }
}

Future<CliCommandResult> _readGap(
  CreditGap gap, {
  bool cached = true,
  void Function()? onReportReady,
}) => CourseSelectionCommand().run(
  CliRunContext(
    kernel: _CreditGapKernel(gap, cached, onReportReady),
    options: parseCliArgs([
      'course-selection',
      'credit-gap',
      if (cached) '--cached',
    ]),
    verbose: false,
    diagnostics: StringBuffer(),
    now: DateTime.utc(2026, 9, 18),
  ),
);

class _CreditGapKernel implements AppKernel {
  _CreditGapKernel(this.gap, this.cached, this.onReportReady);

  final CreditGap gap;
  final bool cached;
  final void Function()? onReportReady;

  @override
  Future<String> resolveAccount({String? explicit}) async => '2202500001';

  @override
  Future<GraduationCreditReport> graduationCreditReport({
    required String account,
    required DateTime now,
    bool cacheOnly = false,
  }) async {
    expect(cacheOnly, cached);
    onReportReady?.call();
    return _CreditGapReport(gap);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CreditGapReport implements GraduationCreditReport {
  _CreditGapReport(this.gap);

  @override
  final CreditGap gap;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
