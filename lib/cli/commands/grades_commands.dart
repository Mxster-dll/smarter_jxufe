/// 成绩类命令：`grades`（成绩单）与 `weighted`（加权成绩/排名）。
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_grades_json.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/failed_grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade_rankings.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_exclusions.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_report.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/shared/domain/grade_change_text.dart';

/// `sjxufe grades` —— 成绩单（含汇总：加权平均分 / 平均学分绩点 / 挂科）。
///
/// 数据口径与 GUI 的成绩页**同一条链路**（`GradesRepository`）：
/// 参数 → 教务 → HTML 解析 → 账号级缓存（`gradesCache_<学号>` box）。
class GradesCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_grades',
      description: '读取 GUI 成绩页同一份本人本地成绩缓存，可选择只看不及格。此 AI 工具严格离线，不会为补缓存而联网。',
      parameters: {
        'type': 'object',
        'properties': {
          'course': {'type': 'string'},
          'semester': {'type': 'string'},
          'only_failed': {'type': 'boolean'},
          'sort': {'type': 'string', 'enum': ['score_desc', 'score_asc', 'name']},
        },
      },
    ),
    cachedByDefault: true,
    invocation: (args) {
      final course = args['course'];
      final semester = args['semester'];
      final onlyFailed = args['only_failed'];
      final sort = args['sort'];
      if ((course != null && course is! String) ||
          (semester != null && semester is! String) ||
          (onlyFailed != null && onlyFailed is! bool) ||
          (sort != null && sort is! String)) {
        throw CliUsageException('course/semester/sort 应为字符串，only_failed 应为布尔值。');
      }
      if (sort != null && !const {'score_desc', 'score_asc', 'name'}.contains(sort)) {
        throw CliUsageException('sort 只认 score_desc / score_asc / name。');
      }
      return (
        positionals: const [],
        flags: {
          'cached': 'true',
          'term': 'all',
          if (onlyFailed == true) 'only-failed': 'true',
          if (sort != null) 'sort': switch (sort) {
            'score_desc' => 'score:desc',
            'score_asc' => 'score:asc',
            _ => 'courseName:asc',
          },
        },
      );
    },
  );

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'grades';

  @override
  String get summary => '成绩单 + 汇总（平均分/绩点/挂科），默认联网刷新';

  @override
  String get usage =>
      'sjxufe grades [--term semester|year|all] [--academic-year YYYY] [--semester 1|2|stage2]\n'
      '              [--programs major,minor,micro] [--raw] [--only-failed]\n'
      '              [--sort COLUMN[:asc|desc]] [--retake-json JSON] [--no-refresh] [--cached]\n'
      '  --term         查询范围：all(默认，入学以来) / year / semester\n'
      '  --academic-year 学年起始年份，用于 year 或 semester；指定学年查学期时须同时指定 --semester\n'
      '  --semester     第一学期 1 / 第二学期 2 / 第二阶段 stage2\n'
      '  --programs     主修 major / 辅修 minor / 微专 micro，可逗号组合，默认全选\n'
      '  --raw          查询原始成绩，默认有效成绩\n'
      '  --only-failed  只看不及格\n'
      '  --sort         默认保留教务顺序；指定列默认升序（asc）\n'
      '                 courseCode / courseName / credit / category / nature / examType /\n'
      '                 score / gradePoint / creditGradePoint / contribution / semester\n'
      '  --retake-json  临时重修分数，例如 {"DEMO-CORE":95}；不保存，离线要求精确命中\n'
      '  --no-refresh   用缓存（不联网，缓存没有就报错）\n'
      '  --cached       完全离线；指定筛选后只认对应查询的缓存';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final options = ctx.options;
    final sort = options.has('sort') ? _parseSort(options.opt('sort')) : null;
    final retake = options.has('retake-json')
        ? _parseRetake(options.opt('retake-json')) : const <String, String>{};
    final timeLimit = switch (options.flags['term'] ?? 'all') {
      'year' => TimeLimit.academicYear,
      'all' => TimeLimit.sinceEnrollment,
      'semester' => TimeLimit.semester,
      _ => throw CliUsageException('--term 只认 semester / year / all。'),
    };
    final year = options.opt('academic-year');
    final academicYear = year != null && RegExp(r'^[0-9]{4}$').hasMatch(year)
        ? int.parse(year)
        : null;
    if (options.has('academic-year') &&
        (academicYear == null || academicYear < 1000 || academicYear >= 9999 ||
            timeLimit == TimeLimit.sinceEnrollment)) {
      throw CliUsageException('--academic-year 需要学年起始年份 YYYY，且只用于 year 或 semester。');
    }
    final semester = options.opt('semester');
    const semesters = {'1': '0', '2': '1', 'stage2': '2'};
    if (options.has('semester') &&
        (timeLimit != TimeLimit.semester || academicYear == null ||
            !semesters.containsKey(semester))) {
      throw CliUsageException('--semester 只认 1 / 2 / stage2，须与 --term semester 和 --academic-year 一起使用。');
    }
    if (timeLimit == TimeLimit.semester && academicYear != null && semester == null) {
      throw CliUsageException('按指定学年查学期时，须同时指定 --semester。');
    }
    const programNames = {'major', 'minor', 'micro'};
    final programs = options.has('programs')
        ? (options.opt('programs') ?? '').split(',').map((v) => v.trim()).toSet()
        : programNames;
    if (!programNames.containsAll(programs)) {
      throw CliUsageException('--programs 只认 major / minor / micro，可用逗号组合。');
    }
    final raw = switch (options.flags['raw']) {
      null || 'false' => false,
      'true' => true,
      _ => throw CliUsageException('--raw 只能是 true 或 false。'),
    };
    final onlyFailed = switch (options.flags['only-failed']) {
      null || 'false' => false,
      'true' => true,
      _ => throw CliUsageException('--only-failed 只能是 true 或 false。'),
    };
    final exact = retake.isNotEmpty ||
        ['academic-year', 'semester', 'programs', 'raw', 'only-failed'].any(options.has);
    final account = await ctx.ensureAccount();
    final params = GradesQueryParams.forSelection(
      enrollYear: await _enrollYear(ctx),
      timeLimit: timeLimit,
      academicYear: academicYear,
      semesterXq: semesters[semester],
      showRawGrade: raw,
      selectMajor: programs.contains('major'),
      selectMinor: programs.contains('minor'),
      selectWeiZhuan: programs.contains('micro'),
      onlyNotPassed: onlyFailed,
    );

    final offline = ctx.offline || ctx.options.boolOf('no-refresh');
    if (offline) {
      final repo = await ctx.kernel.gradesRepository(account: account);
      final ({GradesResult result, String key, bool exactMatch})? hit;
      try {
        hit = repo.getBestCachedGrades(params, exact: exact);
      } catch (_) {
        throw CliException(
          CliErrorCode.internal,
          '成绩缓存解析失败。',
          hint: '缓存可能来自旧版本，去掉 `--cached`/`--no-refresh` 联网重取一次即可覆盖。',
        );
      }
      if (hit == null) {
        throw CliException(
          CliErrorCode.cacheMiss,
          '本地没有这组参数的成绩缓存。',
          hint: '去掉 `--cached`/`--no-refresh` 联网取一次。',
        );
      }
      _checkRetakeCourses(retake, hit.result.grades);
      final inputs = await ctx.kernel.gradesReportInputs(account: account, cacheOnly: true);
      return _result(
        hit.result,
        source: 'cache',
        account: account,
        params: params,
        cacheKey: hit.key,
        cacheExactMatch: hit.exactMatch,
        sort: sort,
        inputs: inputs,
        retake: retake,
      );
    }

    final repo = await ctx.kernel.gradesRepository(account: account);
    final result = await repo.getGrades(params, forceRefresh: true);
    final failure = result.fold<Failure?>((f) => f, (_) => null);
    if (failure != null) {
      final ({GradesResult result, String key, bool exactMatch})? hit;
      try {
        hit = repo.getBestCachedGrades(params, exact: true);
      } catch (_) {
        // A damaged cache must not replace the original refresh error.
        throw _refreshFailure(failure);
      }
      if (hit != null) {
        _checkRetakeCourses(retake, hit.result.grades);
        final inputs = await ctx.kernel.gradesReportInputs(
          account: account,
          cacheOnly: true,
        );
        return _result(
          hit.result,
          source: 'cache',
          account: account,
          params: params,
          cacheKey: hit.key,
          cacheExactMatch: hit.exactMatch,
          refreshFailed: true,
          sort: sort,
          inputs: inputs,
          retake: retake,
        );
      }
      throw _refreshFailure(failure);
    }
    final grades = result.fold((_) => const GradesResult(grades: []), (r) => r);
    _checkRetakeCourses(retake, grades.grades);
    final inputs = await ctx.kernel.gradesReportInputs(account: account, cacheOnly: false);
    return _result(
      grades,
      source: 'network',
      account: account,
      params: params,
      sort: sort,
      inputs: inputs,
      retake: retake,
    );
  }

  static CliException _refreshFailure(Failure failure) => CliException(
    CliErrorCode.network,
    '取成绩失败：${failure.message ?? failure}',
    hint: '会话过期可重试一次；仍失败就用 `--cached` 看本地缓存。',
  );

  static Map<String, String> _parseRetake(String? raw) {
    Object? decoded;
    try {
      if (raw != null) decoded = jsonDecode(raw);
    } on FormatException {
      // Do not echo potentially private input in the usage error.
    }
    if (decoded is! Map<String, dynamic> || decoded.entries.any((entry) {
      final score = entry.value;
      return entry.key.trim().isEmpty || score is! num ||
          !GradesReport.isValidRetakeScore(score.toString());
    })) {
      throw CliUsageException('--retake-json 需要课程代码到有限数字分数的 JSON 对象。');
    }
    return decoded.map((code, score) => MapEntry(code, score.toString()));
  }

  static void _checkRetakeCourses(Map<String, String> retake, List<Grade> grades) {
    if (retake.isEmpty) return;
    final codes = grades.map((grade) => grade.courseCode).toSet();
    if (!codes.containsAll(retake.keys)) {
      throw CliUsageException('--retake-json 包含不在本次成绩结果中的课程代码。');
    }
  }

  static ({GradeSortColumn column, bool ascending}) _parseSort(String? raw) {
    final parts = raw?.split(':') ?? const <String>[];
    final column = GradeSortColumn.values.asNameMap()[parts.firstOrNull];
    final direction = parts.length == 2 ? parts.last : 'asc';
    if (column == null || parts.length > 2 || !const {'asc', 'desc'}.contains(direction)) {
      throw CliUsageException('--sort 需要成绩列名，后可接 :asc 或 :desc；见 grades --help。');
    }
    return (column: column, ascending: direction == 'asc');
  }

  static Future<String> _enrollYear(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final cached = (await ctx.kernel.readStudentInfo(
      account: account,
      offline: true,
    )).info;
    final year = (cached?.enrollYear ?? '').trim();
    if (year.isEmpty) {
      throw CliException(
        CliErrorCode.usage,
        '本地还没有学籍缓存，拿不到「入学年级」——成绩查询参数需要它。',
        hint: '先跑一次 `sjxufe student --refresh`（或 `sjxufe student --cached` 看有没有旧缓存）。',
      );
    }
    return year;
  }

  static CliCommandResult _result(
    GradesResult result, {
    required String source,
    required String account,
    required GradesQueryParams params,
    required ({PracticeCourseFilter practice, Map<String, CourseImportance>? importance}) inputs,
    required Map<String, String> retake,
    required ({GradeSortColumn column, bool ascending})? sort,
    String? cacheKey,
    bool? cacheExactMatch,
    bool refreshFailed = false,
  }) {
    final report = GradesReport(
      result.grades, practice: inputs.practice, importance: inputs.importance, retakeScores: retake,
    );
    final grades = report.sort(result.grades, sort?.column, ascending: sort?.ascending ?? true);
    final summary = _summarize(result.grades);
    final added = result.newCourseNames ?? const <String>[];
    final removed = result.removedCourseNames ?? const <String>[];
    final changeNotice = gradeChangeText(addedNames: added, removedNames: removed);
    final data = <String, Object?>{
      'count': grades.length,
      'summary': summary,
      'overview': {
        'courseCount': report.courseCount,
        'credits': report.credits,
        'weightedAverage': report.weightedAverage,
        'gpa': report.gpa,
      },
      'recommendation': switch (report.recommendation) {
        final weighted? => recommendationWeightedJson(weighted),
        null => null,
      },
      'changes': {
        'new': added,
        'removed': removed,
      },
      'changeNotice': changeNotice.isEmpty
          ? null
          : {'title': changeNotice.title, 'summary': changeNotice.summary},
      'courses': [
        for (final grade in grades)
          {
            ...grade.toMap(),
            'contribution': report.contribution(grade),
            'failed': isFailedGrade(grade),
            'courseImportance': report.courseImportance(grade)?.name,
            'simulatedScore': double.tryParse(report.simulatedScore(grade) ?? ''),
          },
      ],
    };
    return CliCommandResult(
      data,
      meta: {
        'source': source,
        'term': params.timeLimit.name,
        if (params.academicYear case final String value)
          'academicYear': int.parse(value),
        if (params.semesterXq case final String value)
          'semester': switch (value) {'0' => '1', '1' => '2', _ => 'stage2'},
        'programs': [
          if (params.selectMajor) 'major',
          if (params.selectMinor) 'minor',
          if (params.selectWeiZhuan) 'micro',
        ],
        'raw': params.showRawGrade,
        'onlyFailed': params.onlyNotPassed,
        'practiceExclusions': identical(inputs.practice, PracticeCourseFilter.fallback)
            ? 'fallback' : 'curriculum',
        'retakeSimulation': report.hasRetake,
        if (sort != null) 'sort': '${sort.column.name}:${sort.ascending ? 'asc' : 'desc'}',
        'account': account,
        'cacheKey': ?cacheKey,
        'cacheExactMatch': ?cacheExactMatch,
        if (refreshFailed) 'refreshError': CliErrorCode.network.wire,
      },
      human: [
        if (refreshFailed) '成绩刷新失败，仍显示本地缓存。',
        _human(grades, summary, report, changeNotice),
      ].join('\n'),
    );
  }

  /// 汇总口径（**给 agent 看的数**，不是教务的第二张表）：
  /// - `weightedAverage`：按学分加权、只用**数值分数**（"优秀"/"通过" 这类跳过）；
  /// - `gpa`：Σ(学分×绩点) / Σ学分；
  /// - `failedCount`：数字分数 < 60，或非数字成绩且备注含缺考的条数。
  /// 新调用应以每条记录的 `failed` 读取共享的挂科口径。
  static Map<String, Object?> _summarize(List<Grade> grades) {
    double creditSum = 0;
    double earnedSum = 0;
    double weightedScore = 0;
    double scoreCredit = 0;
    double gpaCredit = 0;
    var failed = 0;
    for (final g in grades) {
      final credit = double.tryParse(g.credit.trim()) ?? 0;
      creditSum += credit;
      earnedSum += double.tryParse(g.earnedCredit.trim()) ?? 0;
      final score = double.tryParse(g.score.trim());
      if (score != null) {
        weightedScore += score * credit;
        scoreCredit += credit;
        if (score < 60) failed++;
      } else if (g.notes.contains('缺考')) {
        failed++;
      }
      final gp = double.tryParse(g.gradePoint.trim());
      if (gp != null) gpaCredit += gp * credit;
    }
    double? round(double v) => v == 0 ? null : (v * 100).round() / 100;

    return {
      'credits': round(creditSum) ?? 0,
      'earnedCredits': round(earnedSum) ?? 0,
      'weightedAverage': scoreCredit == 0 ? null : round(weightedScore / scoreCredit),
      'gpa': creditSum == 0 ? null : round(gpaCredit / creditSum),
      'failedCount': failed,
      'courses': grades.length,
    };
  }

  static String _human(
    List<Grade> grades,
    Map<String, Object?> summary,
    GradesReport report,
    GradeChangeText changeNotice,
  ) {
    final lines = <String>[
      '共 ${grades.length} 门｜学分 ${summary['credits']}（已得 ${summary['earnedCredits']}）'
          '｜加权平均 ${summary['weightedAverage'] ?? '-'}'
          '｜平均绩点 ${summary['gpa'] ?? '-'}'
          '${(summary['failedCount'] as int) > 0 ? '｜挂科 ${summary['failedCount']}' : ''}（旧汇总）',
      if (report.courseCount > 0)
        '成绩页总览：${report.courseCount} 门｜学分 ${report.credits.toStringAsFixed(1)}'
        '｜课程加权 ${report.weightedAverage.toStringAsFixed(5)}｜GPA ${report.gpa.toStringAsFixed(2)}'
        '${report.hasRetake ? '（含临时重修）' : ''}',
      if (report.recommendation case final recommendation?)
        '推免加权（原成绩）：${recommendation.score.toStringAsFixed(5)}',
      if (!changeNotice.isEmpty) '${changeNotice.title}：${changeNotice.summary}',
      '',
    ];
    for (final g in grades) {
      final simulated = report.simulatedScore(g);
      lines.add(
        '${g.semester.padRight(4)} ${g.courseName}'
        '｜${g.score}｜${g.credit} 学分｜绩点 ${g.gradePoint}'
        '${simulated == null ? '' : '｜临时重修 $simulated'}',
      );
    }
    return lines.join('\n');
  }
}

