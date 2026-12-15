/// 培养方案命令：`curriculum`（本专业教学计划：课程 + 学分 + 开课学期）。
///
/// 「本专业」怎么定位 = 与 GUI **同一套**：学籍缓存 → 学院按**名字**在教务列表里
/// 对上号 → 专业按名字对上号（`AppKernel.myPlanKey()` 调用共用定位逻辑）。
///
/// 缓存优先：命中 `curriculums` / `curriculumTerms` 两个 box 就不联网；
/// `--refresh` 强制重抓。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/commands/curriculum_selection.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_browse.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_key.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

/// `sjxufe curriculum` —— 本专业培养方案。
class CurriculumCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_curriculum',
      description: '查本专业培养方案。筛选条件取交集，按学分降序列出课程，全专业汇总保留。缺少本地缓存时走 CLI 默认缓存优先路径。',
      parameters: {
        'type': 'object',
        'properties': {
          ...aiCurriculumProperties,
          'query': {'type': 'string', 'description': '忽略大小写搜索课程名、代码、大类或二级分类'},
          'group': {'type': 'string', 'enum': ['category', 'term', 'flat']},
          'filter': {'type': 'string', 'enum': ['all', 'compulsory', 'elective', 'core']},
        },
      },
    ),
    invocation: (args) {
      for (final key in ['course', 'requirement', 'category']) {
        if (args[key] != null && args[key] is! String) {
          throw CliUsageException('$key 须为字符串。');
        }
      }
      final limit = args['limit'];
      if (limit != null && (limit is! int || limit < 1 || limit > aiCurriculumMaxLimit)) {
        throw CliUsageException('limit 须为 1 到 $aiCurriculumMaxLimit 的整数。');
      }
      return (
        positionals: const [],
        flags: {
          if (args['query'] is String) 'query': (args['query'] as String).trim(),
          if (args['group'] is String) 'group': (args['group'] as String).trim(),
          if (args['filter'] is String) 'filter': (args['filter'] as String).trim(),
        },
      );
    },
    projectResult: (result, args, _) {
      final plan = result as _CurriculumResult;
      String? text(String key) {
        final value = (args[key] as String?)?.trim();
        return value == null || value.isEmpty ? null : value;
      }
      return describeAiCurriculum(plan.curriculum,
        course: text('course'), requirement: text('requirement'), category: text('category'),
        limit: args['limit'] as int? ?? aiCurriculumDefaultLimit,
        browse: plan.browse, summary: plan.summary,
        groupMode: plan.mode,
      );
    },
  );

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'curriculum';

  @override
  String get summary => '培养方案理论课程与年级、学院、专业目录（缓存优先）';

  @override
  String get usage =>
      'sjxufe curriculum $curriculumPlanUsage [--cached | --refresh] [--with-terms] '
      '[--with-practice] [--query TEXT] [--group category|term|flat] '
      '[--filter all|compulsory|elective|core]\n'
      'sjxufe curriculum colleges [--cached | --refresh]\n'
      'sjxufe curriculum majors --year YYYY --college-code CODE [--cached | --refresh]\n'
      '  不指定方案时默认本专业；显式选择须同时给出年级、学院代码和专业代码\n'
      '  --cached      只读学籍、学院、专业和培养方案缓存\n'
      '  --refresh     强制联网重抓（默认命中本地缓存就不发请求）\n'
      '  --with-terms  一并返回每门课的开课学期（另一次教务请求；取不到就省略）\n'
      '  --with-practice  一并返回实践环节与两张表的重叠项数\n'
      '  --query       按 GUI 规则搜索课程名、代码、大类、二级分类\n'
      '  --group       GUI 分组方式：category（默认）、term、flat\n'
      '  --filter      GUI 快筛：all（默认）、compulsory、elective、core';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    if (ctx.options.rest.isNotEmpty) return readCurriculumDirectory(ctx);
    final mode = _curriculumGroupMode(ctx.options.opt('group'));
    final filter = _curriculumQuickFilter(ctx.options.opt('filter'));
    final (:account, :key) = await readCurriculumSelection(ctx);

    final refresh = !ctx.offline && ctx.options.boolOf('refresh');
    final withPractice = ctx.options.boolOf('with-practice');
    final refreshAll = refresh && withPractice;
    final repo = await ctx.kernel.curriculumRepository(account: account);
    final result = await repo.getCurriculumIn(
      key.year,
      key.college,
      key.major,
      forceRefresh: refresh,
      cacheOnly: ctx.offline,
    );
    final failure = result.fold((value) => value, (_) => null);
    final fallback = failure != null && refreshAll
        ? await repo.cachedTheoryForRefresh(key)
        : null;
    if (failure != null && fallback == null) {
      throw CliException(
        ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.network,
        refreshAll ? '取培养方案失败。' : '取培养方案失败：${failure.message}',
        hint: '教务会话过期时先 `sjxufe login`；也可以先打开一次 App 的培养方案页把缓存建起来。',
      );
    }
    final curriculum = fallback ?? result.fold((_) => null, (c) => c);
    if (curriculum == null) {
      throw CliException(CliErrorCode.internal, '培养方案为空（解析可能失败）。');
    }
    final refreshError = fallback == null
        ? null
        : '培养方案理论课程刷新失败，当前显示缓存。';

    List<String> terms = const [];
    Object? termsError;
    final withTerms = ctx.options.boolOf('with-terms') ||
        mode == CurriculumGroupMode.term || refreshAll;
    if (withTerms) {
      try {
        final r = refreshAll
            ? await repo.refreshCourseSemestersFor(key, curriculum)
            : await repo.getCourseSemestersIn(
                key.year,
                key.college,
                key.major,
                forceRefresh: refresh,
                cacheOnly: ctx.offline,
              );
        terms = r.fold((_) {
          termsError = ctx.offline ? 'cache_miss' : 'unavailable';
          return const [];
        }, (list) => list);
      } catch (_) {
        termsError = ctx.offline ? 'cache_miss' : 'unavailable';
      }
    }

    final termsUnassigned = mode == CurriculumGroupMode.term &&
        termsError == null && curriculum.courses.isNotEmpty &&
        terms.every((term) => term.trim().isEmpty);
    const termsUnassignedText = '教务这一版理论课程表的「学年学期」列是空的，'
        '课程归在「未排定」里。';
    final courses = _coursesJson(curriculum, terms: terms);
    final query = ctx.options.opt('query') ?? '';
    final browse = browseCurriculum(
      courses: curriculum.courses,
      semesters: terms,
      mode: mode,
      query: query,
      filter: filter,
    );
    final summary = summarizeCurriculum(curriculum.courses);
    PracticeCurriculum? practice;
    String? practiceError;
    if (withPractice) {
      try {
        practice = await _readPractice(ctx, account, key);
      } on CliException catch (e) {
        practiceError = e.code.wire;
      } catch (_) {
        if (!refreshAll) rethrow;
        practiceError = 'unavailable';
      }
    }
    final practiceBrowse = practice == null ? null : browsePractice(
      stages: practice.stages, mode: mode, query: query, filter: filter,
    );
    final overlap = practice == null ? null : curriculumPracticeOverlap(
      courses: curriculum.courses, practice: practice,
    );
    final footnote = curriculumCreditFootnote(
      summary: summary, practice: practice, overlap: overlap,
    );

    final data = <String, Object?>{
      'plan': {
        'year': key.year,
        'college': key.college.name,
        'collegeCode': key.college.code,
        'major': key.major.name,
        'majorCode': key.major.code,
      },
      'lastUpdated': curriculum.lastUpdated?.toIso8601String(),
      'courseCount': courses.length,
      'totalCredits': (summary.totalCredits * 100).round() / 100,
      'courses': courses,
      'summary': {
        'totalCount': summary.totalCount,
        'totalCredits': (summary.totalCredits * 100).round() / 100,
        'compulsoryCount': summary.compulsoryCount,
        'compulsoryCredits':
            (summary.compulsoryCredits * 100).round() / 100,
        'otherCount': summary.otherCount,
        'otherCredits': (summary.otherCredits * 100).round() / 100,
        'coreCount': summary.coreCount,
        'categoryShares': [
          for (final share in summary.categoryShares)
            {
              'category': share.label,
              'credits': (share.credits * 100).round() / 100,
            },
        ],
      },
      'browse': curriculumBrowseJson(browse),
      'termsError': ?termsError,
      if (termsUnassigned) 'termsNotice': {
        'reason': 'unassigned', 'message': termsUnassignedText,
      },
      if (withPractice) ...{
        'practice': practice == null || practiceBrowse == null ? null : {
          ...practiceCurriculumJson(practice),
          'browse': practiceBrowseJson(practiceBrowse),
        },
        'theoryPracticeOverlap': overlap,
        'combinedCreditsBeforeDeduplication': switch (footnote.combinedCredits) {
          null => null,
          final credits => (credits * 100).round() / 100,
        },
        'practiceError': ?practiceError,
      },
    };

    return _CurriculumResult(
      data,
      curriculum: curriculum,
      browse: browse,
      summary: summary,
      mode: mode,
      meta: {
        'source': ctx.offline || fallback != null
            ? 'cache'
            : refresh ? 'network' : 'cache-or-network',
        if (refreshError != null) 'refreshError': {
          'code': CliErrorCode.network.wire,
          'message': refreshError,
        },
        'withTerms': withTerms,
        if (withPractice) 'withPractice': true,
        'group': mode.name,
        'filter': filter.name,
        'query': query,
      },
      human: [
        '${key.college.name} · ${key.major.name} · ${key.year} 级培养方案',
        ?refreshError,
        browse.filtered
            ? '命中 ${browse.matchedCount} / ${browse.totalCount} 门 · ${browse.matchedCredits} 学分（总计 ${browse.totalCredits} 学分）'
            : '共 ${browse.totalCount} 门 / ${browse.totalCredits} 学分',
        '',
        if (termsError != null) '开课学期没取到（$termsError）。',
        if (termsUnassigned) termsUnassignedText,
        ..._curriculumBrowseHumanLines(
          browse,
          mode: mode,
          limit: 40,
          query: query,
        ),
        if (practice != null && practiceBrowse != null) ...[
          '',
          practiceBrowse.filtered
              ? '实践环节：命中 ${practiceBrowse.matchedCount} / ${practiceBrowse.totalCount} 项 · ${practiceBrowse.matchedCredits} 学分'
              : '实践环节：共 ${practice.stages.length} 项 / ${practice.totalCredits} 学分',
          ..._practiceBrowseHumanLines(practiceBrowse, mode: mode, limit: 40),
          ...footnote.lines,
        ] else if (withPractice)
          '实践环节未取到（$practiceError）。',
      ].join('\n'),
    );
  }

  /// 课程 → JSON。字段取「有信息量且稳定」的那几个；
  /// 课程类别（`mainCategory` 等）保留原文，方便 agent 自己归类。
  static List<Map<String, Object?>> _coursesJson(
    Curriculum curriculum, {
    required List<String> terms,
  }) {
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < curriculum.courses.length; i++) {
      final c = curriculum.courses[i];
      out.add({
        'code': c.code,
        'name': c.name,
        'credit': c.credit,
        if (i < terms.length && terms[i].trim().isNotEmpty)
          'term': terms[i].trim(),
        'category': [
          c.mainCategory,
          c.subCategory,
          if (c.tertiaryCategory != null && c.tertiaryCategory!.isNotEmpty)
            c.tertiaryCategory!,
        ].where((s) => s.isNotEmpty).join('/'),
        'requirement': c.requirement.name,
        'nature': c.nature.name,
        'assessment': c.assessmentMethod.name,
        'importance': c.importance.name,
        'identification': c.identification,
        'mainCategory': c.mainCategory,
        'subCategory': c.subCategory,
        'tertiaryCategory': c.tertiaryCategory,
        'creditHours': {
          'total': c.creditHour.total,
          'lecture': c.creditHour.lecture,
          'lab': c.creditHour.lab,
          'practice': c.creditHour.practice,
          'other': c.creditHour.other,
          'weekly': c.creditHour.weekly,
        },
      });
    }
    return out;
  }
}

