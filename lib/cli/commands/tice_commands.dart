import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_storage.dart';
import 'package:smarter_jxufe/features/tice/data/tice_item_readings.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';
import 'package:smarter_jxufe/features/tice/data/tice_standard_document.dart';
import 'package:smarter_jxufe/features/tice/data/tice_overall_application_service.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_overall.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_student_profile.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class TiceCommand extends CliCommand {
  @override
  String get name => 'tice';

  @override
  String get summary => '查看本人体测实测成绩与毕业总评、管理估分、离线查阅评分标准';

  @override
  String get usage =>
      'sjxufe tice [--year YYYY | overall] [--account ID]\n'
      'sjxufe tice standard --sex male|female [--kind KIND] [--cached]\n'
      'sjxufe tice original [--section intro|weights|scoring|appendix] [--cached] [--assets-dir PATH]\n'
      'sjxufe tice estimate list [--year YYYY] [--account ID] [--cached]\n'
      'sjxufe tice estimate preview [--year YYYY] --kind KIND (--raw NUMBER_OR_TIME | --score NUMBER) [--account ID] [--cached]\n'
      'sjxufe tice estimate put --year YYYY --kind KIND --raw NUMBER_OR_TIME\n'
      'sjxufe tice estimate put --year YYYY --kind KIND --score NUMBER\n'
      'sjxufe tice estimate remove --year YYYY --kind KIND\n'
      'sjxufe tice estimate remove-year --year YYYY';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) {
    final rest = options.rest;
    if (rest.isNotEmpty && const {'standard', 'original'}.contains(rest.first)) {
      return CliCachedMode.readOnly;
    }
    return rest.length == 2 &&
            rest[0] == 'estimate' &&
            const {'list', 'preview'}.contains(rest[1])
        ? CliCachedMode.readOnly
        : CliCachedMode.unavailable;
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final opts = ctx.options;
    if (opts.rest.isNotEmpty) {
      if (opts.rest.first == 'standard') return _runStandard(opts);
      if (opts.rest.first == 'original') return _runOriginal(ctx);
    }
    const accepted = {
      'year', 'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose',
      'cached', 'no-refresh', 'kind', 'raw', 'score',
    };
    final estimateMode = opts.rest.isNotEmpty && opts.rest.first == 'estimate';
    final overallMode = opts.rest.length == 1 && opts.rest.single == 'overall';
    if ((opts.rest.isNotEmpty && !overallMode && !estimateMode) ||
        opts.flags.keys.any((key) => !accepted.contains(key)) ||
        (overallMode && opts.has('year')) ||
        (opts.has('account') && (opts.opt('account')?.trim().isEmpty ?? true))) {
      throw CliUsageException(usage);
    }
    final currentYear = currentSchoolTerm(
      ctx.now,
      terms: AppKernel.offlineSemesterTerms(),
    ).xn;
    if (estimateMode) return _runEstimate(ctx, currentYear);

    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final explicitYear = opts.has('year')
        ? _parseYear(opts.intOpt('year'))
        : null;
    final profile = (await ctx.kernel.read(
      account,
      allowProfileRefresh: !ctx.offline,
    ))?.profile;
    if (profile == null) {
      throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。',
          hint: '先用同一账号刷新教务学籍（sjxufe student --refresh）。');
    }

    try {
      if (overallMode) {
        final report = await ctx.kernel.ticeOverallReport(
          account,
          currentYear: currentYear,
        );
        if (report == null) {
          throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。');
        }
        return _overallResult(report);
      }
      final requestedYear = _validateYear(
        profile,
        explicitYear ??
            ticeDefaultTestYear(_runYears(profile, currentYear), currentYear),
        currentYear,
      );
      final isFuture = requestedYear > currentYear;
      final result = isFuture
          ? const TiceResult(kind: TiceResultKind.noRecord, message: '未来学年尚无实测成绩。')
          : await ctx.kernel.ticeYearResult(account, requestedYear);
      if (result == null) {
        throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。');
      }
      final estimates = await ctx.kernel.ticeEstimates(account, year: requestedYear);
      if (estimates == null) {
        throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。');
      }
      return CliCommandResult({
        'requestedYear': requestedYear,
        'kind': result.kind.name,
        'message': result.ok ? '' : result.message,
        'yearReport': _yearReportJson(
          requestedYear, result.resultForYear(requestedYear), estimates,
          sex: profile.sex ?? TiceSex.male,
          level: _yearLevel(profile, requestedYear, currentYear),
        ),
        'years': [
          for (final row in result.years) {
            'year': row.year,
            'totalScore': row.totalScore,
            'totalGrade': row.totalGrade,
            'items': [
              for (final item in row.items) {
                'code': item.code,
                'name': item.name,
                'result': item.result,
                'score': item.score,
                'grade': item.grade,
              },
            ],
          },
        ],
      }, meta: {'source': isFuture ? 'local' : 'network'});
    } on TiceRequestException {
      // 远端解析错误可能含原始正文，不能写进命令输出。
      throw CliException(CliErrorCode.network, '体测服务请求失败或响应格式异常。');
    }
  }

  void _validateReferenceOptions(CliOptions opts, Set<String> extra) {
    const common = {
      'data-dir', 'json', 'human', 'verbose', 'cached', 'no-refresh', 'timeout',
    };
    if (opts.rest.length != 1 ||
        opts.flags.keys.any((key) => !common.contains(key) && !extra.contains(key))) {
      throw CliUsageException(usage);
    }
  }

  CliCommandResult _runStandard(CliOptions opts) {
    _validateReferenceOptions(opts, const {'sex', 'kind'});
    final sex = switch (opts.opt('sex')) {
      'male' => TiceSex.male,
      'female' => TiceSex.female,
      _ => throw CliUsageException('--sex 要填写 male 或 female。'),
    };
    final kind = _parseKind(opts.opt('kind'));
    if (opts.has('kind') && kind == null) {
      throw CliUsageException('--kind 要填写项目枚举名、接口代码或中文名。');
    }
    return CliCommandResult({
      'sex': sex.name,
      'items': [
        for (final item in kind == null ? TiceItemKind.values : [kind])
          _standardItemJson(item, sex),
      ],
    }, meta: const {'source': 'built-in'});
  }

  Future<CliCommandResult> _runOriginal(CliRunContext ctx) async {
    final opts = ctx.options;
    _validateReferenceOptions(opts, const {'section', 'assets-dir'});
    final sectionId = opts.opt('section');
    final sections = TiceStandardSection.values;
    final section = sections.where((s) => s.name == sectionId).firstOrNull;
    if (opts.has('section') && section == null) throw CliUsageException(usage);
    final dir = opts.opt('assets-dir');
    if (opts.has('assets-dir') && (dir == null || dir.trim().isEmpty)) {
      throw CliUsageException('--assets-dir 要填写资产目录路径。');
    }
    try {
      final document = await ctx.kernel.ticeStandardDocument(assetsDirOverride: dir);
      return CliCommandResult({
        'title': document.title,
        'source': document.source,
        'sha256': document.sha256,
        'sections': [
          for (final entry in sections)
            {'id': entry.name, 'label': entry.label, 'heading': entry.heading},
        ],
        'section': section?.name,
        'blocks': document.blocks(section),
      }, meta: const {'source': 'assets'});
    } catch (_) {
      throw CliException(CliErrorCode.unavailable, '读不到体测标准原文的随包资源。',
          hint: '请带上随包 assets/，必要时用 --assets-dir 指定。');
    }
  }

  Future<CliCommandResult> _runEstimate(
    CliRunContext ctx,
    int currentYear,
  ) async {
    final opts = ctx.options;
    final args = opts.rest;
    if (args.length != 2 || args[0] != 'estimate') {
      throw CliUsageException(usage);
    }
    final action = args[1];
    const common = {
      'year', 'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose',
      'cached', 'no-refresh', 'kind', 'raw', 'score',
    };
    if (!const {'list', 'preview', 'put', 'remove', 'remove-year'}.contains(action) ||
        opts.flags.keys.any((key) => !common.contains(key))) {
      throw CliUsageException(usage);
    }
    if (action == 'list' &&
        (opts.has('kind') || opts.has('raw') || opts.has('score'))) {
      throw CliUsageException(usage);
    }
    if (action == 'remove-year' &&
        (opts.has('kind') || opts.has('raw') || opts.has('score'))) {
      throw CliUsageException(usage);
    }
    if (action == 'remove' &&
        (opts.has('raw') || opts.has('score'))) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final profile = await ctx.kernel.cachedTiceProfile(account);
    if (profile == null) {
      throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。',
          hint: '先用同一账号刷新教务学籍（sjxufe student --refresh）。');
    }
    final year = _validateYear(
      profile,
      opts.has('year') ? _parseYear(opts.intOpt('year')) : currentYear,
      currentYear,
    );

    if (action == 'list') {
      final estimates = await ctx.kernel.ticeEstimates(account, year: year);
      if (estimates == null) {
        throw CliException(CliErrorCode.unavailable, '未找到可确认属于本人的体测学号。');
      }
      return CliCommandResult({
        'year': year,
        'count': estimates.length,
        'estimates': [
          for (final entry in estimates.entries)
            _estimateJson(entry.key, entry.value),
        ],
      }, meta: const {'source': 'local'});
    }

    if (action == 'remove-year') {
      final removed = await ctx.kernel.removeTiceEstimateYear(
        account,
        year: year,
      );
      return CliCommandResult({
        'removed': removed,
        'year': year,
      }, meta: const {'source': 'local'});
    }

    final kind = _parseKind(opts.opt('kind'));
    if (kind == null) {
      throw CliUsageException('--kind 要填写项目枚举名、接口代码或中文名。');
    }
    if (action == 'remove') {
      final removed = await ctx.kernel.removeTiceEstimate(
        account,
        year: year,
        kind: kind,
      );
      return CliCommandResult({
        'removed': removed,
        'year': year,
        'kind': _wireKind(kind),
        'code': kind.code,
      }, meta: const {'source': 'local'});
    }
    final hasRaw = opts.has('raw');
    final hasScore = opts.has('score');
    if (action == 'preview' && hasRaw == hasScore) {
      throw CliUsageException('preview 需要在 --raw 与 --score 中恰好选一项。');
    }
    if (!hasRaw && !hasScore) {
      throw CliUsageException('put 至少需要 --raw 或 --score。');
    }
    final raw = hasRaw ? parseTiceRaw(kind, opts.opt('raw') ?? '') : null;
    final score = hasScore ? parseTiceScore(opts.opt('score') ?? '') : null;
    if ((hasRaw && raw == null) || (hasScore && score == null)) {
      throw CliUsageException('--raw 与 --score 必须是有限数字；耐力跑也可用 分:秒。');
    }
    final estimate = _completeEstimate(
      profile,
      level: _yearLevel(profile, year, currentYear),
      kind: kind,
      raw: raw,
      score: score,
    );
    if (action == 'preview') {
      return CliCommandResult({
        'previewOnly': true,
        'year': year,
        ..._estimateJson(kind, estimate),
      }, meta: const {'source': 'local'});
    }
    ctx.ensureActive();
    await ctx.kernel.putTiceEstimate(
      account,
      year: year,
      kind: kind,
      estimate: estimate,
    );
    return CliCommandResult({
      'changed': true,
      'year': year,
      ..._estimateJson(kind, estimate),
    }, meta: const {'source': 'local'});
  }

  CliCommandResult _overallResult(TiceOverallReadResult report) {
    final overall = report.overall;
    return CliCommandResult({
      'years': [
        for (var index = 0; index < overall.runs.length; index++)
          {
            'year': overall.runs[index].year,
            'actualTotal': overall.runs[index].actualTotal,
            'actualGrade': overall.runs[index].actualGrade,
            'projectedTotal': overall.runs[index].projectedTotal,
            'effective': overall.runs[index].effective,
            'source': overall.runs[index].sourceLabel,
            'scoredItems': overall.runs[index].scoredItems,
            'estimatedItems': overall.runs[index].estimatedItems,
            'weight': TiceOverall.weightAt(index),
            'kind': report.results[overall.runs[index].year]?.kind.name ??
                TiceResultKind.noRecord.name,
          },
      ],
      'overall': overall.overall,
      'passed': overall.passed,
      'coverage': overall.coverageHint,
      'missing': overall.missingHint,
      'remainingTargetScore': overall.remainingTargetScore,
      if (report.notice != null) 'notice': report.notice,
    }, meta: const {'source': 'network+local-estimates'});
  }
}

