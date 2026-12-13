import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/course_selection_commands.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_queries.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final fallback in [false, true]) {
    test('optional to sections round trip with fallback=$fallback', () async {
      final kernel = _SelectionKernel();
      final reads = kernel.reads;
      if (!fallback) {
        reads.options = const [CourseScope(code: 'zxggrx', name: '公共任选')];
      }
      Future<CliCommandResult> run(List<String> argv) => CourseSelectionCommand().run(
        CliRunContext(
          kernel: kernel,
          options: parseCliArgs(argv),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      );
      final listed = await run([
        'course-selection', 'optional', '--channel', 'cross-grade', '--human',
      ]);
      expect(reads.sectionQueries, isEmpty);
      final rows = listed.data['courses'] as List;
      expect(rows, hasLength(3));
      expect(rows[1]['sectionsArgv'], isNull);
      expect(rows[2]['sectionsArgv'], isNull);
      final argv = rows.first['sectionsArgv'] as List<String>;
      expect(argv.contains('--scope'), !fallback);
      expect(listed.human, contains("'--course-name=--help 选修'"));
      if (fallback) expect(listed.human, isNot(contains('--scope')));
      final sections = await run(argv);
      final query = reads.sectionQueries.single;
      expect(query.channel, SelectionChannel.crossGrade);
      expect(query.scope, fallback ? 'zxbnj' : 'zxggrx');
      expect(query.scope, listed.data['scope']);
      expect(query.internalCode, '001');
      expect(query.courseName, '--help 选修');
      expect(sections.data['windowOpen'], isFalse);
    });
  }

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
  final reads = _SelectionReads();

  @override
  Future<String> resolveAccount({String? explicit}) async => 'example';

  @override
  Future<CourseSelectionApplication> courseSelectionApplication({
    required String account,
  }) async => reads;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _SelectionReads implements CourseSelectionApplication {
  List<CourseScope> options = const [];
  final sectionQueries = <CourseSectionQuery>[];

  @override
  Future<SelectionSession> session(SelectionChannel channel) async => SelectionSession(
    xktype: channel.xktype,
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
  Future<List<CourseScope>> scopes(SelectionChannel channel) async => options;

  @override
  Future<List<CourseScope>> gradeMajors({
    required SelectionSession session,
    required GradeMajorQuery query,
  }) async => const [];

  @override
  Future<({List<OptionalCourse> courses, int? total})> optionalCourses({
    required SelectionSession session,
    required OptionalCourseQuery query,
  }) async => (
    courses: const [
      OptionalCourse(name: '--help 选修', internalCode: '001'),
      OptionalCourse(name: '已选示例', internalCode: '002', status: '已选'),
      OptionalCourse(name: '缺码示例', internalCode: ' '),
    ],
    total: 3,
  );

  @override
  Future<List<CourseSection>> sections({
    required SelectionSession session,
    required CourseSectionQuery query,
  }) async {
    sectionQueries.add(query);
    return const [];
  }

  @override
  Future<SelectionResult> result() async => SelectionResult.empty;

  @override
  Future<SelectionResult> history({SelectionSession? planSession}) async =>
      SelectionResult.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