// The assistant uses the original row identities and display labels. Only
// CliCommandResult.data/meta/human are serialized by the native command.
class _CurriculumResult extends CliCommandResult {
  _CurriculumResult(super.data, {
    required this.curriculum, required this.browse, required this.summary,
    required this.mode, required super.meta, required super.human,
  });

  final Curriculum curriculum;
  final CurriculumBrowseResult browse;
  final CurriculumSummary summary;
  final CurriculumGroupMode mode;
}

/// sjxufe teaching-plan: the read-only report shown by the GUI teaching-plan page.
class TeachingPlanCommand extends CliCommand {
  @override
  String get name => 'teaching-plan';

  @override
  String get summary => '读取本人的教学进度计划表（主修）';

  @override
  String get usage =>
      'sjxufe teaching-plan [--theory-only | --practice-only]\n'
      '  默认返回理论课程与实践环节；筛选项互斥。';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final theoryOnly = ctx.options.boolOf('theory-only');
    final practiceOnly = ctx.options.boolOf('practice-only');
    if (theoryOnly && practiceOnly) {
      throw CliUsageException('--theory-only 与 --practice-only 不能同时使用。');
    }
    final query = TeachingPlanQuery(
      theory: !practiceOnly,
      practice: !theoryOnly,
    );
    final account = await ctx.ensureAccount();
    final report = await ctx.kernel
        .teachingPlanRepositoryForAccount(account)
        .fetch(query);
    final data = teachingPlanReportJson(report, query);
    final emptyMessage = report.emptyMessage;
    return CliCommandResult(
      data,
      meta: {'source': 'network'},
      human: [
        '教学进度计划表（主修）',
        '筛选：${query.theory ? '理论' : ''}${query.theory && query.practice ? ' + ' : ''}${query.practice ? '实践' : ''}',
        '${report.rows} 行 × ${report.columns} 列',
        if (emptyMessage != null)
          emptyMessage
        else
          for (final row in _teachingPlanRows(report)) row.join('\t'),
      ].join('\n'),
    );
  }
}