int _parseYear(int? year) {
  if (year == null || year < 2000 || year > 9999) {
    throw CliUsageException('--year 要填写四位学年起始年。');
  }
  return year;
}

int _validateYear(TiceStudentProfile profile, int year, int currentYear) {
  if (profile.enrollYear != null && year < profile.enrollYear!) {
    throw CliUsageException('--year 不能早于本人入学学年。');
  }
  if (year > currentYear && !_runYears(profile, currentYear).contains(year)) {
    throw CliUsageException('未来学年必须是本人的四次体测测试学年之一。');
  }
  return year;
}

List<int> _runYears(TiceStudentProfile profile, int currentYear) =>
    ticeOverallRunYears(
      enrollYear: profile.enrollYear,
      studyYears: profile.studyYears,
      currentYear: currentYear,
    );

TiceYearLevel _yearLevel(TiceStudentProfile profile, int year, int currentYear) =>
    TiceYearLevel.ofGrade(year - _runYears(profile, currentYear).first + 1);

Map<String, Object?> _yearReportJson(
  int year,
  TiceYearResult? actual,
  Map<TiceItemKind, TiceEstimate> estimates, {
  required TiceSex sex,
  required TiceYearLevel level,
}) {
  final run = ticeScoreRunFromResult(
    year: year,
    actual: actual,
    estimates: {
      for (final entry in estimates.entries)
        if (entry.value.score != null) entry.key: entry.value.score!,
    },
  );
  return {
    'year': year,
    'sex': sex.name,
    'level': level.name,
    'actualTotal': run.actualTotal,
    'actualGrade': run.actualGrade,
    'effective': run.effective,
    'projectedTotal': run.projectedTotal,
    'source': run.sourceLabel,
    'scoredItems': run.scoredItems,
    'estimatedItems': run.estimatedItems,
    'items': [
      for (final item in ticeItemReadings(actual, estimates))
        {
          'kind': _wireKind(item.kind),
          'label': item.kind.labelFor(sex),
          'unit': item.kind.unitFor(sex),
          'raw': item.raw,
          'score': item.score,
          'grade': item.grade,
          'estimated': item.estimated,
          'actualRaw': item.actualRaw,
          'actualScore': item.actualScore,
          'standardBandIndex': ticeStandardBandIndex(
            item.kind, sex, level, raw: item.raw, score: item.score,
          ),
        },
    ],
  };
}