/// `sjxufe weighted` —— 加权成绩与三类排名（班级 / 专业 / 年级）。
class WeightedCommand extends CliCommand {
  WeightedCommand({this.includeCohortSizes = true});

  final bool includeCohortSizes;

  @override
  String get name => 'weighted';

  @override
  String get summary => '加权成绩与排名（班级/专业/年级）';

  @override
  String get usage =>
      'sjxufe weighted [--type 1..7] [--cached]\n'
      '  1=课程加权(全部学年) 2=上学年 3=上学期 4=分流 5=毕业 6=辅修 7=推免（默认 1）\n'
      '  仅类型 1 同成绩页补充班级、专业和同级同院人数及排名比例。';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final type = ctx.options.intOpt('type') ?? 1;
    if (type < 1 || type > 7) {
      throw CliUsageException('--type 只认 1..7（收到 $type）');
    }
    final WeightedGrade wg;
    final Map<String, Object?> meta;
    if (ctx.offline) {
      final snapshot = await ctx.kernel.cachedWeightedGrade(
        account: account, typeId: type,
      );
      if (snapshot == null) {
        throw CliException(CliErrorCode.cacheMiss, '没有可用的该类型加权排名缓存。');
      }
      wg = snapshot.value;
      meta = {'source': 'cache', 'fetchedAt': snapshot.savedAt.toIso8601String()};
    } else {
      final repo = await ctx.kernel.weightedGradeRepository(account: account);
      final result = await repo.getWeightedGrade(typeId: type);
      wg = result.fold(
        (failure) => throw CliException(
          CliErrorCode.network, '取加权/排名失败：${failure.message}',
        ),
        (grade) => grade,
      );
      meta = {'source': 'network'};
    }
    final rankings = type == 1 && includeCohortSizes
        ? ctx.offline
            ? await ctx.kernel.cachedGradeRankings(account: account, grade: wg)
            : await ctx.kernel.gradeRankings(account: account, grade: wg)
        : null;
    final data = <String, Object?>{
      'type': type,
      'grade': wg.grade,
      'classRank': wg.classRank,
      'majorRank': wg.majorRank,
      'gradeRank': wg.gradeRank,
      if (rankings != null)
        'rankings': {
          'class': _rankingJson(rankings.classGroup),
          'major': _rankingJson(rankings.major),
          'grade': _rankingJson(rankings.gradeCollege),
        },
    };
    return CliCommandResult(
      data,
      meta: meta,
      human: '加权：${wg.grade}'
          '｜班级第 ${wg.classRank}${_rankingSuffix(rankings?.classGroup)}'
          '｜专业第 ${wg.majorRank}${_rankingSuffix(rankings?.major)}'
          '｜年级第 ${wg.gradeRank}${_rankingSuffix(rankings?.gradeCollege)}',
    );
  }

  Map<String, Object> _rankingJson(GradeRanking ranking) => {
    'total': ranking.total,
    'percent': double.parse(ranking.percentText),
    'totalSource': ranking.usesFallback ? 'fallback' : 'data-center',
  };

  String _rankingSuffix(GradeRanking? ranking) => ranking == null
      ? ''
      : ' / ${ranking.total}（${ranking.percentText}%${ranking.usesFallback ? '，回退基数' : ''}）';
}