/// Stable machine-readable projection; retains merged-cell coordinates.
Map<String, Object?> teachingPlanReportJson(
  TeachingPlanReport report,
  TeachingPlanQuery query,
) => {
  'major': 'main',
  'filters': {'theory': query.theory, 'practice': query.practice},
  'rows': report.rows,
  'columns': report.columns,
  if (report.emptyMessage case final String message)
    'emptyState': {'reason': 'no_course_content', 'message': message},
  'cells': [
    for (final cell in report.cells)
      {
        'row': cell.row,
        'column': cell.column,
        'rowSpan': cell.rowSpan,
        'columnSpan': cell.columnSpan,
        'text': cell.text,
        'isHeader': cell.isHeader,
      },
  ],
};

List<List<String>> _teachingPlanRows(TeachingPlanReport report) {
  final rows = List.generate(report.rows, (_) => List.filled(report.columns, ''));
  for (final cell in report.cells) {
    if (cell.row < rows.length && cell.column < report.columns) {
      rows[cell.row][cell.column] = cell.text;
    }
  }
  return rows;
}

/// Read-only projection of the separate practical-stage table shown by the GUI plan page.
class PracticeCurriculumCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'practice-curriculum';

  @override
  String get summary => '读取培养方案的实践环节（缓存优先）';

  @override
  String get usage =>
      'sjxufe practice-curriculum $curriculumPlanUsage [--cached | --refresh] '
      '[--query TEXT] [--group category|term|flat] '
      '[--filter all|compulsory|elective|core]\n'
      '  --cached   只读本地实践环节缓存\n'
      '  --refresh  强制联网重抓（默认命中缓存就不发请求）\n'
      '  --query    按 GUI 规则搜索环节名、类别、学期\n'
      '  --group    GUI 分组方式：category（默认）、term、flat\n'
      '  --filter   GUI 快筛：all（默认）、compulsory、elective、core';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final mode = _curriculumGroupMode(ctx.options.opt('group'));
    final filter = _curriculumQuickFilter(ctx.options.opt('filter'));
    if (ctx.options.rest.isNotEmpty) {
      throw CliUsageException('查询实践环节不接受位置参数。');
    }
    final (:account, :key) = await readCurriculumSelection(ctx);

    final practice = await _readPractice(ctx, account, key);
    final data = practiceCurriculumJson(practice);
    final query = ctx.options.opt('query') ?? '';
    final browse = browsePractice(
      stages: practice.stages,
      mode: mode,
      query: query,
      filter: filter,
    );
    return CliCommandResult(
      {...data, 'browse': practiceBrowseJson(browse)},
      meta: {
        'source': ctx.offline
            ? 'cache'
            : ctx.options.boolOf('refresh')
            ? 'network'
            : 'cache-or-network',
        'group': mode.name,
        'filter': filter.name,
        'query': query,
      },
      human: [
        '${practice.collegeName} · ${practice.majorName} · ${practice.year} 级实践环节',
        browse.filtered
            ? '命中 ${browse.matchedCount} / ${browse.totalCount} 项 · ${browse.matchedCredits} 学分（总计 ${browse.totalCredits} 学分）'
            : '共 ${browse.totalCount} 项 / ${browse.totalCredits} 学分',
        '',
        ..._practiceBrowseHumanLines(browse, mode: mode, limit: 40),
      ].join('\n'),
    );
  }
}

