import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/graduation_commands.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _Kernel extends Fake implements AppKernel {
  _Kernel(this.progress);

  final GraduationCreditProgress progress;

  @override
  Future<String> resolveAccount({String? explicit}) async => 'fixture';

  @override
  Future<GraduationCreditReport> graduationCreditReport({
    required String account,
    required DateTime now,
    bool cacheOnly = false,
  }) async => GraduationCreditReport(progress: progress);
}

Future<CliCommandResult> _run(GraduationCreditProgress progress) =>
    GraduationCommand().run(
      CliRunContext(
        kernel: _Kernel(progress),
        verbose: false,
        diagnostics: StringBuffer(),
        now: DateTime(2026, 12, 14),
        options: CliOptions(
          positionals: ['graduation'],
          flags: {'human': 'true'},
        ),
      ),
    );

void main() {
  test(
    'human prints elective and practice progress alongside warnings',
    () async {
      final result = await _run(
        const GraduationCreditProgress(
          compulsory: CompulsoryCreditProgress(
            required: 2,
            earned: 0,
            courses: [
              CompulsoryCourseState(
                code: 'C1',
                name: '合成必修',
                credit: 2,
                earned: 0,
                category: '必修',
                attempted: true,
              ),
            ],
          ),
          electives: [
            CreditProgressItem(
              title: '合成选修',
              required: 6,
              earned: 4,
              inProgress: 1,
              courses: [],
              rule: '',
            ),
          ],
          practice: PracticeCreditProgress(
            required: 3,
            earned: 1.5,
            inProgress: 1.5,
            stages: [
              PracticeStageState(
                code: 'P1',
                name: '实践甲',
                credit: 1.5,
                earned: 1.5,
              ),
              PracticeStageState(
                code: 'P2',
                name: '实践乙',
                credit: 1.5,
                earned: 0,
              ),
            ],
          ),
          unmatched: [],
          earnedTotal: 5.5,
        ),
      );
      expect(
        result.human,
        contains('选修课 已修 4 学分 · 要求 6 学分 · 1 项 · 0 项已满足 · 还差 2 学分'),
      );
      expect(result.human, contains('另有 1 学分已选未考'));
      expect(
        result.human,
        contains('实践环节 已修 1.5 学分 · 要求 3 学分 · 1/2 项已修 · 还差 1.5 学分'),
      );
      expect(result.human, contains('另有 1.5 学分已选未考'));
      expect(result.human, contains('待修必修课 1 门'));
      expect(result.human, contains('合成必修 · 挂科'));
      expect(
        result.human,
        contains((result.data['failedWarning'] as Map)['title']),
      );
    },
  );

  test(
    'missing reports show unavailable progress without numeric totals',
    () async {
      final result = await _run(GraduationCreditProgress.empty);
      expect(result.human, contains('选修课 暂无法统计'));
      expect(result.human, contains('实践环节表拿不到，暂无法统计'));
      expect(result.human, isNot(contains('0 学分')));
      expect(
        result.human,
        contains((result.data['requirementsNotice'] as Map)['message']),
      );
    },
  );
}