TiceItemKind? _parseKind(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  for (final kind in TiceItemKind.values) {
    if (kind.code.toLowerCase() == value.toLowerCase() ||
        _wireKind(kind).toLowerCase() == value.toLowerCase() ||
        kind.name == value ||
        TiceSex.values.any((sex) => kind.labelFor(sex) == value)) {
      return kind;
    }
  }
  return null;
}

Map<String, Object?> _standardItemJson(TiceItemKind kind, TiceSex sex) => {
  'kind': _wireKind(kind),
  'code': kind.code,
  'label': kind.labelFor(sex),
  'unit': kind.unitFor(sex),
  'weightPercent': kind.weightPercent,
  'comparison': kind == TiceItemKind.bmi
      ? 'range'
      : (kind.lowerIsBetter ? 'at_most' : 'at_least'),
  if (kind == TiceItemKind.bmi)
    'bands': [
      for (final band in ticeBmiBands(sex))
        {'score': band.score, 'label': band.label, 'range': band.range},
    ]
  else
    'levels': [
      for (final level in TiceYearLevel.values)
        {
          'id': level.name,
          'label': level.label,
          'bands': [
            for (final band in ticeItemStandardOf(kind, sex, level)!.bands)
              {
                'score': band.score,
                'value': band.value,
                'displayValue': kind == TiceItemKind.enduranceRun
                    ? formatTiceRunSeconds(band.value)
                    : ticeNumberText(band.value),
              },
          ],
        },
    ],
};

