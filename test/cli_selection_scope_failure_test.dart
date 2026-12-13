import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/course_selection_commands.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_filters.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_queries.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('failed scope dropdown still allows the GUI default course search', () async {
    final kernel = _Kernel();
    final result = await _run(kernel, ['optional']);
    expect(kernel.reads.queries.single.scope, kSelectionDefaultScope);
    expect(result.data['scope'], kSelectionDefaultScope);
    expect(result.data['count'], 1);
  });

  test('failed scope dropdown cannot validate an explicit scope', () async {
    final kernel = _Kernel();
    await expectLater(
      _run(kernel, ['optional', '--scope', kSelectionDefaultScope]),
      throwsA(isA<CliException>()),
    );
    expect(kernel.reads.queries, isEmpty);
  });

  test('failed grade-major dropdown permits a search without that filter', () async {
    final kernel = _Kernel();
    kernel.reads.scope = kSelectionDefaultScope;
    await _run(kernel, ['optional']);
    expect(kernel.reads.queries.single.njzy, isEmpty);

    kernel.reads.queries.clear();
    await expectLater(
      _run(kernel, ['optional', '--njzy', '2026|DEMO']),
      throwsA(isA<CliException>()),
    );
    expect(kernel.reads.queries, isEmpty);
  });

  test('cross-term search still requires a grade-major choice', () async {
    final kernel = _Kernel();
    kernel.reads.scope = kSelectionScopeCrossTerm;
    await expectLater(_run(kernel, ['optional']), throwsA(isA<CliException>()));
    expect(kernel.reads.queries, isEmpty);
  });
}

Future<CliCommandResult> _run(_Kernel kernel, List<String> args) =>
    CourseSelectionCommand().run(CliRunContext(
      kernel: kernel,
      options: parseCliArgs(['course-selection', ...args]),
      verbose: false,
      diagnostics: StringBuffer(),
    ));

class _Kernel implements AppKernel {
  final reads = _Reads();

  @override
  Future<String> resolveAccount({String? explicit}) async => 'example';

  @override
  Future<CourseSelectionApplication> courseSelectionApplication({
    required String account,
  }) async => reads;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reads implements CourseSelectionApplication {
  final queries = <OptionalCourseQuery>[];
  String? scope;

  @override
  Future<SelectionSession> session(SelectionChannel channel) async => const SelectionSession(
    xktype: 2,
    xn: '2026',
    xqM: '1',
    xqName: '第一学期',
    xnxqDesc: '示例学期',
    status: '200',
    message: '',
  );

  @override
  Future<String> studentId(SelectionSession session) async => 'example';

  @override
  Future<List<CourseScope>> scopes(SelectionChannel channel) async {
    final option = scope;
    if (option == null) {
      throw CliException(CliErrorCode.network, 'synthetic scope failure');
    }
    return [CourseScope(code: option, name: '示例范围')];
  }

  @override
  Future<List<CourseScope>> gradeMajors({
    required SelectionSession session,
    required GradeMajorQuery query,
  }) async {
    if (scope == null) return const [];
    throw CliException(CliErrorCode.network, 'synthetic grade-major failure');
  }

  @override
  Future<({List<OptionalCourse> courses, int? total})> optionalCourses({
    required SelectionSession session,
    required OptionalCourseQuery query,
  }) async {
    queries.add(query);
    return (courses: const [OptionalCourse(name: '示例课程')], total: 1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
