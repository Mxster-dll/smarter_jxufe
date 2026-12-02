import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

/// Stable JSON projection for the GUI-shared real-time progress aggregate.
Map<String, Object?> readCreditProgressJson(ReadCreditProgressBundle bundle) => {
  'actualMetCount': bundle.actualMetCount,
  'remoteMetCount': bundle.remoteMetCount,
  'completedCount': bundle.completedCount,
  'creditGranted': bundle.creditGranted,
  'creditStatus': bundle.creditText,
  'parts': [
    for (final part in bundle.parts)
      {
        'kind': part.kind.name,
        'label': part.kind.label,
        'requirement': part.requirementText,
        'actualMet': part.actualMet,
        'remoteMet': part.remoteMet,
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
            },
        ],
      },
  ],
};

class ReadCreditCommand extends CliCommand {
  @override
  String get name => 'read-credit';

  @override
  String get summary => '查看阅读学分规则、平台总览、实时进度或单项明细';

  @override
  String get usage =>
      'sjxufe read-credit [score|progress] [--account ID]\n'
      '  sjxufe read-credit detail KIND [--account ID] [--show-sensitive]\n'
      '  sjxufe read-credit rules [--cached]   查看学分说明，无需登录。';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      _isRules(options.rest) ? CliCachedMode.readOnly : CliCachedMode.unavailable;

  static bool _isRules(List<String> rest) =>
      rest.length == 1 && rest.single == 'rules';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rest = ctx.options.rest;
    if (_isRules(rest)) {
      return CliCommandResult({
        'rules': [
          for (final rule in readCreditRules)
            {'title': rule.title, 'body': rule.body},
        ],
        'notice': readCreditNotice,
        'updateHint': readCreditUpdateHint,
      }, meta: {'source': 'built-in'});
    }
    final detail = rest.isNotEmpty && rest.first == 'detail';
    final progress = rest.length == 1 && rest.single == 'progress';
    final score = rest.isEmpty || (rest.length == 1 && rest.single == 'score');
    if (!score && !progress && (!detail || rest.length != 2)) {
      throw CliUsageException(usage);
    }
    final kind = detail ? _kind(rest[1]) : null;
    if (detail && (kind == null || !kind.hasDetail)) {
      throw CliUsageException('KIND 须为 ordinary、classic、libraryEdu 或 infoLiteracy。');
    }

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
      );
    }
    final repository = await ctx.kernel.readCreditRepository(
      account: account.cardNumber,
    );
    if (detail) {
      final value = await repository.fetchDetail(account.cardNumber, kind!);
      final identityColumns = <int>{
        for (var i = 0; i < value.headers.length; i++)
          if (kReadCreditIdentityHeaders.any(value.headers[i].contains)) i,
      };
      return CliCommandResult({
        'kind': kind.name,
        'label': kind.label,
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
        if (ctx.options.boolOf('show-sensitive'))
          'identity': [
            for (final field in value.identity)
              {'label': field.label, 'value': field.value},
          ],
      }, meta: {'source': 'network', 'scope': 'single-section'});
    }

    final value = await repository.fetchScore(account.cardNumber);
    return CliCommandResult({
      'creditGranted': value.creditGranted,
      'creditStatus': value.creditText,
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
    }, meta: {'source': 'network'});
  }

  ReadCreditKind? _kind(String raw) {
    for (final kind in ReadCreditKind.values) {
      if (kind.name == raw || kind.detailSegment == raw) return kind;
    }
    return null;
  }
}
