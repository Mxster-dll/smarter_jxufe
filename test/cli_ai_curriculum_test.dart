import 'dart:convert';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_cli_tools.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/assessment_method.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_nature.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/credit_hour.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/curriculum_repository.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

Course _course(String code, String name, double credit, String category,
    CourseRequirement requirement, {String sub = 'Track-A', String? tertiary}) => Course(
  code: code, name: name, credit: credit, mainCategory: category, subCategory: sub,
  tertiaryCategory: tertiary, requirement: requirement, nature: CourseNature.theory,
  creditHour: const CreditHour(total: 32, lecture: 32, weekly: 2),
  importance: CourseImportance.core, assessmentMethod: AssessmentMethod.exam,
  identification: '',
);

class _Repository extends Fake implements CurriculumRepository {
  _Repository(this.rows);
  final List<Course> rows;

  @override
  Future<Either<Failure, Curriculum>> getCurriculumIn(
    int year, College college, Major major, {
    bool forceRefresh = false, bool cacheOnly = false,
  }) async {
    expect(cacheOnly, isTrue);
    return Right(Curriculum(year: year, collegeName: college.name, majorName: major.name, courses: rows));
  }

  @override
  Future<Either<Failure, List<String>>> getCourseSemestersIn(
    int year, College college, Major major, {
    bool forceRefresh = false, bool cacheOnly = false,
  }) async {
    expect(cacheOnly, isTrue);
    return Right([for (var i = 0; i < rows.length; i++) '${year + i}-${year + i + 1}学年第一学期']);
  }
}

class _Kernel extends Fake implements AppKernel {
  _Kernel(List<Course> rows) : repository = _Repository(rows);
  final _Repository repository;

  @override
  Future<String> resolveAccount({String? explicit}) async => '2202500001';

  @override
  Future<CurriculumKey?> myPlanKey({String? account, bool cacheOnly = false}) async =>
      CurriculumKey(year: 2025, college: College('c', '示例学院', 'C'),
        major: Major(id: 'm', name: '示例专业', code: 'M', year: 2025, collegeName: '示例学院'));

  @override
  Future<CurriculumRepository> curriculumRepository({String? account}) async => repository;
}

void main() {
  final command = CurriculumCommand();
  final sample = [
    _course('DS-1', '数据基础', 2, '专业基础', CourseRequirement.elective),
    _course('DS-1', '数据专题', 5, '专业方向', CourseRequirement.restricted, tertiary: '拓展'),
    _course('EN-1', '写作', 6, '数据素养', CourseRequirement.compulsory),
    _course('ART-1', '设计', 4, '专业方向', CourseRequirement.elective, sub: '数据专题'),
  ];
  CliRunContext context(List<Course> courses, [Map<String, String> flags = const {}]) =>
      CliRunContext(kernel: _Kernel(courses), verbose: false, diagnostics: StringBuffer(),
        options: CliOptions(flags: {'cached': 'true', ...flags}, positionals: ['curriculum']),
        commandRegistry: [command]);

  Future<AiToolResult> call(Map<String, Object?> args, {List<Course>? rows}) =>
      AiCliToolSet(parent: context(rows ?? sample), account: '2202500001').execute(
        AiToolCall(id: 'c', name: 'get_curriculum', arguments: jsonEncode(args)));

  test('published schema and course-name, code, main category and requirement intersections', () async {
    final props = command.aiToolDescriptor!.spec.parameters['properties'] as Map;
    expect(props.keys, containsAll(['query', 'group', 'filter', 'course', 'requirement', 'category', 'limit']));
    expect(props['limit'], containsPair('default', 80));
    expect(props['limit'], containsPair('maximum', 300));
    final byName = await call({'course': ' 数据 '});
    expect(byName.ui?['count'], 2);
    expect(byName.content, contains('数据基础（DS-1）'));
    expect(byName.content, contains('数据专题（DS-1）'));
    expect(byName.content, isNot(contains('写作（')));
    expect(byName.content, isNot(contains('设计（')));
    final byCode = await call({'course': 'S-1', 'requirement': '限选课', 'category': '方向'});
    expect(byCode.ui?['count'], 1);
    expect(byCode.content, contains('数据专题（DS-1）5 学分 · 限选课 · 专业方向 / Track-A / 拓展 · 理论课程 · 主干课程 · 考试'));
    expect(byCode.content, isNot(contains('数据基础（')));
    expect(byCode.content, contains('共 4 门课 / 17 学分'));
    expect(byCode.content, contains('专业方向：2 门 / 9 学分'));
  });

  test('global credit order and limit precede grouping; legacy filters intersect', () async {
    final ranked = await call({'limit': 2});
    expect(ranked.ui?['count'], 4);
    expect(ranked.content.indexOf('· 写作（'), greaterThanOrEqualTo(0));
    expect(ranked.content.indexOf('· 数据专题（'), greaterThan(ranked.content.indexOf('· 写作（')));
    expect(ranked.content, isNot(contains('设计（')));
    final args = {'query': 'track-a', 'filter': 'elective', 'group': 'term'};
    final legacy = await call({...args, 'limit': 1});
    expect(legacy.ui?['count'], 2);
    expect(legacy.content, contains('2 门 / 7 学分，下面只列学分最高的 1 门'));
    expect(legacy.content, contains('数据专题（DS-1）'));
    expect(legacy.content, contains('按开课学期（清单序号）'));
    expect(legacy.content, contains('2026-2027'));
    expect(legacy.content, isNot(contains('2025-2026')));
    final intersect = await call({...args, 'requirement': '选修课', 'category': '基础'});
    expect(intersect.ui?['count'], 1);
    expect(intersect.content, contains('数据基础（DS-1）'));
    expect(intersect.content, isNot(contains('数据专题（')));
    final native = await executeCliCommand(command, context(sample, args));
    expect(native.data['courses'], hasLength(4));
    expect((native.data['browse'] as Map)['matchedCount'], 2);
    expect((native.data['browse'] as Map)['sections'], hasLength(2));
  });

  test('no match retains the full summary without exposing an unrelated course', () async {
    for (final args in [
      {'category': 'Track-A'}, {'course': 'ds-1'}, {'course': 'EN-1', 'requirement': '选修课'},
    ]) {
      final result = await call(args);
      expect(result.ok, isTrue);
      expect(result.content, contains('没有符合条件的课程'));
      expect(result.content, contains('共 4 门课 / 17 学分'));
      expect(result.content, isNot(contains('（DS-1）')));
      expect(result.content, isNot(contains('（EN-1）')));
    }
  });

  test('default 80 and explicit 300 preserve whole ranked rows on a larger plan', () async {
    final many = [for (var i = 1; i <= 301; i++)
      _course('DEMO-$i', '示例课程$i', i.toDouble(), '通识', CourseRequirement.free)];
    for (final limit in [80, 300]) {
      final result = await call({if (limit != 80) 'limit': limit}, rows: many);
      expect(result.ui?['count'], 301);
      expect(RegExp(r'· 示例课程\d+（').allMatches(result.content), hasLength(limit));
      expect(result.content, contains('示例课程${302 - limit}（'));
      expect(result.content, isNot(contains('示例课程${301 - limit}（')));
    }
    for (final invalid in [0, 301, 1.5]) {
      expect((await call({'limit': invalid})).ok, isFalse);
    }
  });
}
