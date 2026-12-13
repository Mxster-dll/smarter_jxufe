import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/course_selection_commands.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final (mode, label, message) in const [
    ('result', '本学期', '该学期没有已选课程'),
    ('all', '入学以来', '入学以来没有已选课程'),
  ]) {
    test('$mode exposes the GUI scope and empty message', () async {
      final result = await CourseSelectionCommand().run(
        CliRunContext(
          kernel: _SelectionKernel(),
          options: parseCliArgs(['course-selection', mode, '--human']),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      );
      expect(result.data['display'], containsPair('scopeLabel', label));
      expect(result.data['emptyMessage'], message);
      expect(result.human, '$label\n$message');
    });
  }
}

class _SelectionKernel implements AppKernel {
  @override
  Future<String> resolveAccount({String? explicit}) async => 'example';

  @override
  Future<CourseSelectionApplication> courseSelectionApplication({
    required String account,
  }) async => _SelectionReads();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _SelectionReads implements CourseSelectionApplication {
  @override
  Future<SelectionResult> result() async => SelectionResult.empty;

  @override
  Future<SelectionResult> history({SelectionSession? planSession}) async =>
      SelectionResult.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
