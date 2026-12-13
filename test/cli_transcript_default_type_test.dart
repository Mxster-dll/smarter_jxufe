import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/transcript_commands.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_report.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('transcript types exposes the first returned choice as the default', () async {
    final result = await _listTypes(const [
      TranscriptReportType(courseId: '2', label: '示例辅修'),
      TranscriptReportType(courseId: '1', label: '示例主修'),
    ]);

    expect(result.data['defaultCourseId'], '2');
    expect(result.data['types'], [
      {'courseId': '2', 'label': '示例辅修'},
      {'courseId': '1', 'label': '示例主修'},
    ]);
    expect(result.human, contains('默认报表类型：2  示例辅修'));
  });

  test('transcript types has no default when the list is empty', () async {
    final result = await _listTypes(const []);

    expect(result.data, containsPair('defaultCourseId', null));
    expect(result.human, contains('暂无可申请的成绩单类型'));
    expect(result.human, isNot(contains('默认报表类型')));
  });
}

Future<CliCommandResult> _listTypes(List<TranscriptReportType> types) =>
    TranscriptCommand().run(
      CliRunContext(
        kernel: _TranscriptTypesKernel(types),
        options: parseCliArgs(['transcript', 'types']),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

class _TranscriptTypesKernel implements AppKernel {
  _TranscriptTypesKernel(this.types);

  final List<TranscriptReportType> types;

  @override
  Future<List<TranscriptReportType>> transcriptReportTypes() async => types;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