String _wireKind(TiceItemKind kind) => switch (kind) {
  TiceItemKind.bmi => 'bmi',
  TiceItemKind.vitalCapacity => 'vitalCapacity',
  TiceItemKind.sprint50 => 'sprint50',
  TiceItemKind.sitReach => 'sitReach',
  TiceItemKind.standingJump => 'standingJump',
  TiceItemKind.pullUpSitUp => 'pullUpSitUp',
  TiceItemKind.enduranceRun => 'enduranceRun',
};

Map<String, Object?> _estimateJson(
  TiceItemKind kind,
  TiceEstimate estimate,
) => {
  'kind': _wireKind(kind),
  'code': kind.code,
  'name': kind.name,
  'raw': estimate.raw,
  'score': estimate.score,
};

TiceEstimate _completeEstimate(
  TiceStudentProfile profile, {
  required TiceYearLevel level,
  required TiceItemKind kind,
  required double? raw,
  required double? score,
}) {
  final boundedScore = score == null ? null : clampTiceEstimateScore(score);
  if (raw != null && boundedScore != null) {
    return TiceEstimate(raw: raw, score: boundedScore);
  }
  final sex = profile.sex;
  if (sex == null) {
    throw CliException(CliErrorCode.unavailable, '学籍缓存缺少性别，无法按标准表换算估分。');
  }
  if (raw != null) {
    final computed = ticeEstimateScoreForRaw(kind, sex, level, raw);
    if (computed == null) {
      throw CliException(CliErrorCode.unavailable, '找不到该项目对应的体测标准表。');
    }
    return TiceEstimate(raw: raw, score: computed);
  }
  final rawValue = ticeEstimateRawForScore(kind, sex, level, boundedScore!);
  if (rawValue == null) {
    throw CliException(CliErrorCode.unavailable, '找不到该项目对应的体测标准表。');
  }
  return TiceEstimate(raw: rawValue, score: boundedScore);
}
