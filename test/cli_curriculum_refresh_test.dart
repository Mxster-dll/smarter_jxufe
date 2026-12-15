import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_commands.dart';
import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/college/data/datasources/college_local_datasource.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/major/data/datasources/major_local_datasource.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _otherAccount = '2202500002';
const _diagnostic = 'synthetic-private-upstream-detail';
const _semester = '2025-2026学年第一学期';

void main() {
  late Directory testDataDir;

  setUp(() async {
    testDataDir = await Directory.systemTemp.createTemp(
      'sjxufe-curriculum-test-',
    );
    final kernel = await AppKernel.open(dataDir: testDataDir.path);
    addTearDown(() async {
      await AppKernel.current?.close();
      await testDataDir.delete(recursive: true);
    });

    final college = College('college', '示例学院', 'C-01');
    final major = Major(
      id: 'major',
      name: '示例专业',
      code: 'M-01',
      year: 2025,
      collegeName: college.name,
    );
    final majors = MajorLocalDataSource(
      await kernel.typedBox<Major>(majorBoxName),
    );
    await majors.saveMajor(major);
    await majors.saveMajor(
      Major(
        id: 'other-major',
        name: '另一专业',
        code: 'M-02',
        year: 2025,
        collegeName: college.name,
      ),
    );
    await CollegeLocalDataSource(
      await kernel.typedBox<College>(collegeBoxName),
    ).saveCollege(college);
    final store = await kernel.imsSessionStore();
    for (final account in [_account, _otherAccount]) {
      await store.write(account, 'synthetic-session');
    }

    await HttpOverrides.runZoned(() async {
      final adapter = _CurriculumAdapter([
        _theoryHtml(semester: '2024-2025学年第二学期'),
      ]);
      (await kernel.imsDio(account: _account)).httpClientAdapter = adapter;
      final repo = await kernel.curriculumRepository(account: _account);
      final key = CurriculumKey(year: 2025, college: college, major: major);
      final result = await repo.getCurriculumIn(
        key.year,
        key.college,
        key.major,
      );
      expect(result.isRight(), isTrue, reason: result.toString());
    }, createHttpClient: (_) => throw StateError('Unexpected live request'));
    await kernel.close();
  });

  Future<CliCommandResult> run(
    _CurriculumAdapter adapter, {
    String account = _account,
    String major = 'M-01',
    bool cached = false,
  }) async {
    return HttpOverrides.runZoned(() async {
      final kernel = await AppKernel.open(dataDir: testDataDir.path);
      final diagnostics = StringBuffer();
      try {
        (await kernel.imsDio(account: account)).httpClientAdapter = adapter;
        final ctx = CliRunContext(
          kernel: kernel,
          options: parseCliArgs([
            'curriculum',
            '--account',
            account,
            '--year',
            '2025',
            '--college-code',
            'C-01',
            '--major-code',
            major,
            '--refresh',
            '--with-practice',
            if (cached) '--cached',
          ]),
          verbose: true,
          diagnostics: diagnostics,
        );
        return await executeCliCommand(CurriculumCommand(), ctx);
      } finally {
        expect(diagnostics.toString(), isNot(contains(_diagnostic)));
        await kernel.close();
      }
    }, createHttpClient: (_) => throw StateError('Unexpected live request'));
  }

  test(
    'failed theory refresh retains cached theory and continues both reads',
    () async {
      final adapter = _CurriculumAdapter([
        null,
        _theoryHtml(credit: 3),
        _practiceHtml,
      ]);
      final result = await run(adapter);

      final data = jsonDecode(jsonEncode(result.data));
      expect(adapter.requests, ['2508', '2508', '2509']);
      expect(result.meta['source'], 'cache');
      expect(result.meta['refreshError'], {
        'code': 'network_failed',
        'message': '培养方案理论课程刷新失败，当前显示缓存。',
      });
      expect(data['courses'].single['credit'], 2);
      expect(data['courses'].single['term'], _semester);
      expect(data['termsError'], isNull);
      expect(data['practice']['stageCount'], 1);
      expect(data['theoryPracticeOverlap'], 1);
      expect(data['combinedCreditsBeforeDeduplication'], 3);
      expect(data['practiceError'], isNull);
    },
  );

  test(
    'term and practice failures remain independent after fallback',
    () async {
      final adapter = _CurriculumAdapter([null, null, null]);
      final result = await run(adapter);

      final data = jsonDecode(jsonEncode(result.data));
      expect(adapter.requests, ['2508', '2508', '2509']);
      expect(data['termsError'], 'unavailable');
      expect(data['courses'].single['term'], isNull);
      expect(data['practiceError'], 'network_failed');
      expect(data['practice'], isNull);
      expect(data['theoryPracticeOverlap'], isNull);
      expect(result.human, contains('理论课程刷新失败，当前显示缓存'));
      expect(result.human, contains('开课学期没取到'));
      expect(result.human, contains('实践环节未取到'));
      expect(result.human, isNot(contains(_diagnostic)));
      expect(jsonEncode(result.data), isNot(contains(_diagnostic)));
    },
  );

  test('term retry cannot assign terms from a different theory row', () async {
    final result = await run(
      _CurriculumAdapter([
        null,
        _theoryHtml(course: '[1002]另一课程'),
        _practiceHtml,
      ]),
    );

    final data = jsonDecode(jsonEncode(result.data));
    expect(data['courses'].single['code'], '1001');
    expect(data['courses'].single['term'], isNull);
    expect(data['termsError'], 'unavailable');
    expect(data['practice']['stageCount'], 1);
  });

  test('practice failure preserves independently refreshed terms', () async {
    final adapter = _CurriculumAdapter([_theoryHtml(), _theoryHtml(), null]);
    final result = await run(adapter);
    final data = jsonDecode(jsonEncode(result.data));

    expect(adapter.requests, ['2508', '2508', '2509']);
    expect(result.meta['source'], 'network');
    expect(result.meta['refreshError'], isNull);
    expect(data['courses'].single['term'], _semester);
    expect(data['termsError'], isNull);
    expect(data['practiceError'], 'network_failed');
  });

  test(
    'failed refresh rejects caches from a different account or plan',
    () async {
      final otherAccount = _CurriculumAdapter([null]);
      final otherPlan = _CurriculumAdapter([null]);
      final networkFailure = isA<CliException>()
          .having((error) => error.code, 'code', CliErrorCode.network)
          .having(
            (error) => error.message,
            'message',
            isNot(contains(_diagnostic)),
          );
      await expectLater(
        run(otherAccount, account: _otherAccount),
        throwsA(networkFailure),
      );
      await expectLater(run(otherPlan, major: 'M-02'), throwsA(networkFailure));
      expect(otherAccount.requests, ['2508']);
      expect(otherPlan.requests, ['2508']);
    },
  );

  test(
    'cached mode takes precedence over refresh and makes no requests',
    () async {
      final adapter = _CurriculumAdapter([]);
      final result = await run(adapter, cached: true);

      expect(result.meta['source'], 'cache');
      expect(result.meta['refreshError'], isNull);
      expect(result.data['practiceError'], 'cache_miss');
      expect(adapter.requests, isEmpty);
    },
  );
}