/// Stable projection of the separate practice-stage table shown by the GUI.
Map<String, Object?> practiceCurriculumJson(PracticeCurriculum practice) => {
  'year': practice.year,
  'college': practice.collegeName,
  'major': practice.majorName,
  'lastUpdated': practice.lastUpdated?.toIso8601String(),
  'stageCount': practice.stages.length,
  'totalCredits': (practice.totalCredits * 100).round() / 100,
  'categoryCredits': [
    for (final entry in practice.categoryCredits.entries)
      {'category': entry.key, 'credits': (entry.value * 100).round() / 100},
  ],
  'stages': [
    for (final stage in practice.stages)
      {
        'index': stage.index,
        'code': stage.code,
        'name': stage.name,
        'credit': stage.credit,
        'semester': stage.semester,
        'category': stage.category,
        'assessment': stage.assessment,
        'weeks': stage.weeks,
        'identification': stage.identification,
      },
  ],
};

Future<PracticeCurriculum> _readPractice(
  CliRunContext ctx, String account, CurriculumKey key,
) async {
  final repo = await ctx.kernel.practiceCurriculumRepository(account: account);
  final result = await repo.getPracticeCurriculumIn(
    key.year, key.college, key.major,
    forceRefresh: !ctx.offline && ctx.options.boolOf('refresh'),
    cacheOnly: ctx.offline,
  );
  return result.fold((failure) => throw CliException(
    ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.network,
    '读取实践环节失败：${failure.message}',
    hint: '教务会话过期时先运行 sjxufe login；也可以先打开 App 的培养方案页生成缓存。',
  ), (practice) => practice);
}

