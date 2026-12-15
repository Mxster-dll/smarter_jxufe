/// Offline CLI projection of the GUI's competition-award report.
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_calc.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_coefficient.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_range.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_record.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_standard.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_award_report.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_catalog.dart';
import 'package:smarter_jxufe/features/materials/domain/material_award_bridge.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import 'manual_record_cli.dart';
import 'material_award_edit.dart';

class CompetitionAwardCommand extends CliCommand {
  @override
  String get name => 'competition-award';

  @override
  String get summary => '查看竞赛奖励测算，管理手填记录、材料忽略状态及经验系数';

  @override
  String get usage =>
      'sjxufe competition-award '
      '[--range current-term|current-year|recent-year|all | --from YYYY-MM-DD --to YYYY-MM-DD] '
      '[--team-total] [--account ID] [--cached]\n'
      'sjxufe competition-award ranges [--cached]\n'
      'sjxufe competition-award catalog [KEYWORD] [--cached]\n'
      'sjxufe competition-award material <exclude|restore> MATERIAL_ID [--account ID]\n'
      'sjxufe competition-award coefficient set NAME FACTOR [--account ID]\n'
      'sjxufe competition-award coefficient remove-preview NAME [--account ID] [--cached]\n'
      'sjxufe competition-award coefficient remove NAME --force [--account ID]\n'
      'sjxufe competition-award record preview --values FILE [--cached]\n'
      'sjxufe competition-award record add --values FILE [--account ID]\n'
      'sjxufe competition-award record edit ID --values FILE [--account ID]\n'
      'sjxufe competition-award record remove-preview ID [--account ID] [--cached]\n'
      'sjxufe competition-award record remove ID --force [--account ID]';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) {
    if (_isRemovalPreview(options)) return cachedMode;
    return MaterialAwardEdit.matches(options) ||
            (ManualRecordCli.matches(options) &&
                !ManualRecordCli.matchesPreview(options)) ||
            _isCoefficientEdit(options)
        ? CliCachedMode.writes
        : cachedMode;
  }

  bool _isRemovalPreview(CliOptions options) =>
      const {'record', 'coefficient'}.contains(options.rest.firstOrNull) &&
      options.rest.elementAtOrNull(1) == 'remove-preview';

  bool _isCoefficientEdit(CliOptions options) =>
      options.rest.firstOrNull == 'coefficient';

  ({String name, double? factor}) _parseCoefficient(CliOptions options) {
    const allowed = {
      'account',
      'data-dir',
      'assets-dir',
      'timeout',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
      'force',
    };
    final rest = options.rest;
    final set = rest.length == 4 && rest[1] == 'set';
    final remove =
        rest.length == 3 && rest[1] == 'remove' && options.boolOf('force');
    if ((!set && !remove) ||
        (options.boolOf('force') && !remove) ||
        awardCoefficientKey(rest[2]).isEmpty ||
        options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final factor = set ? parseAwardCoefficient(rest[3]) : null;
    if (set && factor == null) {
      throw CliUsageException('赛事系数必须在 0 到 1 之间（如 0.6、60% 或 6折）。');
    }
    return (name: rest[2].trim(), factor: factor);
  }

  AwardDateRange? _parseRange(CliOptions options, DateTime now) {
    if (options.rest.isNotEmpty) throw CliUsageException(usage);
    if (options.has('range')) {
      if (options.has('from') || options.has('to')) {
        throw CliUsageException('--range 不能与 --from 或 --to 同时使用。');
      }
      final preset = AwardRangePreset.values
          .where((value) => value.id == options.opt('range'))
          .firstOrNull;
      if (preset == null) {
        throw CliUsageException(
          '--range 必须是 current-term、current-year、recent-year 或 all。',
        );
      }
      return awardRangeOfPreset(
        preset,
        now: now,
        terms: AppKernel.offlineSemesterTerms(),
      );
    }
    final from = options.opt('from');
    final to = options.opt('to');
    if (options.has('from') != options.has('to') ||
        (options.has('from') && (from == null || to == null))) {
      throw CliUsageException('--from 与 --to 必须同时提供。');
    }
    final start = from == null ? null : _parseDate(from);
    final end = to == null ? null : _parseDate(to);
    if ((from != null && start == null) || (to != null && end == null)) {
      throw CliUsageException('日期必须是有效的 YYYY-MM-DD。');
    }
    if (start != null && end != null && start.isAfter(end)) {
      throw CliUsageException('--from 不能晚于 --to。');
    }
    return start == null ? null : AwardDateRange(start, end!);
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    if (ctx.options.rest.firstOrNull == 'ranges') return _ranges(ctx);
    if (ctx.options.rest.firstOrNull == 'catalog') return _catalog(ctx);
    if (_isRemovalPreview(ctx.options)) return _removalPreview(ctx);
    final edit = MaterialAwardEdit.matches(ctx.options)
        ? MaterialAwardEdit.parse(ctx.options, usage)
        : null;
    final coefficient = _isCoefficientEdit(ctx.options)
        ? _parseCoefficient(ctx.options)
        : null;
    final record = ManualRecordCli.matches(ctx.options)
        ? ManualRecordCli.parse(ctx.options, usage, allowPreview: true)
        : null;
    if (record != null && record.action == 'preview') {
      final values = await record.readValues(_recordFields);
      final standard = await ctx.kernel.localCompetitionAwardStandard();
      final draft = _buildRecord(
        'draft',
        values,
        standard,
        defaultOmittedTier: true,
      );
      final ready = standard.hasData || !draft.klass.rewardsStudents;
      return CliCommandResult(
        {
          'ready': ready,
          'draft': _draftJson(draft),
          'outcome': ready
              ? _recordJson(competitionAwardDraftOutcomeOf(draft, standard))
              : null,
          'missing': [if (!ready) 'requirements'],
        },
        meta: const {'source': 'local-assets'},
      );
    }
    final range = edit == null && coefficient == null && record == null
        ? _parseRange(ctx.options, ctx.now)
        : null;
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    if (edit != null) {
      return edit.run(
        ctx,
        account,
        ctx.kernel.competitionAwardData(account).setMaterialExcluded,
      );
    }

    if (coefficient != null) {
      final ledger = ctx.kernel.competitionAwardData(account);
      final factor = coefficient.factor;
      try {
        final result = factor == null
            ? await ledger.removeCoefficient(coefficient.name)
            : await ledger.setCoefficient(coefficient.name, factor);
        return CliCommandResult(
          {
            'name': coefficient.name,
            'factor': factor,
            'changed': result.changed,
          },
          meta: const {'source': 'local-ledger'},
        );
      } on AccountScopedListWriteException catch (error) {
        throw CliException(CliErrorCode.unavailable, error.message);
      }
    }

    if (record != null) {
      return record.run(
        ledger: ctx.kernel.competitionAwardData(account).manualRecords,
        newId: newAwardRecordId,
        fields: _recordFields,
        build: (id, values) async => _buildRecord(
          id,
          values,
          await ctx.kernel.localCompetitionAwardStandard(),
        ),
        encode: (item) => item.toJson(),
      );
    }

    final divideTeamSize = !ctx.options.boolOf('team-total');
    final result = await ctx.kernel.cachedCompetitionAward(
      account,
      range: range,
      divideTeamSize: divideTeamSize,
    );
    final data = _reportJson(
      result.report,
      standardDoc: result.standardDoc,
      range: range,
    );
    return CliCommandResult(data, meta: const {'source': 'local-assets'});
  }

  Future<CliCommandResult> _removalPreview(CliRunContext ctx) async {
    const allowed = {
      'account',
      'data-dir',
      'assets-dir',
      'timeout',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
    };
    final options = ctx.options;
    if (options.rest.length != 3 ||
        options.rest[2].trim().isEmpty ||
        options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    final ledger = ctx.kernel.competitionAwardData(account);
    final target = options.rest[2];
    final Map<String, Object?> details;
    final ({String title, String message}) confirmation;
    if (options.rest.first == 'record') {
      if (materialIdOfAwardId(target) != null) {
        throw CliUsageException('材料带入的记录只能忽略，不能删除。');
      }
      final record = (await ledger.loadRecords())
          .where((value) => value.id == target)
          .firstOrNull;
      if (record == null) {
        throw CliException(CliErrorCode.unavailable, '本账号没有指定的手填记录。');
      }
      details = {'id': record.id, 'name': record.competitionName};
      confirmation = awardRecordRemoval(record);
    } else {
      final coefficients = await ledger.loadCoefficients();
      final coefficient = AwardCoefficientTable(coefficients).entryFor(target);
      if (coefficient == null) {
        throw CliException(CliErrorCode.unavailable, '本账号没有指定的赛事系数。');
      }
      details = coefficient.toJson();
      confirmation = awardCoefficientRemoval(coefficient);
    }
    return CliCommandResult(
      {
        'previewOnly': true,
        ...details,
        'title': confirmation.title,
        'message': confirmation.message,
      },
      meta: const {'source': 'local-ledger'},
      human: '${confirmation.title}\n${confirmation.message}',
    );
  }

  CliCommandResult _ranges(CliRunContext ctx) {
    const allowed = {
      'data-dir',
      'assets-dir',
      'timeout',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
    };
    if (ctx.options.rest.length != 1 ||
        ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException('ranges 只列出日期预设，不接受账号或筛选条件。', hint: usage);
    }
    final terms = AppKernel.offlineSemesterTerms();
    final ranges = {
      for (final preset in AwardRangePreset.values)
        preset: awardRangeOfPreset(preset, now: ctx.now, terms: terms),
    };
    return CliCommandResult(
      {
        'ranges': [
          for (final entry in ranges.entries)
            {
              'id': entry.key.id,
              'label': entry.key.label,
              'range': _dateRangeJson(entry.value),
            },
        ],
      },
      meta: const {'source': 'offline-calendar', 'account': null},
      human: [
        for (final entry in ranges.entries)
          '${entry.key.label} (${entry.key.id})：${entry.value?.label ?? '不筛日期'}',
      ].join('\n'),
    );
  }

  Future<CliCommandResult> _catalog(CliRunContext ctx) async {
    const allowed = {
      'data-dir',
      'assets-dir',
      'timeout',
      'json',
      'human',
      'verbose',
      'cached',
      'no-refresh',
    };
    final options = ctx.options;
    if (options.rest.length > 2 ||
        options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final keyword = options.rest.length == 2 ? options.rest[1].trim() : '';
    final (catalog: catalog, standard: standard) = await ctx.kernel
        .localCompetitionAwardCatalog();
    final docsByEntry = {
      for (final edition in catalog.editions)
        for (final entry in edition.entries) entry: edition.sourceDocId,
    };
    final matches = catalog.search(keyword);
    return CliCommandResult(
      {
        'ready': !catalog.isEmpty,
        'keyword': keyword,
        'matchCount': matches.length,
        if (!catalog.isEmpty && matches.isEmpty)
          'emptyState': {'reason': 'no_matches', 'message': '没有匹配的竞赛，换个关键词试试。'},
        'missing': [
          if (catalog.isEmpty) 'competition-catalog',
          if (standard.entries.isEmpty) 'requirements',
        ],
        'entries': [
          for (final klass in CompetitionClass.values)
            for (final entry in matches)
              if (entry.klass == klass)
                {
                  ..._catalogEntryJson(entry),
                  'sourceDocId': docsByEntry[entry],
                  'draft': _draftJson(
                    CompetitionAwardRecord.fromCatalog(entry, standard),
                  ),
                },
        ],
      },
      meta: const {'source': 'local-assets'},
    );
  }
}

const _recordFields = {
  'competitionName',
  'klass',
  'tierLabel',
  'scope',
  'date',
  'hasSpecialTier',
  'adjustment',
  'isTeam',
  'teamSize',
  'edition',
  'note',
};

CompetitionAwardRecord _buildRecord(
  String id,
  ManualRecordValues values,
  AwardStandard standard, {
  bool defaultOmittedTier = false,
}) {
  final klass = values.enumValue('klass', CompetitionClass.values);
  final useDefault = defaultOmittedTier && !values.has('tierLabel');
  final tier = useDefault
      ? standard.recordTierFor(klass)
      : values.string('tierLabel') ?? '';
  final tiers = standard.recordTierOptions(klass);
  if ((useDefault && tier.isEmpty) ||
      (tiers.isNotEmpty && !tiers.contains(tier))) {
    throw CliUsageException('tierLabel 必须是该类别标准中的有效等次。');
  }
  return CompetitionAwardRecord(
    id: id,
    competitionName: values.requiredString('competitionName'),
    klass: klass,
    tierLabel: tier,
    scope: values.enumValue('scope', AwardScope.values),
    date: values.date('date'),
    hasSpecialTier: values.boolean('hasSpecialTier'),
    adjustment: values.enumValue(
      'adjustment',
      AwardAdjustment.values,
      fallback: AwardAdjustment.none,
    ),
    isTeam: values.boolean('isTeam'),
    teamSize: values.teamSize,
    edition: values.string('edition'),
    note: values.string('note'),
  );
}

DateTime? _parseDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final parts = value.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]);
  if (date.year != parts[0] || date.month != parts[1] || date.day != parts[2]) {
    return null;
  }
  return date;
}