class _CurriculumAdapter implements HttpClientAdapter {
  _CurriculumAdapter(this.responses);

  final List<String?> responses;
  final requests = <String?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final index = requests.length;
    requests.add(options.uri.queryParameters['tableId']);
    final html = responses[index];
    if (html == null) throw StateError(_diagnostic);
    return ResponseBody.fromString(
      html,
      200,
      headers: {
        'content-type': ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _theoryHtml({
  String course = '[1001]示例课程',
  int credit = 2,
  String semester = _semester,
}) =>
    '''
<table><thead><tr>
<th>学年学期</th><th>课程</th><th>学分</th><th>课程类别</th><th>课程地位</th>
<th>考核方式</th><th>总学时</th><th>讲授学时</th><th>实验学时</th>
<th>实践学时</th><th>其它学时</th><th>周学时</th><th>标识</th>
</tr></thead><tbody><tr>
<td>$semester</td><td>$course</td><td>$credit</td><td>专业/基础/必修</td><td>主干课程</td>
<td>考试</td><td>32</td><td>32</td><td>0</td><td>0</td><td>0</td><td>2</td><td></td>
</tr></tbody></table>''';

const _practiceHtml = '''
<table><tbody id="sdTable_tbody"><tr>
<td>1</td><td name="hj">[1001]示例课程</td><td name="xf">1</td>
</tr></tbody></table>''';
