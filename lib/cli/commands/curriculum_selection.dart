import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

const _planFlags = ['year', 'college-code', 'major-code'];
const curriculumPlanUsage =
    '[--year YYYY --college-code CODE --major-code CODE]';

String _requiredOption(CliRunContext ctx, String name) {
  final value = ctx.options.opt(name)?.trim();
  if (value == null || value.isEmpty) {
    throw CliUsageException('缺少 --$name。');
  }
  return value;
}

int _year(CliRunContext ctx) {
  final raw = _requiredOption(ctx, 'year');
  final year = int.tryParse(raw);
  if (raw.length != 4 || year == null || year < 1000) {
    throw CliUsageException('--year 要填写四位年级年份。');
  }
  return year;
}

CliErrorCode _missing(CliRunContext ctx) =>
    ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.unavailable;

Future<List<College>> _colleges(
  CliRunContext ctx,
  String account, {
  bool refresh = false,
}) async {
  final repo = await ctx.kernel.collegeRepository(account: account);
  final result = await repo.getAllCollege(
    cacheOnly: ctx.offline,
    forceRefresh: refresh,
  );
  return result.fold(
    (failure) => throw CliException(
      ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.network,
      '读取学院目录失败：${failure.message}',
    ),
    (rows) {
      if (ctx.offline && rows.isEmpty) {
        throw CliException(CliErrorCode.cacheMiss, '没有学院目录缓存。');
      }
      return rows;
    },
  );
}

Future<List<Major>> _majors(
  CliRunContext ctx,
  String account,
  College college,
  int year, {
  bool refresh = false,
}) async {
  final repo = await ctx.kernel.majorRepository(account: account);
  final result = await repo.getAllMajorIn(
    college,
    year: year,
    cacheOnly: ctx.offline,
    forceRefresh: refresh,
  );
  return result.fold(
    (failure) => throw CliException(
      ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.network,
      '读取专业目录失败：${failure.message}',
    ),
    (rows) {
      if (ctx.offline && rows.isEmpty) {
        throw CliException(CliErrorCode.cacheMiss, '没有该学院和年级的专业目录缓存。');
      }
      return rows;
    },
  );
}

T _byCode<T>(
  CliRunContext ctx,
  Iterable<T> rows,
  String code,
  String Function(T) codeOf,
  String label,
) {
  final matches = rows.where((row) => codeOf(row) == code).take(2).toList();
  if (matches.isEmpty) {
    throw CliException(_missing(ctx), '目录里没有代码为 $code 的$label。');
  }
  if (matches.length != 1) {
    throw CliException(CliErrorCode.unavailable, '代码 $code 对应多个$label。');
  }
  return matches.single;
}

Future<({String account, CurriculumKey key})> readCurriculumSelection(
  CliRunContext ctx,
) async {
  if (_planFlags.any(ctx.options.has)) {
    final year = _year(ctx);
    final collegeCode = _requiredOption(ctx, 'college-code');
    final majorCode = _requiredOption(ctx, 'major-code');
    final account = await ctx.ensureAccount();
    final college = _byCode(
      ctx,
      await _colleges(ctx, account),
      collegeCode,
      (c) => c.code,
      '学院',
    );
    final major = _byCode(
      ctx,
      await _majors(ctx, account, college, year),
      majorCode,
      (m) => m.code,
      '专业',
    );
    return (
      account: account,
      key: CurriculumKey(year: year, college: college, major: major),
    );
  }
  final account = await ctx.ensureAccount();
  final key = await ctx.kernel.myPlanKey(
    account: account,
    cacheOnly: ctx.offline,
  );
  if (key == null) {
    throw CliException(
      _missing(ctx),
      '定位不到本专业（需要学籍缓存里的入学年级 / 学院 / 专业，且教务列表里能对上号）。',
      hint: '先运行 sjxufe student --refresh 补充学籍缓存，或显式指定年级、学院代码和专业代码。',
    );
  }
  return (account: account, key: key);
}

Future<CliCommandResult> readCurriculumDirectory(CliRunContext ctx) async {
  final args = ctx.options.rest;
  if (args.length != 1 || !const ['colleges', 'majors'].contains(args.first)) {
    throw CliUsageException('培养方案目录仅支持 colleges 或 majors。');
  }
  final showMajors = args.single == 'majors';
  if (ctx.options.has('major-code') ||
      (!showMajors && _planFlags.any(ctx.options.has))) {
    throw CliUsageException(
      'colleges 不选方案；majors 只填写 --year 和 --college-code。',
    );
  }
  final year = showMajors ? _year(ctx) : null;
  final collegeCode = showMajors ? _requiredOption(ctx, 'college-code') : null;
  final account = await ctx.ensureAccount();
  final refresh = !ctx.offline && ctx.options.boolOf('refresh');
  final colleges = await _colleges(
    ctx,
    account,
    refresh: refresh && !showMajors,
  );
  final meta = {
    'source': ctx.offline
        ? 'cache'
        : refresh
        ? 'network'
        : 'cache-or-network',
  };
  if (year == null || collegeCode == null) {
    final student = (await ctx.kernel.studentInfoRepository(
      account: account,
    )).getCachedStudentInfo().fold((_) => null, (info) => info);
    final years = curriculumCohortYears(
      int.tryParse(student?.enrollYear ?? ''),
    );
    return CliCommandResult(
      {
        'years': years,
        'colleges': [
          for (final row in colleges) {'code': row.code, 'name': row.name},
        ],
      },
      meta: meta,
      human: [
        '年级：${years.join('、')}',
        for (final row in colleges) '${row.code}\t${row.name}',
      ].join('\n'),
    );
  }
  final college = _byCode(ctx, colleges, collegeCode, (c) => c.code, '学院');
  final rows = await _majors(ctx, account, college, year, refresh: refresh);
  return CliCommandResult(
    {
      'year': year,
      'college': {'code': college.code, 'name': college.name},
      'majors': [
        for (final row in rows) {'code': row.code, 'name': row.name},
      ],
    },
    meta: meta,
    human: [
      '$year 级 · ${college.name}',
      for (final row in rows) '${row.code}\t${row.name}',
    ].join('\n'),
  );
}