Map<String, String>? _dateRangeJson(AwardDateRange? range) => range == null
    ? null
    : {'from': fmtAwardDate(range.start), 'to': fmtAwardDate(range.end)};

Map<String, Object?> _reportJson(
  CompetitionAwardReport report, {
  required RuleDoc? standardDoc,
  required AwardDateRange? range,
}) {
  final missing = <String>[
    if (!report.calculationReady) 'requirements',
    if (!report.catalogAvailable) 'competition-catalog',
  ];
  final warnings = <String>[
    ...report.outcome.appliedRules,
    for (final link in report.unlinkedMaterials)
      '材料「${link.material.name}」未链接：${link.reason ?? '未识别'}',
    if (standardDoc == null) '未找到《学科竞赛管理办法》，当前金额仅按可用数据计算。',
  ];
  return {
    'ready': report.calculationReady,
    'calculationReady': report.calculationReady,
    'catalogAvailable': report.catalogAvailable,
    'range': _dateRangeJson(range),
    'divideTeamSize': report.outcome.divideTeamSize,
    'total': report.outcome.total,
    'teamTotal': report.outcome.teamTotalSum,
    'personalTotal': report.outcome.personalTotalSum,
    'countedCount': report.outcome.countedCount,
    'teamRecordCount': report.outcome.teamRecordCount,
    'records': [for (final item in report.outcome.items) _recordJson(item)],
    'unlinkedMaterials': [
      for (final link in report.unlinkedMaterials)
        _materialJson(link.material, link.reason),
    ],
    'excludedMaterialIds': report.excludedMaterialIds.toList()..sort(),
    'coefficients': report.coefficients.entries.map((e) => e.toJson()).toList(),
    'standard': {
      'document': standardDoc?.toJson(),
      'sourceTitle': report.standard.sourceTitle,
      'entries': [
        for (final entry in report.standard.entries)
          {
            'klass': entry.klass.name,
            'audience': entry.audience.name,
            'group': entry.groupLabel,
            'scope': entry.scope?.name,
            'tier': entry.tier,
            'tierLabel': entry.tierLabel,
            'amount': entry.amount,
          },
      ],
      'notes': report.standard.notes,
      'rules': report.standard.rules,
    },
    'catalog': [
      for (final edition in report.catalog.editions)
        {
          'label': edition.label,
          'title': edition.title,
          'sourceDocId': edition.sourceDocId,
          'entries': [
            for (final entry in edition.entries) _catalogEntryJson(entry),
          ],
        },
    ],
    'missing': missing,
    'warnings': warnings,
  };
}

