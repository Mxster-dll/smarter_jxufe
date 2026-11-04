/// 成绩类命令：`grades`（成绩单）与 `weighted`（加权成绩/排名）。
library;

import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_local_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grade.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_result.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';

/// `sjxufe grades` —— 成绩单（含汇总：加权平均分 / 平均学分绩点 / 挂科）。
///
/// 数据口径与 GUI 的成绩页**同一条链路**（`GradesRepository`）：
/// 参数 → 教务 → HTML 解析 → 账号级缓存（`gradesCache_<学号>` box）。
class GradesCommand extends CliCommand {
  @override
  String get name => 'grades';

  @override
  String get summary => '成绩单 + 汇总（平均分/绩点/挂科），默认联网刷新';

  @override
  String get usage =>
      'sjxufe grades [--term semester|year|all] [--only-failed] [--no-refresh] [--cached]\n'
      '  --term         查询范围：semester(默认) / year / all(入学以来)\n'
      '  --only-failed  只看不及格\n'
      '  --no-refresh   用缓存（不联网，缓存没有就报错）\n'
      '  --cached       等价于本地缓存读取（完全离线）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final params = GradesQueryParams(
      enrollYear: await _enrollYear(ctx),
      timeLimit: switch (ctx.options.optOr('term', 'all')) {
        'year' => TimeLimit.academicYear,
        'all' => TimeLimit.sinceEnrollment,
        'semester' => TimeLimit.semester,
        final other => throw CliUsageException(
          '--term 只认 semester / year / all（收到 "$other"）',
        ),
      },
      onlyNotPassed: ctx.options.boolOf('only-failed'),
    );

    final offline = ctx.offline || ctx.options.boolOf('no-refresh');
    if (offline) {
      final box = await ctx.kernel.accountBox('gradesCache', account: account);
      final hit = _readBestCached(box, params);
      if (hit == null) {
        throw CliException(
          CliErrorCode.cacheMiss,
          '本地没有这组参数的成绩缓存。',
          hint: '去掉 `--cached`/`--no-refresh` 联网取一次。',
        );
      }
      return _result(
        hit.result,
        source: 'cache',
        account: account,
        params: params,
        cacheKey: hit.key,
      );
    }

    final repo = await ctx.kernel.gradesRepository(account: account);
    final result = await repo.getGrades(params, forceRefresh: true);
    final failure = result.fold<Object?>((f) => f, (_) => null);
    if (failure != null) {
      throw CliException(
        CliErrorCode.network,
        '取成绩失败：${(failure as dynamic).message ?? failure}',
        hint: '会话过期可重试一次；仍失败就用 `--cached` 看本地缓存。',
      );
    }
    return _result(
      result.fold((_) => const GradesResult(grades: []), (r) => r),
      source: 'network',
      account: account,
      params: params,
    );
  }

  /// 读「最合适的那份缓存」。
  ///
  /// 为什么不能只按精确参数取：GUI 默认查「学期」，agent 默认查「入学以来」，
  /// 两者是**不同的缓存键**。要求 agent 先猜出 GUI 上次用了哪组参数不合理，
  /// 所以退一步按优先级挑：
  /// ① 本次参数精确命中 → 最准；
  /// ② `sinceEnrollment`（入学以来）→ 覆盖面最大，通常也最有用；
  /// ③ 任意一份 → 有总比没有强。
  /// 用了哪一份会写进 `meta.cacheKey`，agent 能看到数据来源。
  static ({GradesResult result, String key})? _readBestCached(
    Box<String> box,
    GradesQueryParams params,
  ) {
    final exactKey = GradesLocalDataSource.cacheKey(params);
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith('grades|'))
        .toList();

    String? picked;
    if (keys.contains(exactKey)) {
      picked = exactKey;
    } else {
      picked = keys.where((k) => k.contains('|sinceEnrollment|')).firstOrNull;
      picked ??= keys.isEmpty ? null : keys.first;
    }
    if (picked == null) return null;
    final raw = box.get(picked);
    if (raw is! String || raw.isEmpty) return null;
    return (result: _decodeCached(raw), key: picked);
  }

  static GradesResult _decodeCached(String raw) {
    // 缓存里存的就是 `GradesResult.toMap()` 的 JSON（不带 diff 字段）。
    // 直接走领域模型自己的容错解析，避免在 CLI 里手搓一份。
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('顶层不是对象');
      return GradesResult.fromMap(decoded.cast<String, dynamic>());
    } catch (e) {
      throw CliException(
        CliErrorCode.internal,
        '成绩缓存解析失败：$e',
        hint: '缓存可能来自旧版本，去掉 `--cached` 联网重取一次即可覆盖。',
      );
    }
  }

  static Future<String> _enrollYear(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final repo = await ctx.kernel.studentInfoRepository(account: account);
    final cached = repo.getCachedStudentInfo().fold((_) => null, (i) => i);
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
    String? cacheKey,
  }) {
    final grades = result.grades;
    final summary = _summarize(grades);
    final data = <String, Object?>{
      'count': grades.length,
      'summary': summary,
      'changes': {
        'new': result.newCourseNames ?? const <String>[],
        'removed': result.removedCourseNames ?? const <String>[],
      },
      'courses': [for (final g in grades) _courseJson(g)],
    };
    return CliCommandResult(
      data,
      meta: {
        'source': source,
        'term': params.timeLimit.name,
        'onlyFailed': params.onlyNotPassed,
        'account': account,
        if (cacheKey != null) 'cacheKey': cacheKey,
      },
      human: _human(grades, summary),
    );
  }

  static Map<String, Object?> _courseJson(Grade g) => {
    'courseCode': g.courseCode,
    'courseName': g.courseName,
    'score': g.score,
    'credit': g.credit,
    'earnedCredit': g.earnedCredit,
    'gradePoint': g.gradePoint,
    'examType': g.examType,
    'nature': g.nature,
    'category': g.category,
    'semester': g.semester,
    'notes': g.notes,
  };

  /// 汇总口径（**给 agent 看的数**，不是教务的第二张表）：
  /// - `weightedAverage`：按学分加权、只用**数值分数**（"优秀"/"通过" 这类跳过）；
  /// - `gpa`：Σ(学分×绩点) / Σ学分；
  /// - `failedCount`：分数 < 60 或绩点 = 0（含"缺考"）的条数。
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

  static String? _human(List<Grade> grades, Map<String, Object?> summary) {
    final lines = <String>[
      '共 ${grades.length} 门｜学分 ${summary['credits']}（已得 ${summary['earnedCredits']}）'
          '｜加权平均 ${summary['weightedAverage'] ?? '-'}'
          '｜平均绩点 ${summary['gpa'] ?? '-'}'
          '${(summary['failedCount'] as int) > 0 ? '｜挂科 ${summary['failedCount']}' : ''}',
      '',
    ];
    for (final g in grades) {
      lines.add(
        '${g.semester.padRight(4)} ${g.courseName}'
        '｜${g.score}｜${g.credit} 学分｜绩点 ${g.gradePoint}',
      );
    }
    return lines.join('\n');
  }
}

