import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_detail_ownership.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_exception.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

export 'package:smarter_jxufe/features/read_credit/domain/read_credit_detail_ownership.dart'
    show ReadCreditIdentityMismatchException, readCreditIdentityMatches;

const _readCreditRulesArgv = ['read-credit', 'rules', '--cached'];

/// Stable JSON projection for the GUI-shared real-time progress aggregate.
Map<String, Object?> readCreditProgressJson(ReadCreditProgressBundle bundle) => {
  'actualMetCount': bundle.actualMetCount,
  'remoteMetCount': bundle.remoteMetCount,
  'completedCount': bundle.completedCount,
  'creditPartCount': bundle.creditParts.length,
  'creditGranted': bundle.creditGranted,
  'creditStatusKnown': bundle.creditStatusKnown,
  'creditStatus': bundle.creditText,
  'creditStatusLabel': bundle.creditStatusLabel,
  'creditDescription': readCreditProgressDescription,
  'progressNote': readCreditProgressNote,
  'cultureNote': bundle.partOf(ReadCreditKind.culture) == null
      ? null
      : readCreditCultureNote,
  'cultureStatusLabel': bundle.partOf(ReadCreditKind.culture)?.remoteOutcomeLabel,
  'rulesShortcut': {
    'label': readCreditRulesTitle,
    'argv': _readCreditRulesArgv,
  },
  'parts': [
    for (final part in bundle.parts)
      {...readCreditPartJson(part), 'open': _progressDestinationJson(part.kind)},
  ],
};

/// Human-readable counterpart of [readCreditProgressJson], using the same
/// aggregate and status rules as the GUI progress cards.
String readCreditProgressText(ReadCreditProgressBundle bundle) => [
  '阅读学分：${bundle.creditStatusLabel}',
  readCreditProgressDescription,
  '四部分完成：${bundle.completedCount}/${bundle.creditParts.length} · '
      '实际达标：${bundle.actualMetCount} · 平台达标：${bundle.remoteMetCount}',
  readCreditProgressNote,
  for (final part in bundle.parts) ...[
    '',
    '${part.kind.label} · ${part.requirementText}',
    if (part.kind == ReadCreditKind.culture) ...[
      '  $readCreditCultureNote',
      '  平台：${part.remoteOutcomeLabel}'
          '${part.remoteStatusText.isEmpty ? '' : '（${part.remoteStatusText}）'}',
    ] else ...[
      '  完成状态：${switch (_completionOutcome(part)) {
        true => '已完成',
        false => '未完成',
        null => '未取得',
      }}',
      '  ${part.actualBadge}；${part.platformBadge}'
          '${part.remoteStatusText.isEmpty ? '' : '（${part.remoteStatusText}）'}',
    ],
    for (final bar in part.bars) ...[
      _progressBarText(bar, part.remoteMet),
      if (bar.actualNote case final note?) '    $note',
    ],
    for (final line in part.lines) '  $line',
    if (part.actualSourceNote case final note?) '  实际口径：$note',
    if (_progressDestination(part.kind) case final destination?)
      '  查看：sjxufe ${destination.argv.join(' ')}',
  ],
  '',
  '$readCreditRulesTitle：sjxufe ${_readCreditRulesArgv.join(' ')}',
].join('\n');

String _progressBarText(ReadCreditProgressBar bar, bool? remoteMet) {
  final platform = bar.effectiveRemoteText(remoteMet: remoteMet);
  return '  ${bar.label}：实际 ${bar.actualText}'
      '${platform == null ? '' : '；平台 $platform'}';
}

Map<String, Object?>? _progressDestinationJson(ReadCreditKind kind) {
  final destination = _progressDestination(kind);
  if (destination == null) return null;
  return {'target': destination.target.name, 'argv': destination.argv};
}

({ReadCreditProgressDestination target, List<String> argv})?
_progressDestination(ReadCreditKind kind) {
  final destination = readCreditProgressDestination(kind);
  if (destination == null) return null;
  final argv = switch (destination) {
    ReadCreditProgressDestination.cxstar => ['cxstar', 'screen'],
    ReadCreditProgressDestination.platformDetail => ['read-credit', 'detail', kind.name],
    ReadCreditProgressDestination.libraryEducation => ['library-edu', 'screen'],
  };
  return (target: destination, argv: argv);
}

bool? _completionOutcome(ReadCreditPartProgress part) =>
    part.actualMet ?? part.remoteMet;