CurriculumGroupMode _curriculumGroupMode(String? value) => switch (value) {
  null || 'category' => CurriculumGroupMode.category,
  'term' => CurriculumGroupMode.term,
  'flat' => CurriculumGroupMode.flat,
  _ => throw CliUsageException(
    '未知 --group 值「$value」，可用 category、term、flat。',
  ),
};

CurriculumQuickFilter _curriculumQuickFilter(String? value) => switch (value) {
  null || 'all' => CurriculumQuickFilter.all,
  'compulsory' => CurriculumQuickFilter.compulsory,
  'elective' => CurriculumQuickFilter.elective,
  'core' => CurriculumQuickFilter.core,
  _ => throw CliUsageException(
    '未知 --filter 值「$value」，可用 all、compulsory、elective、core。',
  ),
};

Map<String, Object?> curriculumBrowseJson(CurriculumBrowseResult result) => {
  'totalCount': result.totalCount,
  'totalCredits': (result.totalCredits * 100).round() / 100,
  'matchedCount': result.matchedCount,
  'matchedCredits': (result.matchedCredits * 100).round() / 100,
  'filtered': result.filtered,
  if (result.isEmpty) 'emptyState': _curriculumEmptyState(result),
  'sections': [
    for (final section in result.sections)
      {
        'title': section.title,
        if (section.code != null) 'code': section.code,
        'count': section.count,
        'credits': (section.credits * 100).round() / 100,
        'groups': [
          for (final group in section.groups)
            {
              'title': group.title,
              'count': group.count,
              'credits': (group.credits * 100).round() / 100,
              'items': [
                for (final item in group.items)
                  {
                    'index': item.index,
                    'code': item.course.code,
                    'name': item.course.name,
                    'credit': item.course.credit,
                    'term': item.rawSemester,
                    'termLabel': item.termLabel,
                  },
              ],
            },
        ],
      },
  ],
};