/// `sjxufe weighted` —— 加权成绩与三类排名（班级 / 专业 / 年级）。
class WeightedCommand extends CliCommand {
  @override
  String get name => 'weighted';

  @override
  String get summary => '加权成绩与排名（班级/专业/年级）';

  @override
  String get usage =>
      'sjxufe weighted [--type 1..7]\n'
      '  1=课程加权(全部学年) 2=上学年 3=上学期 4=分流 5=毕业 6=辅修 7=推免（默认 1）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final type = ctx.options.intOpt('type') ?? 1;
    if (type < 1 || type > 7) {
      throw CliUsageException('--type 只认 1..7（收到 $type）');
    }
    final repo = await ctx.kernel.weightedGradeRepository(account: account);
    final result = await repo.getWeightedGrade(typeId: type);
    final failure = result.fold<Object?>((f) => f, (_) => null);
    if (failure != null) {
      throw CliException(
        CliErrorCode.network,
        '取加权/排名失败：${(failure as dynamic).message ?? failure}',
      );
    }
    final wg = result.fold((_) => null, (w) => w);
    if (wg == null) {
      throw CliException(CliErrorCode.network, '教务没有返回加权/排名数据。');
    }
    final data = <String, Object?>{
      'type': type,
      'grade': wg.grade,
      'classRank': wg.classRank,
      'majorRank': wg.majorRank,
      'gradeRank': wg.gradeRank,
    };
    return CliCommandResult(
      data,
      meta: {'source': 'network'},
      human: '加权：${wg.grade}｜班级第 ${wg.classRank}｜专业第 ${wg.majorRank}｜年级第 ${wg.gradeRank}',
    );
  }
}