Map<String, Object?> _catalogEntryJson(CompetitionEntry entry) => {
  'serial': entry.serial,
  'name': entry.name,
  'displayName': entry.displayName,
  'klass': entry.klass.name,
  'klassLabel': entry.klass.label,
  'klassDescription': entry.klass.description,
  'subProject': entry.subProject,
  'organizer': entry.organizer,
  'major': entry.major,
  'note': entry.note,
  'edition': entry.edition,
};

Map<String, Object?> _draftJson(CompetitionAwardRecord draft) {
  final json = draft.toJson()..remove('id');
  if (draft.date case final date?) json['date'] = fmtAwardDate(date);
  return json;
}

Map<String, Object?> _recordJson(AwardRecordOutcome outcome) {
  final record = outcome.record;
  final materialId = materialIdOfAwardId(record.id);
  return {
    ...record.toJson(),
    'source': materialId == null ? 'manual' : 'material',
    if (materialId != null) 'materialId': materialId,
    'amount': outcome.amount,
    'teamTotal': outcome.teamTotal,
    'personalAmount': outcome.personalAmount,
    'effectiveTeamSize': record.effectiveTeamSize,
    'baseAmount': outcome.baseAmount,
    'coefficient': outcome.coefficient,
    'counted': outcome.counted,
    'reason': outcome.reason,
    'suppressed': outcome.suppressed,
    'effectiveKlass': outcome.effectiveKlass.name,
  };
}

Map<String, Object?> _materialJson(ZcMaterial material, String? reason) {
  final json = Map<String, Object?>.from(material.toJson())
    ..remove('files')
    ..['attachmentCount'] = material.files.length;
  return {...json, 'reason': reason};
}