Map<String, Object?> practiceBrowseJson(PracticeBrowseResult result) => {
  'totalCount': result.totalCount,
  'totalCredits': (result.totalCredits * 100).round() / 100,
  'matchedCount': result.matchedCount,
  'matchedCredits': (result.matchedCredits * 100).round() / 100,
  'filtered': result.filtered,
  if (result.isEmpty) 'emptyState': _practiceEmptyState(result),
  'groups': [
    for (final group in result.groups)
      {
        'title': group.title,
        'count': group.count,
        'credits': (group.credits * 100).round() / 100,
        'stages': [
          for (final stage in group.stages)
            {
              'index': stage.index,
              'code': stage.code,
              'name': stage.name,
              'credit': stage.credit,
              'semester': stage.semester,
              'category': stage.category,
            },
        ],
      },
  ],
};

Map<String, String> _curriculumEmptyState(CurriculumBrowseResult result) => {
  'reason': result.totalCount == 0 ? 'no_courses' : 'no_matches',
  'message': result.totalCount == 0
      ? '这个专业的培养方案里没有理论课程条目。'
      : '当前的搜索 / 筛选下没有命中的课程（共 ${result.totalCount} 门）。',
};

Map<String, String> _practiceEmptyState(PracticeBrowseResult result) => {
  'reason': result.totalCount == 0 ? 'no_stages' : 'no_matches',
  'message': result.totalCount == 0
      ? '教务「实践环节」表里没有条目。'
      : '当前的搜索 / 筛选下没有命中的实践环节（共 ${result.totalCount} 项）。',
};

List<String> _curriculumBrowseHumanLines(
  CurriculumBrowseResult result, {
  required CurriculumGroupMode mode,
  required int limit,
  required String query,
}) {
  if (result.totalCount == 0) {
    return [
      '这个专业的培养方案里没有课程条目 —— '
          '可能是教务还没下发这一版理论课程表，或者它只有实践环节。',
    ];
  }
  if (result.isEmpty) {
    final keyword = query.trim();
    return [
      if (keyword.isEmpty)
        '当前筛选下没有课程（共 ${result.totalCount} 门）。'
      else
        '没有匹配「$keyword」的课程（共 ${result.totalCount} 门）—— '
            '可以试课程名 / 课程代码 / 课程类别。',
    ];
  }
  final lines = <String>[];
  var written = 0;
  for (final section in result.sections) {
    if (mode == CurriculumGroupMode.term && section.count > 0) {
      lines.add(section.title);
    }
    for (final group in section.groups) {
      if (mode == CurriculumGroupMode.category && group.items.isNotEmpty) {
        lines.add('${section.title} / ${group.title}');
      }
      for (final item in group.items) {
        if (written == limit) {
          lines.add('…还有 ${result.matchedCount - written} 门');
          return lines;
        }
        final term = item.rawSemester.trim();
        final termPrefix = term.isEmpty ? '' : '$term · ';
        lines.add(
          '$termPrefix${item.course.name}（${item.course.credit} 学分）',
        );
        written++;
      }
    }
  }
  return lines;
}

List<String> _practiceBrowseHumanLines(
  PracticeBrowseResult result, {
  required CurriculumGroupMode mode,
  required int limit,
}) {
  if (result.isEmpty) return [_practiceEmptyState(result)['message']!];
  final lines = <String>[];
  var written = 0;
  for (final group in result.groups) {
    if (mode != CurriculumGroupMode.flat && group.stages.isNotEmpty) {
      lines.add(group.title);
    }
    for (final stage in group.stages) {
      if (written == limit) {
        lines.add('…还有 ${result.matchedCount - written} 项');
        return lines;
      }
      lines.add(
        '${stage.name}（${stage.credit} 学分）'
        '${stage.semester.isEmpty ? '' : ' · ${stage.semester}'}'
        '${stage.weeks <= 0 ? '' : ' · ${stage.weeks} 周'}',
      );
      written++;
    }
  }
  return lines;
}