Map<String, Object?> readCreditPartJson(ReadCreditPartProgress part) => {
  'kind': part.kind.name,
  'label': part.kind.label,
  'requirement': part.requirementText,
  'actualMet': part.actualMet,
  'remoteMet': part.remoteMet,
  if (part.kind != ReadCreditKind.culture) ...{
    'actualBadge': part.actualBadge,
    'platformBadge': part.platformBadge,
  },
  'completed': part.kind == ReadCreditKind.culture
      ? null
      : readCreditPartCompleted(part),
  // The legacy boolean follows the GUI ring. Expose the outcome separately.
  'completionStatus': part.kind == ReadCreditKind.culture
      ? null
      : switch (_completionOutcome(part)) {
          true => 'complete',
          false => 'incomplete',
          null => 'unknown',
        },
  'remoteStatus': part.remoteStatusText,
  'actualSource': part.actualSourceNote,
  'lines': part.lines,
  'bars': [
    for (final bar in part.bars)
      {
        'label': bar.label,
        'actual': bar.actual,
        'remote': bar.remote,
        'target': bar.target,
        'unit': bar.unit,
        'actualNote': bar.actualNote,
        'remoteNote': bar.remoteNote,
        'actualReached': bar.actualReached,
        'remoteReached': bar.remoteReached,
        'actualRatio': bar.actualRatio,
        'actualText': bar.actualText,
        'effectiveRemoteRatio': bar.effectiveRemoteRatio(remoteMet: part.remoteMet),
        'effectiveRemoteText': bar.effectiveRemoteText(remoteMet: part.remoteMet),
      },
  ],
};

Map<String, Object?> readCreditScoreJson(ReadCreditScore value) {
  final overview = ReadCreditProgressBundle(creditText: value.creditText);
  return {
    'creditGranted': value.creditGranted,
    'creditStatusKnown': overview.creditStatusKnown,
    'creditStatus': value.creditText,
    'creditStatusLabel': overview.creditStatusLabel,
    'passedCount': value.passedCount,
    'items': [
      for (final item in value.items)
        {
          'kind': item.kind.name,
          'label': item.kind.label,
          'passed': item.passed,
          'status': item.statusText,
          'updatedAt': item.updatedAt,
          'counts': [
            for (final count in item.counts)
              {'label': count.label, 'value': count.value},
          ],
          'hasDetail': item.hasDetail,
        },
    ],
  };
}

String _readCreditScoreText(ReadCreditScore score) {
  final overview = ReadCreditProgressBundle(creditText: score.creditText);
  return [
    '阅读学分：${overview.creditStatusLabel}',
    if (score.items.isEmpty) '平台暂无分项状态',
    for (final item in score.items)
      [
        item.kind.label,
        item.statusText.isNotEmpty ? item.statusText : switch (item.passed) {
          true => '通过',
          false => '未通过',
          null => '未提供',
        },
        if (item.updatedAt case final date? when date.isNotEmpty) '更新于 $date',
        for (final count in item.counts) '${count.label}：${count.value}',
      ].join(' · '),
  ].join('\n');
}

Map<String, Object?> readCreditRulesJson() => {
  'title': readCreditRulesTitle,
  'subtitle': readCreditRulesSubtitle,
  'rules': [
    for (final rule in readCreditRules) {'title': rule.title, 'body': rule.body},
  ],
  'notice': readCreditNotice,
  'updateHint': readCreditUpdateHint,
};

String readCreditRulesText() => [
  readCreditRulesTitle,
  readCreditRulesSubtitle,
  for (final (index, rule) in readCreditRules.indexed) ...[
    '',
    '${index + 1}. ${rule.title}',
    rule.body,
  ],
  '',
  readCreditNotice,
  readCreditUpdateHint,
].join('\n');

/// Same record and summary projection for standalone and embedded detail views.
Map<String, Object?> readCreditDetailJson(
  ReadCreditDetail value, {
  required bool showSensitive,
}) {
  final summary = value.summary;
  final identityColumns = <int>{
    for (var i = 0; i < value.headers.length; i++)
      if (isReadCreditIdentityHeader(value.headers[i])) i,
  };
  return {
    'kind': value.kind.name,
    'label': value.kind.label,
    'summary': {
      'recordCount': value.rows.length,
      'booksRead': ?summary.booksRead,
      'readingSeconds': ?summary.readingSeconds,
      'videosWatched': ?summary.videosWatched,
      'learningSeconds': ?summary.learningSeconds,
      'passedAttempts': ?summary.passedAttempts,
    },
    'highlights': summary.highlights,
    if (value.emptyState case final empty?)
      'emptyState': {'title': empty.title, 'message': empty.message},
    'records': [
      for (final record in value.records)
        {
          'title': record.title,
          'fields': [
            for (final field in record.fields)
              {'label': field.label, 'value': field.value},
          ],
        },
    ],
    'headers': [
      for (var i = 0; i < value.headers.length; i++)
        if (!identityColumns.contains(i)) value.headers[i],
    ],
    'rows': [
      for (final row in value.rows)
        [
          for (var i = 0; i < row.length && i < value.headers.length; i++)
            if (!identityColumns.contains(i)) row[i],
        ],
    ],
    if (showSensitive)
      'identity': [
        for (final field in value.identity)
          {'label': field.label, 'value': field.value},
      ],
  };
}

