import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_grades_json.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/materials/domain/material_award_bridge.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/failed_grade.dart';
import 'package:smarter_jxufe/features/recommendation/domain/bonus_catalog.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_calc.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_item.dart';
import 'package:smarter_jxufe/features/recommendation/domain/recommendation_report.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';

import 'manual_record_cli.dart';
import 'material_award_edit.dart';

class RecommendationCommand extends CliCommand {
  @override
  String get name => 'recommendation';

  @override
  String get summary => '离线查看推免成绩、搜索加分目录，管理手填记录及材料忽略状态';

  @override
  String get usage =>
      'sjxufe recommendation [--account ID] [--cached]\n'
      'sjxufe recommendation catalog [KEYWORD] [--category contest|patent|copyright|honor|research] [--cached]\n'
      'sjxufe recommendation material <exclude|restore> MATERIAL_ID [--account ID]\n'
      'sjxufe recommendation record add --values FILE [--account ID]\n'
      'sjxufe recommendation record edit ID --values FILE [--account ID]\n'
      'sjxufe recommendation record remove-preview ID [--account ID] [--cached]\n'
      'sjxufe recommendation record remove ID --force [--account ID]';

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      MaterialAwardEdit.matches(options) ||
          (ManualRecordCli.matches(options) && !_isRemovalPreview(options))
      ? CliCachedMode.writes
      : cachedMode;

  bool _isRemovalPreview(CliOptions options) =>
      ManualRecordCli.matches(options) &&
      options.rest.elementAtOrNull(1) == 'remove-preview';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    if (ctx.options.rest.firstOrNull == 'catalog') return _searchCatalog(ctx);
    if (_isRemovalPreview(ctx.options)) return _removalPreview(ctx);
    final edit = MaterialAwardEdit.matches(ctx.options)
        ? MaterialAwardEdit.parse(ctx.options, usage)
        : null;
    final record = ManualRecordCli.matches(ctx.options)
        ? ManualRecordCli.parse(ctx.options, usage)
        : null;
    if (edit == null && record == null && ctx.options.rest.isNotEmpty) {
      throw CliUsageException(usage);
    }
    final account = await _savedAccount(ctx);
    if (edit != null) {
      return edit.run(
        ctx,
        account,
        ctx.kernel.recommendationData(account).setMaterialExcluded,
      );
    }
    if (record != null) {
      const fields = {
        'optionId',
        'tierLabel',
        'rank',
        'isTeam',
        'teamSize',
        'awardDate',
        'note',
      };
      return record.run(
        ledger: ctx.kernel.recommendationData(account).manualItems,
        newId: newRecommendationItemId,
        fields: fields,
        build: (id, values) async {
          final catalog =
              (await ctx.kernel.localRecommendationCatalog()).catalog;
          if (!catalog.hasData) {
            throw CliException(CliErrorCode.unavailable, '推免加分规则目录不可用。');
          }
          final option = catalog.optionById(values.requiredString('optionId'));
          if (option == null) throw CliUsageException('optionId 不在当前推免加分目录中。');
          final item = RecommendationBonusItem.forOption(
            id: id,
            option: option,
            tierLabel: values.string('tierLabel'),
            rank: values.integer('rank', min: 1),
            isTeam: values.boolean('isTeam'),
            teamSize: values.teamSize,
            awardDate: values.date('awardDate'),
            note: values.string('note'),
          );
          if (option.hasTiers &&
              !option.tiers.any((tier) => tier.label == item.tierLabel)) {
            throw CliUsageException('tierLabel 必须是该项目的有效等次。');
          }
          return item;
        },
        encode: (item) => item.toJson(),
      );
    }
    final result = await ctx.kernel.cachedRecommendation(account);
    return CliCommandResult(
      _reportJson(result.report, result.ruleDoc, result.failedGrades),
      meta: const {'source': 'local-assets'},
    );
  }

  Future<String> _savedAccount(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    return account;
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
    final id = options.rest[2];
    if (materialIdOfAwardId(id) != null) {
      throw CliUsageException('材料带入的记录只能忽略，不能删除。');
    }
    final account = await _savedAccount(ctx);
    final items = await ctx.kernel.recommendationData(account).loadItems();
    final item = items.where((value) => value.id == id).firstOrNull;
    if (item == null) {
      throw CliException(CliErrorCode.unavailable, '本账号没有指定的手填记录。');
    }
    final confirmation = item.removalConfirmation;
    return CliCommandResult(
      {
        'previewOnly': true,
        'id': item.id,
        'name': item.displayLabel,
        'title': confirmation.title,
        'message': confirmation.message,
      },
      meta: const {'source': 'local-ledger'},
      human: '${confirmation.title}\n${confirmation.message}',
    );
  }

  Future<CliCommandResult> _searchCatalog(CliRunContext ctx) async {
    const allowed = {
      'category',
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
    final category = BonusCategory.values
        .where((category) => category.name == options.opt('category'))
        .firstOrNull;
    if (options.has('category') && category == null) {
      throw CliUsageException('--category 不是有效的推免加分类别。', hint: usage);
    }
    final keyword = options.rest.length == 2 ? options.rest[1].trim() : '';
    final result = await ctx.kernel.localRecommendationCatalog();
    final catalog = result.catalog;
    return CliCommandResult(
      {
        'ready': catalog.hasData,
        'missing': [if (!catalog.hasData) 'bonus-catalog'],
        'ruleDocument': result.doc?.toJson(),
        'keyword': keyword,
        'category': category?.name,
        'categories': [
          for (final c in BonusCategory.values)
            {'id': c.name, 'label': c.label, 'hint': c.hint},
        ],
        'options': [
          for (final option in catalog.search(keyword, category: category))
            {
              ..._optionJson(option),
              'draft': {
                'optionId': option.id,
                'tierLabel': ?option.defaultTierLabel,
              },
            },
        ],
      },
      meta: const {'source': 'local-assets'},
    );
  }
}

