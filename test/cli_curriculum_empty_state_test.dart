import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_local_datasource.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/assessment_method.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_nature.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/credit_hour.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/practice_curriculum_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_browse.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_local_datasource.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  for (final (args, emptyTheory, guidance) in [
    (<String>[], true, '可能是教务还没下发这一版理论课程表，或者它只有实践环节。'),
    (['--query', ' 实训 '], false, '没有匹配「实训」的课程（共 1 门）—— 可以试课程名 / 课程代码 / 课程类别。'),
    (['--filter', 'core'], false, '当前筛选下没有课程（共 1 门）。'),
  ]) {
    test('curriculum reports $guidance and retains JSON data', () async {
      final directory = await Directory.systemTemp.createTemp('sjxufe-plan-');
      addTearDown(() => directory.delete(recursive: true));

      Future<String> run(String format) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runCli(
          [
            'curriculum',
            '--year',
            '2024',
            '--college-code',
            'C-01',
            '--major-code',
            'M-01',
            '--with-practice',
            '--cached',
            format,
            ...args,
          ],
          out: out,
          err: err,
          openKernel: ({dataDir, account}) =>
              _openPlan(directory.path, emptyTheory),
        );
        expect(code, 0, reason: '$out\n$err');
        return out.toString();
      }

      final human = await run('--human');
      expect(human, contains(guidance));
      if (emptyTheory || args.contains('--query')) {
        expect(human, contains('示例实训'));
      }
      final data = jsonDecode(await run('--json'))['data'] as Map;
      expect(data['courses'], hasLength(emptyTheory ? 0 : 1));
      expect(
        data['browse']['emptyState']['reason'],
        emptyTheory ? 'no_courses' : 'no_matches',
      );
      expect(data['practice']['stages'].single['name'], '示例实训');
    });
  }

  test(
    'curriculum JSON distinguishes empty tables from empty search results',
    () {
      for (final (total, matched, filtered, courseReason, practiceReason) in [
        (0, 0, false, 'no_courses', 'no_stages'),
        (0, 0, true, 'no_courses', 'no_stages'),
        (2, 0, true, 'no_matches', 'no_matches'),
        (2, 1, true, null, null),
      ]) {
        final courses = curriculumBrowseJson(
          CurriculumBrowseResult(
            sections: const [],
            totalCount: total,
            totalCredits: total.toDouble(),
            matchedCount: matched,
            matchedCredits: matched.toDouble(),
            filtered: filtered,
          ),
        );
        final practice = practiceBrowseJson(
          PracticeBrowseResult(
            groups: const [],
            totalCount: total,
            totalCredits: total.toDouble(),
            matchedCount: matched,
            matchedCredits: matched.toDouble(),
            filtered: filtered,
          ),
        );
        for (final (json, reason) in [
          (courses, courseReason),
          (practice, practiceReason),
        ]) {
          expect(json['totalCount'], total);
          expect(json['matchedCount'], matched);
          if (reason == null) {
            expect(json.containsKey('emptyState'), isFalse);
          } else {
            final state = json['emptyState'] as Map<String, String>;
            expect(state['reason'], reason);
            expect(state['message'], isNotEmpty);
          }
        }
      }
    },
  );
}

Future<AppKernel> _openPlan(String path, bool emptyTheory) async {
  const account = Account(
    cardNumber: '2202500001',
    password: 'Test123456',
    displayName: '',
  );
  const college = '示例学院';
  const major = '示例专业';
  final kernel = await AppKernel.open(dataDir: path);
  await (await kernel.accountRepository()).saveAccount(account);
  await kernel.setCurrentAccount(account.cardNumber);
  await CollegeLocalDataSource(
    await kernel.typedBox<College>(collegeBoxName),
  ).saveCollege(College('demo', college, 'C-01'));
  await MajorLocalDataSource(
    await kernel.typedBox<Major>(majorBoxName),
  ).saveMajor(
    Major(
      id: 'demo',
      name: major,
      code: 'M-01',
      year: 2024,
      collegeName: college,
    ),
  );
  await CurriculumLocalDataSource(
    await kernel.typedBox<Curriculum>(curriculumBoxName),
  ).saveCurriculum(
    year: 2024,
    collegeName: college,
    majorName: major,
    curriculum: Curriculum(
      year: 2024,
      collegeName: college,
      majorName: major,
      courses: [
        if (!emptyTheory)
          const Course(
            code: 'DEMO-PLAN',
            name: '示例课程',
            credit: 2,
            creditHour: CreditHour(total: 32, lecture: 32, weekly: 2),
            mainCategory: '示例大类',
            subCategory: '示例分类',
            tertiaryCategory: null,
            requirement: CourseRequirement.compulsory,
            nature: CourseNature.theory,
            importance: CourseImportance.general,
            assessmentMethod: AssessmentMethod.exam,
            identification: '',
          ),
      ],
    ),
  );
  await PracticeCurriculumLocalDataSource(
    await kernel.box(practiceCurriculumBoxName),
  ).save(
    year: 2024,
    collegeName: college,
    majorName: major,
    curriculum: const PracticeCurriculum(
      year: 2024,
      collegeName: college,
      majorName: major,
      stages: [
        PracticeStage(
          index: 1,
          code: 'DEMO-STAGE',
          name: '示例实训',
          credit: 1,
          category: '实训',
        ),
      ],
    ),
  );
  return kernel;
}