String _readCreditDetailText(ReadCreditDetail detail, {required bool showSensitive}) {
  final empty = detail.emptyState;
  return [
    '${detail.kind.label}明细',
    if (empty != null) ...[empty.title, empty.message] else ...[
      detail.recordCountText,
      ...detail.summary.highlights,
      if (showSensitive)
        for (final field in detail.identity) '${field.label}：${field.value}',
      for (final record in detail.records) ...[
        '',
        record.title,
        for (final field in record.fields) '  ${field.label}：${field.value}',
      ],
    ],
  ].join('\n');
}

class ReadCreditCommand extends CliCommand {
  @override
  String get name => 'read-credit';

  @override
  String get summary => '查看阅读学分规则、平台总览、实时进度或单项明细';

  @override
  String get usage =>
      'sjxufe read-credit [score|progress] [--account ID]\n'
      '  sjxufe read-credit detail KIND [--account ID] [--show-sensitive --force]\n'
      '  sjxufe read-credit rules [--cached]   查看学分说明，无需登录。';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      _isRules(options.rest) ? CliCachedMode.readOnly : CliCachedMode.unavailable;

  static bool _isRules(List<String> rest) =>
      rest.length == 1 && rest.single == 'rules';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    final rules = _isRules(rest);
    final detail = rest.isNotEmpty && rest.first == 'detail';
    final progress = rest.length == 1 && rest.single == 'progress';
    final score = rest.isEmpty || (rest.length == 1 && rest.single == 'score');
    if (!rules && !score && !progress && (!detail || rest.length != 2)) {
      throw CliUsageException(usage);
    }
    final kind = detail ? _kind(rest[1]) : null;
    if (detail && (kind == null || !kind.hasDetail)) {
      throw CliUsageException('KIND 须为 ordinary、classic、libraryEdu 或 infoLiteracy。');
    }
    if (ctx.options.boolOf('show-sensitive') && !detail) {
      throw CliUsageException('--show-sensitive 仅用于 read-credit detail。');
    }
    if (ctx.options.has('show-sensitive') != ctx.options.boolOf('show-sensitive') ||
        ctx.options.has('force') != ctx.options.boolOf('force') ||
        ctx.options.boolOf('show-sensitive') != ctx.options.boolOf('force') ||
        (ctx.options.has('force') && !detail)) {
      throw CliUsageException('阅读学分身份信息须在 detail 中同时指定 --show-sensitive 与 --force。');
    }

    if (rules) {
      return CliCommandResult(
        readCreditRulesJson(),
        meta: {'source': 'built-in'},
        human: readCreditRulesText(),
      );
    }

    try {
      return await _readOnline(ctx, progress: progress, detailKind: kind);
    } on ReadCreditApiException {
      throw CliException(CliErrorCode.network, '阅读学分平台读取失败，请稍后重试。');
    } on ReadCreditIdentityMismatchException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message,
          details: const {'reason': 'identity_mismatch'});
    }
  }

  Future<CliCommandResult> _readOnline(
    CliRunContext ctx, {
    required bool progress,
    required ReadCreditKind? detailKind,
  }) async {
    final accountId = await ctx.ensureAccount();
    final account = await ctx.kernel.savedAccount(accountId);
    if (account == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    if (progress) {
      final bundle = await ctx.kernel.readCreditProgress(
        account: account.cardNumber,
      );
      return CliCommandResult(
        readCreditProgressJson(bundle),
        meta: {'source': 'live-aggregate'},
        human: readCreditProgressText(bundle),
      );
    }
    final repository = await ctx.kernel.readCreditRepository(
      account: account.cardNumber,
    );
    if (detailKind != null) {
      final value = await repository.fetchDetail(account.cardNumber, detailKind);
      final showSensitive = ctx.options.boolOf('show-sensitive');
      if (showSensitive && !readCreditIdentityMatches(value, account.cardNumber)) {
        throw const ReadCreditIdentityMismatchException();
      }
      return CliCommandResult(
        readCreditDetailJson(value, showSensitive: showSensitive),
        meta: {'source': 'network', 'scope': 'single-section'},
        human: _readCreditDetailText(value, showSensitive: showSensitive),
      );
    }

    final value = await repository.fetchScore(account.cardNumber);
    return CliCommandResult(
      readCreditScoreJson(value),
      meta: {'source': 'network'},
      human: _readCreditScoreText(value),
    );
  }

  ReadCreditKind? _kind(String raw) {
    for (final kind in ReadCreditKind.values) {
      if (kind.name == raw || kind.detailSegment == raw) return kind;
    }
    return null;
  }
}