Map<String, Object?> _reportJson(
  RecommendationReport report,
  RuleDoc? doc,
  FailedGradesSnapshot failedGrades,
) {
  final outcome = report.outcome;
  final hasCatalog = report.catalogAvailable;
  return {
    'failedGrades': {
      'status': failedGrades.available ? 'available' : 'unavailable',
      'records': failedGrades.available
          ? [
              for (final grade in failedGrades.records)
                {
                  'code': grade.code,
                  'name': grade.name,
                  'credit': grade.credit,
                  'score': grade.score,
                  'semester': grade.semester,
                },
            ]
          : null,
    },
    'ready': report.ready,
    'missing': [
      if (!hasCatalog) 'bonus-catalog',
      if (!report.importanceAvailable) 'curriculum',
      if (!report.gradesAvailable) 'grades',
    ],
    'weighted': report.weightedAvailable
        ? recommendationWeightedJson(report.weightedResult!.weighted)
        : null,
    'total': report.total,
    'bonusTotal': report.bonusTotal,
    'uncappedBonus': hasCatalog ? outcome.uncappedBonus : null,
    'capped': hasCatalog ? outcome.capped : null,
    'categories': [
      for (final c in BonusCategory.values)
        {
          'id': c.name,
          'label': c.label,
          'best': hasCatalog ? outcome.categoryBest[c] ?? 0 : null,
          'sumForComparison': hasCatalog ? outcome.categorySum[c] ?? 0 : null,
        },
    ],
    'ruleDocument': doc?.toJson(),
    'catalog': hasCatalog ? _catalogJson(report.catalog) : null,
    'items': [
      for (final item in outcome.items) _itemJson(item, report, hasCatalog),
    ],
    'unlinkedMaterials': [
      for (final link in report.unlinkedMaterials)
        {
          'id': link.material.id,
          'name': link.material.name,
          'attachmentCount': link.material.files.length,
          'reason': link.reason,
          'excluded': report.excludedMaterialIds.contains(link.material.id),
        },
    ],
    'excludedMaterialIds': report.excludedMaterialIds.toList()..sort(),
    'warnings': [
      ...outcome.warnings,
      if (failedGrades.available && failedGrades.records.isNotEmpty)
        '按推免工作办法，有课程考核不及格记录的一般不具备推免资格。',
      if (!hasCatalog) '推免加分规则目录不可用，暂无法计算附加分。',
      if (!report.importanceAvailable) '本专业培养方案未缓存或缺少课程地位。',
      if (!report.gradesAvailable) '本账号没有可参与推免加权的成绩缓存。',
    ],
  };
}

Map<String, Object?> _itemJson(
  BonusItemOutcome outcome,
  RecommendationReport report,
  bool hasCatalog,
) {
  final item = outcome.item;
  final material = report.linkedMaterials[item.id];
  return {
    ...item.toJson(),
    'source': material == null ? 'manual' : 'material',
    if (material != null) ...{
      'materialId': material.id,
      'attachmentCount': material.files.length,
    },
    'effectiveTeamSize': item.effectiveTeamSize,
    'basePoints': outcome.basePoints,
    'factor': hasCatalog ? outcome.factor : null,
    'points': hasCatalog ? outcome.points : null,
    'counted': hasCatalog ? outcome.counted : null,
    'reason': hasCatalog ? outcome.reason : '加分规则目录不可用，未计算。',
  };
}

Map<String, Object?> _catalogJson(BonusCatalog catalog) => {
  'sourceTitle': catalog.sourceTitle,
  'attachmentTitle': catalog.attachmentTitle,
  'formulaNote': catalog.formulaNote,
  'cap': catalog.cap,
  'notes': catalog.notes,
  'legacyFactor': catalog.legacyFactor,
  'legacyCutoff': catalog.legacyCutoff.toIso8601String().split('T').first,
  'rankFactors': [
    for (final factor in catalog.rankFactors)
      {
        'minRank': factor.minRank,
        'maxRank': factor.maxRank,
        'factor': factor.factor,
      },
  ],
  'options': [for (final option in catalog.options) _optionJson(option)],
};

Map<String, Object?> _optionJson(BonusOption option) => {
  'id': option.id,
  'category': option.category.name,
  'label': option.label,
  'group': option.group,
  'detail': option.detail,
  'points': option.points,
  'perYear': option.perYear,
  'capNote': option.capNote,
  'tiers': [
    for (final tier in option.tiers)
      {'label': tier.label, 'points': tier.points},
  ],
};
