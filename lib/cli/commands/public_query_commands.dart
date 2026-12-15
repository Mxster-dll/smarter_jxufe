/// 教务「公共查询」类命令：`terms` / `timetable` / `free-classroom`。
///
/// 公共查询（`/kbbp/`）是**独立于本人课表**的一条业务线：查教师课表、班级课表、
/// 教室课表，以及「某天某节哪些教室空着」。字段口径与踩过的坑全在
/// `features/ims/public_query/domain/public_query.dart` 的文件头（表单必须
/// urlencoded、学年学期码是逗号形式、`pkts` 必须先问 `getpkts` 等）——
/// 本文件只负责把 CLI 的参数翻成 `PublicQueryRequest`，**不重复实现任何请求细节**。
library;

import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/network/jw_page_decoding.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_options_service.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_service.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/classroom_free.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/free_time.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_timetable.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_board.dart' show resolveScheduleTermContext;
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 取 JSESSIONID（公共查询的每个端点都要它）。
Future<String> _jsession(CliRunContext ctx, {String? account}) async {
  final auth = await ctx.kernel.imsAuth(account: account);
  final result = await auth.getJsessionId();
  final id = result.fold<String?>((f) {
    throw CliException(CliErrorCode.network, '取教务会话失败：${f.message}');
  }, (v) => v);
  if (id == null || id.isEmpty) {
    throw CliException(
      CliErrorCode.notLoggedIn,
      '教务会话为空（JSESSIONID 没拿到）。',
      hint: '先 `sjxufe login`，或确认本地登录态还在（`sjxufe status`）。',
    );
  }
  return id;
}

/// 解析 `--term`：`2026,0` / `2026-0` 都吃；不给则用「当下学期」。
PublicQueryTerm _termOf(CliRunContext ctx) {
  final raw = ctx.options.opt('term');
  if (raw == null || raw.trim().isEmpty) {
    final cur = currentSchoolTerm(ctx.now, terms: AppKernel.offlineSemesterTerms());
    return PublicQueryTerm(
      xn: cur.xn,
      xqM: cur.xq,
      name: schoolTermLabel(cur.xn, cur.xq),
    );
  }
  final parsed = parseTermCode(raw);
  if (parsed == null) {
    throw CliUsageException('--term 要写成 `2026,0` 或 `2026-0`（收到 "$raw"）');
  }
  return PublicQueryTerm(
    xn: parsed.xn,
    xqM: parsed.xqM,
    name: schoolTermLabel(parsed.xn, parsed.xqM),
  );
}

Future<PublicQueryTerm?> _findPublishedTerm(
  PublicQueryOptionsService options,
  String jsessionId,
  PublicQueryTerm requested,
) async => selectPublicQueryTerm(
  await options.terms(jsessionId: jsessionId),
  year: requested.xn,
  semester: requested.xqM,
);

Future<PublicQueryTerm> _requirePublishedTerm(
  PublicQueryOptionsService options,
  String jsessionId,
  PublicQueryTerm requested,
) async => await _findPublishedTerm(options, jsessionId, requested) ??
    (throw CliException(CliErrorCode.unavailable, '教务没有返回已发布课表的学期。'));

bool _usePublishedDefault(CliRunContext ctx, {bool accountDefaults = false}) =>
    (accountDefaults || ctx.options.boolOf('use-defaults')) && !ctx.options.has('term');

Map<String, String> _publicTermJson(PublicQueryTerm term) =>
    {'code': term.code, 'name': term.name};

const _classScopeFlags = ['campus', 'department', 'major', 'class', 'grade'];

void _validateAccountPrefillTerm(CliRunContext ctx) {
  if (ctx.options.has('term') && (ctx.options.opt('term')?.trim().isEmpty ?? true)) {
    throw CliUsageException('--term 需要学期码，例如 2026,0');
  }
}

Future<PublicQueryAccountProfile> _requireAccountProfile(
  CliRunContext ctx,
  String account,
) async {
  final profile = await ctx.kernel.publicQueryAccountProfile(account: account);
  if (profile.isEmpty) {
    throw CliException(
      CliErrorCode.cacheMiss,
      '没有本账号的学籍缓存，也未设置「我的校区」。',
      hint: '先同步本人学籍，或在设置中选择「我的校区」。',
    );
  }
  return profile;
}

int _classroomWeek(CliRunContext ctx, PublicQueryTerm term, bool useDefaults) {
  final terms = AppKernel.offlineSemesterTerms();
  if (useDefaults) return publicQueryDefaultWeek(ctx.now, terms);
  final current = resolveTeachingWeek(ctx.now, terms: terms);
  return current != null && !current.isBeforeTerm &&
          term.matches(current.term.xn, current.term.xq)
      ? current.week : 1;
}

Map<String, Object?> _timetableJson(PublicTimetable t) => {
  'owner': t.owner,
  'fields': [
    for (final f in t.fields) {'label': f.label, 'value': f.value},
  ],
  'subtitle': t.subtitle,
  'cellCount': t.cells.length,
  'cells': [
    for (final c in t.cells)
      {
        'weekday': c.weekday,
        'weekdayLabel': c.weekdayLabel,
        'periodIndex': c.periodIndex,
        'startPeriod': c.startPeriod,
        'endPeriod': c.endPeriod,
        'weeks': c.weekLabel,
        'startWeek': c.startWeek,
        'endWeek': c.endWeek,
        'parity': c.parity.name,
        'primaryText': c.primaryText,
        'parts': c.parts,
        'text': c.text,
      },
  ],
  if (t.notes.isNotEmpty) 'notes': t.notes,
};

String _classTrainLevel(CliOptions options) {
  if (!options.has('train-level')) return kPublicQueryDefaultTrainLevel;
  final code = options.opt('train-level');
  if (code == null) {
    throw CliUsageException('--train-level 需要培养层次代码；不限请用 --train-level=');
  }
  return code.trim();
}

/// `sjxufe terms` —— 列出公共查询可选学年学期。
class TermsCommand extends CliCommand {
  @override
  String get name => 'terms';

  @override
  String get summary => '公共查询可选的学年学期列表';

  @override
  String get usage => 'sjxufe terms';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final service = await ctx.kernel.publicQuery();
    final jsession = await _jsession(ctx);
    final terms = await service.options.terms(jsessionId: jsession);
    return CliCommandResult(
      {
        'count': terms.length,
        'terms': [
          for (final t in terms)
            {'code': t.code, 'xn': t.xn, 'xqM': t.xqM, 'name': t.name},
        ],
      },
      meta: {'source': 'network'},
      human: terms.map((t) => '${t.code.padRight(8)}${t.name}').join('\n'),
    );
  }
}

/// `sjxufe timetable` —— 教师 / 班级 / 教室 / 课程课表。
class TimetableCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'query_timetable',
      description: '按教师、班级、课程或教室名称查询教务公共课表。仅在名称唯一匹配时查询；教室须同时给校园区名称；同名或无匹配时列候选并要求澄清，不猜选。',
      parameters: {
        'type': 'object',
        'properties': {
          'kind': {'type': 'string', 'enum': ['teacher', 'klass', 'course', 'classroom']},
          'names': {'type': 'array', 'items': {'type': 'string'}, 'minItems': 1, 'maxItems': 1},
          'campus': {'type': 'string', 'description': '教室课表必填，校园区名称'},
          'week': {'type': 'integer', 'minimum': 1, 'maximum': 30},
          'xn': {'type': 'integer', 'minimum': 2000, 'maximum': 2100},
          'xq': {'type': 'integer', 'minimum': 0, 'maximum': 2},
        },
        'required': ['kind', 'names'],
      },
    ),
    resolveInvocation: _resolveAiInvocation,
  );

  static Future<CliAiToolInvocation> _resolveAiInvocation(
    CliRunContext context,
    Map<String, dynamic> args,
  ) async {
    final rawKind = args['kind'];
    final rawNames = args['names'];
    if (rawKind is! String || rawNames is! List || rawNames.length != 1 ||
        rawNames.single is! String) {
      throw CliUsageException('kind 必须为 teacher / klass / course / classroom，names 需为一个名称。');
    }
    const selectorByKind = {
      'teacher': 'teachers',
      'klass': 'classes',
      'course': 'courses',
      'classroom': 'classrooms',
    };
    final selector = selectorByKind[rawKind];
    if (selector == null) throw CliUsageException('不支持的公共课表类型。');
    final name = (rawNames.single as String).trim();
    if (name.isEmpty) throw CliUsageException('names 中的名称不能为空。');

    final year = args['xn'];
    final term = args['xq'];
    final week = args['week'];
    if ((year != null && year is! int) || (term != null && term is! int) ||
        (week != null && week is! int)) {
      throw CliUsageException('xn / xq / week 参数类型应为整数。');
    }
    final resolvedTerm = _termOf(context);
    final termCode = '${year ?? resolvedTerm.xn},${term ?? resolvedTerm.xqM}';
    Future<String> resolveName(
      String optionSelector,
      String query, {
      Map<String, String> filters = const {},
    }) async {
      final options = await executeCliCommand(PublicOptionsCommand(), CliRunContext(
        kernel: context.kernel,
        options: CliOptions(
          flags: {'term': termCode, ...filters},
          positionals: <String>['public-options', optionSelector],
        ),
        verbose: context.verbose,
        diagnostics: context.diagnostics,
        now: context.now,
        commandRegistry: context.commandRegistry,
      ));
      final rawItems = options.data['items'];
      if (rawItems is! List) throw CliException(CliErrorCode.unavailable, '公共查询没有返回可选名称。');
      final candidates = [for (final item in rawItems) if (item is Map) Map<String, Object?>.from(item)];
      final exact = candidates.where((item) =>
          item['displayName'] == query || item['name'] == query || item['code'] == query).toList();
      final matches = exact.isNotEmpty
          ? exact
          : candidates.where((item) =>
              '${item['displayName'] ?? item['name'] ?? ''}'.contains(query) ||
              query.contains('${item['displayName'] ?? item['name'] ?? ''}')).toList();
      if (matches.length != 1) {
        final examples = matches.isEmpty ? candidates.take(8) : matches.take(8);
        final labels = examples.map((item) => '${item['displayName'] ?? item['name']}').join('、');
        throw CliException(
          CliErrorCode.unavailable,
          matches.isEmpty ? '没有找到名称「$query」的对象。' : '名称「$query」匹配到多个对象，需澄清。',
          hint: labels.isEmpty ? null : '候选：$labels',
        );
      }
      final code = '${matches.single['code'] ?? ''}'.trim();
      if (code.isEmpty) throw CliException(CliErrorCode.unavailable, '匹配项没有教务查询代码。');
      return code;
    }

    String? campusCode;
    if (rawKind == 'classroom') {
      final campusName = args['campus'];
      if (campusName is! String || campusName.trim().isEmpty) {
        throw CliUsageException('教室课表需要 campus 校园区名称。');
      }
      campusCode = await resolveName('campuses', campusName.trim());
    }
    final code = await resolveName(
      selector,
      name,
      filters: rawKind == 'classroom' ? {'campus': campusCode!} : const {},
    );
    if (code.isEmpty) throw CliException(CliErrorCode.unavailable, '匹配项没有教务查询代码。');
    return (
      positionals: <String>[],
      flags: {
        'kind': switch (rawKind) {
          'teacher' => 'SB02',
          'klass' => 'SB03',
          'classroom' => 'SB04',
          _ => 'SB01',
        },
        if (rawKind == 'teacher') 'teacher': code,
        if (rawKind == 'klass') 'class': code,
        if (rawKind == 'course') 'course': code,
        if (rawKind == 'classroom') ...{'room': code, 'campus': campusCode!},
        if (week != null) 'week': '$week',
        'term': termCode,
      },
    );
  }

  @override
  String get name => 'timetable';

  @override
  String get summary => '查教师/班级/教室/课程的课表（教务公共查询）';

  @override
  String get usage =>
      'sjxufe timetable --kind <klass|teacher|classroom|course> [过滤参数]\n'
      '            [--term 2026,0] [--use-defaults] [--account-defaults] [--campus <校区码>] [--raw]\n'
      '  --use-defaults 从已发布学期选择（优先当前，再取首项）；显式 --term 优先。\n'
      '  --account-defaults 仅班级/教室课表：默认已发布学期，并按账号预填本班或校区。\n'
      '                     显式指定班级查询范围或教室校区时，不混入账号预填。\n'
      '  --class <班级码>      / --teacher <教师码> / --course <课程码>\n'
      '  --building <楼房码>   / --room <教室码>（--kind classroom 用）\n'
      '  --department <院系码> / --major <专业码> / --grade <年级>（班级课表细化）\n'
      '  --train-level CODE  班级课表的培养层次，默认本科 05；不限用 --train-level=\n'
      '                     候选代码见 public-options train-levels\n'
      '  --raw  同时返回原始 HTML（排查解析问题时用）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final kindCode = ctx.options.optOr('kind', 'klass');
    final kind = switch (kindCode.trim().toLowerCase()) {
      'klass' => PublicQueryKind.klass,
      'teacher' => PublicQueryKind.teacher,
      'classroom' => PublicQueryKind.classroom,
      'course' => PublicQueryKind.course,
      _ => PublicQueryKind.kindOfMenu(kindCode),
    };
    if (kind == null) {
      throw CliUsageException(
        '--kind 只认 klass / teacher / classroom / course（收到 "${ctx.options.opt('kind')}"）',
      );
    }
    if (kind != PublicQueryKind.klass && ctx.options.has('train-level')) {
      throw CliUsageException('--train-level 仅适用于班级课表');
    }
    final accountDefaults = ctx.options.boolOf('account-defaults');
    if (accountDefaults && kind != PublicQueryKind.klass && kind != PublicQueryKind.classroom) {
      throw CliUsageException('--account-defaults 仅适用于班级或教室课表');
    }
    if (accountDefaults) _validateAccountPrefillTerm(ctx);
    final request = PublicQueryRequest(
      kind: kind,
      term: _termOf(ctx),
      campusCode: ctx.options.optOr('campus', ''),
      departmentCode: ctx.options.optOr('department', ''),
      majorCode: ctx.options.optOr('major', ''),
      classCode: ctx.options.optOr('class', ''),
      teacherCode: ctx.options.optOr('teacher', ''),
      courseCode: ctx.options.optOr('course', ''),
      buildingCode: ctx.options.optOr('building', ''),
      roomCode: ctx.options.optOr('room', ''),
      grade: ctx.options.optOr('grade', ''),
      trainLevel: kind == PublicQueryKind.klass ? _classTrainLevel(ctx.options) : '',
    );
    final manualScope = switch (kind) {
      PublicQueryKind.klass => _classScopeFlags.any(ctx.options.has),
      PublicQueryKind.classroom => ctx.options.has('campus'),
      _ => false,
    };
    final prefill = accountDefaults && !manualScope;
    if (!request.ready && !prefill) {
      throw CliUsageException(
        '${kind.title}缺少过滤条件：'
        '${switch (kind) {
          PublicQueryKind.course => '--course',
          PublicQueryKind.teacher => '--teacher',
          PublicQueryKind.classroom => '--campus',
          PublicQueryKind.klass => '--class / --major / --department / --campus 任一',
        }}',
      );
    }

    final account = prefill ? await ctx.ensureAccount() : null;
    final profile = account == null ? null : await _requireAccountProfile(ctx, account);
    final service = await ctx.kernel.publicQuery(account: account);
    final jsessionId = await _jsession(ctx, account: account);
    final term = _usePublishedDefault(ctx, accountDefaults: accountDefaults)
        ? await _requirePublishedTerm(service.options, jsessionId, request.term)
        : request.term;
    var effectiveRequest = request.copyWith(term: term);
    if (profile != null) {
      final defaults = await service.options.accountDefaults(
        jsessionId: jsessionId,
        profile: profile,
        term: term,
        fallbackYear: ctx.now.year,
      );
      if (kind == PublicQueryKind.klass) {
        final klass = defaults.klass;
        // The GUI can show unmatched fields and let the user decide. A CLI
        // query must not silently replace "my class" with a broader report.
        if (klass == null || klass.code.trim().isEmpty) {
          throw CliException(
            CliErrorCode.unavailable,
            '未在所选学期匹配到本账号的班级，没有查询课表。',
            hint: '用 public-options classes 查询候选，再显式指定 --class。',
          );
        }
        effectiveRequest = effectiveRequest.copyWith(
          campusCode: defaults.campus?.code ?? '',
          departmentCode: defaults.college?.code ?? '',
          majorCode: defaults.major?.code ?? '',
          classCode: klass.code,
          grade: defaults.grade,
        );
      } else {
        final campus = defaults.campus;
        if (campus == null || campus.code.trim().isEmpty) {
          throw CliException(
            CliErrorCode.unavailable,
            '未能匹配到账号的教务校区，没有查询教室课表。',
            hint: '用 public-options campuses 查询候选，再显式指定 --campus。',
          );
        }
        effectiveRequest = effectiveRequest.copyWith(campusCode: campus.code);
      }
    }
    final result = await service.report(
      jsessionId: jsessionId,
      request: effectiveRequest,
    );
    final timetables = result.timetables;

    return CliCommandResult(
      {
        'kind': kind.name,
        'term': _publicTermJson(effectiveRequest.term),
        if (kind == PublicQueryKind.klass) 'trainLevel': request.trainLevel,
        if (accountDefaults) 'filters': {
          if (effectiveRequest.campusCode.isNotEmpty) 'campus': effectiveRequest.campusCode,
          if (effectiveRequest.departmentCode.isNotEmpty) 'department': effectiveRequest.departmentCode,
          if (effectiveRequest.majorCode.isNotEmpty) 'major': effectiveRequest.majorCode,
          if (effectiveRequest.classCode.isNotEmpty) 'class': effectiveRequest.classCode,
          if (kind == PublicQueryKind.klass)
            'grade': effectiveRequest.grade.isEmpty ? '${term.xn}' : effectiveRequest.grade,
          if (effectiveRequest.buildingCode.isNotEmpty) 'building': effectiveRequest.buildingCode,
          if (effectiveRequest.roomCode.isNotEmpty) 'room': effectiveRequest.roomCode,
        },
        'empty': result.isEmpty,
        'count': timetables.length,
        'timetables': [for (final t in timetables) _timetableJson(t)],
        if (ctx.options.boolOf('raw')) 'html': result.html,
      },
      meta: {'source': 'network'},
      human: timetables.isEmpty
          ? '没有检索到记录（${kind.title}）'
          : timetables.map((t) => t.toString()).join('\n'),
    );
  }
}

/// `sjxufe free-classroom` —— 某学期某天，哪些教室是空的。
///
/// 与 GUI 使用同一占用模型：校区级查询用教室目录补齐未排课的房间。
/// ⚠ 这是**只读查询**，不发任何写操作。
class FreeClassroomCommand extends CliCommand {
  void _requireOccupancyReport(PublicQueryResult result) {
    if (!result.canInferClassroomAvailability) {
      throw CliException(CliErrorCode.network, PublicQueryResult.classroomAvailabilityUnknown);
    }
  }

  @override
  String get name => 'free-classroom';

  @override
  String get summary => '找空教室（按校区，可细化到楼房/星期/节次）';

  @override
  String get usage =>
      'sjxufe free-classroom rooms (--campus <校区码> | --use-defaults) [--query TEXT]\n'
      '  按名称或类型搜索校区教室目录，返回教室码、容量、类型及楼层分组；不查课表。\n'
      'sjxufe free-classroom [--use-defaults] [--campus <校区码>] [--building <楼房码>] [--term 2026,0]\n'
      '            [--week 1..30] [--weekdays 1,3,5] [--periods 1-2,5,8-9]\n'
      '            [--room <教室码或名称/别名> [--include-weekend] [--min-periods 1..12]]\n'
      '  默认按时间找空教室；--room 支持教室码、GUI 同源名称解析及已登记别名，\n'
      '  并按教室列指定周排课占用、空档及整学期固定空闲时段。\n'
      '  按时间查询的 JSON 同时返回平铺结果和按楼房、楼层分组的索引。\n'
      '  平铺结果的 roomCode 可直接传给 --room；未唯一匹配时为 null。\n'
      '  --use-defaults 使用 GUI 的已发布学期、我的校区、默认教学楼与按当前时间选节；显式参数优先。\n'
      '  自动选节时返回 autoPeriodSelection，包含选节说明及下一段开始时间。\n'
      '  --building= 查询整个校区。未使用 --use-defaults 时必传校区，默认查 1–12 节。\n'
      '  按教室查询时 --use-defaults 默认包含周末，可用 --include-weekend=false 关闭。\n'
      '  --weekday / --period 仍兼容旧版单值写法。';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final subcommand = ctx.options.rest;
    if (subcommand.isNotEmpty) {
      if (subcommand.length == 1 && subcommand.single == 'rooms') {
        return _rooms(ctx);
      }
      throw CliUsageException('只支持 free-classroom rooms 子命令');
    }
    if (ctx.options.has('query')) {
      throw CliUsageException('--query TEXT 仅用于 free-classroom rooms');
    }
    final useDefaults = ctx.options.boolOf('use-defaults');
    var campus = ctx.options.opt('campus');
    if ((campus == null || campus.trim().isEmpty) &&
        (!useDefaults || ctx.options.has('campus'))) {
      throw CliUsageException(
        '缺少教务校区码：`sjxufe free-classroom --campus <校区码>`',
      );
    }
    int? bounded(String name, int max) {
      if (!ctx.options.has(name)) return null;
      final value = ctx.options.intOpt(name);
      if (value == null || value < 1 || value > max) {
        throw CliUsageException('--$name 只认 1..$max');
      }
      return value;
    }

    final week = bounded('week', 30);
    final roomQuery = ctx.options.optOr('room', '').trim();
    var roomCode = roomQuery;
    final explicitBuilding = ctx.options.opt('building');
    if (ctx.options.has('building') && explicitBuilding == null) {
      throw CliUsageException('--building 需要楼房码；全校区请用 --building=');
    }
    if (roomCode.isNotEmpty && (explicitBuilding?.isNotEmpty ?? false)) {
      throw CliUsageException('--room 与 --building 不能同时使用');
    }
    final weekdays = roomCode.isEmpty ? _parseClassroomWeekdays(ctx) : const <int>[];
    final autoPeriods = roomCode.isEmpty && useDefaults &&
        !ctx.options.has('periods') && !ctx.options.has('period');
    var periodBlocks = roomCode.isEmpty && !autoPeriods
        ? _parseClassroomPeriods(ctx)
        : const <(int, int)>[];
    final minPeriods = roomCode.isNotEmpty ? bounded('min-periods', 12) ?? 1 : 1;
    if (ctx.options.has('term') &&
        (ctx.options.opt('term')?.trim().isEmpty ?? true)) {
      throw CliUsageException('--term 需要学期码，例如 2026,0');
    }
    final requestedTerm = _termOf(ctx);

    final campusLabel = campus == null
        ? (await ctx.kernel.myCampusPreference()).campus?.label
        : null;
    if (campus == null && campusLabel == null) {
      throw CliUsageException('未设置「我的校区」，请显式传入 --campus <校区码>');
    }

    final service = await ctx.kernel.publicQuery();
    final jsessionId = await _jsession(ctx);
    campus ??= await _matchCampus(service.options, jsessionId, campusLabel!);
    final term = _usePublishedDefault(ctx)
        ? await _requirePublishedTerm(service.options, jsessionId, requestedTerm)
        : requestedTerm;
    var building = '';
    if (roomCode.isEmpty) {
      building = explicitBuilding ?? '';
      if (useDefaults && explicitBuilding == null) {
        final wanted = (await ctx.kernel.publicQueryPreferences()).building;
        if (wanted != null && wanted.campusCode == campus) {
          try {
            final buildings = await service.options.buildings(
              jsessionId: jsessionId,
              campusCode: campus,
            );
            building = wanted.codeInCampus(campus, buildings.map((b) => b.code)) ?? '';
          } on Exception catch (error) {
            if (isJwSessionExpiredError(error) ||
                (error is DioException && error.type == DioExceptionType.cancel)) {
              rethrow;
            }
            // As in the GUI, a failed default lookup leaves the filter empty.
          }
        }
      }
    }
    var aliases = const ClassroomAliasTable.empty();
    ClassroomInfo? selected;
    if (roomCode.isNotEmpty) {
      final roomDirectory = parseClassroomInfos(await service.options.classrooms(
        jsessionId: jsessionId,
        campusCode: campus,
      ), deduplicateNames: false);
      aliases = await ctx.kernel.classroomAliases();
      for (final item in roomDirectory) {
        if (item.code == roomQuery) {
          selected = item;
          break;
        }
      }
      selected ??= classroomInfoNamed(
            roomDirectory,
            roomQuery,
            aliases: aliases,
          );
      // classroomInfoNamed may return a saved snapshot when the live directory
      // has no match. CLI requests must use a currently listed room code.
      if (selected == null ||
          !roomDirectory.any((item) => item.code == selected!.code)) {
        throw CliUsageException(
          '--room 未能在该校区教室清单中解析为有效教室码或名称',
          hint: '可传教室码/名称，或先用 classroom-aliases remember 登记别名。',
        );
      }
      roomCode = selected.code;
    }
    final request = PublicQueryRequest(
      kind: PublicQueryKind.classroom,
      term: term,
      campusCode: campus,
      buildingCode: building,
      roomCode: roomCode,
    );
    if (roomCode.isNotEmpty) {
      final result = await service.report(
        jsessionId: jsessionId,
        request: request,
      );
      _requireOccupancyReport(result);
      final room = classroomOccupancyForRoom(
        timetables: result.timetables,
        room: selected!,
        aliases: aliases,
      );
      if (room == null) {
        throw CliException(
          CliErrorCode.network,
          '教务报表中的名称与所选教室无法对应，不能确认空闲时段。',
          hint: '若确认是同一间教室，可先用 classroom-aliases remember 登记报表名称。',
        );
      }
      final teachingWeek = week ?? _classroomWeek(ctx, term, useDefaults);
      final includeWeekend = ctx.options.has('include-weekend')
          ? ctx.options.boolOf('include-weekend')
          : useDefaults;
      final weeks = [for (var w = 1; w <= kClassroomFreeWeeks; w++) w];
      final weekly = roomFreeWindows(
        room: room,
        week: teachingWeek,
        includeWeekend: includeWeekend,
        minPeriods: minPeriods,
      );
      final common = roomCommonFreeWindows(
        room: room,
        weeks: weeks,
        includeWeekend: includeWeekend,
        minPeriods: minPeriods,
      );
      return CliCommandResult(
        {
          'mode': 'by-room',
          'term': {'code': request.term.code, 'name': request.term.name},
          'campus': campus,
          'room': {
            'code': roomCode,
            'name': room.name,
            'building': room.building,
            'kind': room.kind,
            'capacity': room.capacity,
          },
          'week': teachingWeek,
          'termWeeks': kClassroomFreeWeeks,
          'includeWeekend': includeWeekend,
          'minPeriods': minPeriods,
          'scheduledSlotCount': room.slots.length,
          'weeklyOccupied': [
            for (final slot in room.slots)
              if (slot.coversWeek(teachingWeek) &&
                  (includeWeekend || slot.weekday <= DateTime.friday))
                {
                  'weekday': slot.weekday,
                  'startPeriod': slot.startPeriod,
                  'endPeriod': slot.endPeriod,
                  'courseName': slot.courseName,
                },
          ],
          'weeklyFreeCount': weekly.length,
          'weeklyLongestFreePeriods': longestFreeWindowPeriods(weekly),
          'weeklyFree': [for (final window in weekly) _freeWindowJson(window)],
          'termCommonFreeCount': common.length,
          'termCommonFree': [for (final window in common) _freeWindowJson(window)],
        },
        meta: {'source': 'network'},
        human: '按教室查询完成：本周及整学期固定空闲时段已计算。',
      );
    }
    ClassroomAutoPeriodSelection? autoSelection;
    if (autoPeriods) {
      // GUI selects the current day's time window, even for historical reports.
      final table = await ctx.kernel.periodTableRepository.getCurrentTable(
        now: ctx.now,
        terms: AppKernel.offlineSemesterTerms(),
      );
      autoSelection = classroomAutoPeriodSelection(table: table, now: ctx.now);
      if (autoSelection == null) {
        throw CliUsageException('无法按当前作息表选节，请显式传入 --periods');
      }
      final range = autoSelection.range;
      periodBlocks = [(range.start, range.end)];
    }
    final campusWide = request.buildingCode.isEmpty;
    final PublicQueryResult result;
    try {
      result = await service.report(jsessionId: jsessionId, request: request);
    } catch (error) {
      if (!campusWide || !'$error'.contains('凭证')) rethrow;
      final failure = classifyCliError(error, verbose: ctx.verbose);
      throw CliException(
        failure.code,
        failure.message,
        hint: '整校区报表有时会返回凭证错误。请加 `--building <楼房码>`，缩小到一栋楼后重试。',
        details: failure.details,
      );
    }
    _requireOccupancyReport(result);
    var directory = const <ClassroomInfo>[];
    if (campusWide || result.timetables.isNotEmpty) {
      try {
        directory = parseClassroomInfos(await service.options.classrooms(
          jsessionId: jsessionId,
          campusCode: campus,
        ), deduplicateNames: false);
      } on DioException {
        if (campusWide) rethrow;
        // A building report is still usable when identity enrichment fails.
      }
    }
    final rooms = classroomOccupanciesOf(
      timetables: result.timetables,
      rooms: directory,
      includeDirectoryOnly: campusWide,
    );
    final subtitles = <String, String>{
      for (final table in result.timetables)
        normalizePublicQueryName(table.owner): table.subtitle,
    };

    final teachingWeek = week ?? _classroomWeek(ctx, term, useDefaults);

    final hits = freeClassroomsAt(
      rooms: rooms,
      week: teachingWeek,
      weekdays: weekdays,
      startPeriod: periodBlocks.first.$1,
      endPeriod: periodBlocks.last.$2,
      periodBlocks: periodBlocks,
    );
    final free = [
      for (final hit in hits)
        {
          'room': hit.room.name,
          'roomCode': hit.room.code.isEmpty ? null : hit.room.code,
          'building': hit.room.building,
          'kind': hit.room.kind,
          'capacity': hit.room.capacity,
          'allFree': hit.allFree,
          'freeWeekdays': hit.freeWeekdays,
          'busyWeekdays': hit.busyWeekdays,
          if (hit.busyCourses.isNotEmpty)
            'busyCourses': {
              for (final entry in hit.busyCourses.entries)
                entry.key.toString(): entry.value,
            },
          'subtitle': subtitles[hit.room.matchKey] ?? '',
        },
    ];

    final nextSegment = autoSelection?.nextSegment;
    final humanSummary = free.isEmpty
        ? '没有符合条件的空闲教室'
        : '空闲教室：${free.map((f) => f['room']).join('、')}';
    return CliCommandResult(
      {
        'term': {'code': request.term.code, 'name': request.term.name},
        'campus': campus,
        'building': request.buildingCode,
        'mode': 'by-time',
        'weekdays': weekdays,
        'teachingWeek': teachingWeek,
        'classroomSource': !campusWide || directory.isEmpty ? 'report' : 'report+directory',
        'roomDirectoryAvailable': directory.isNotEmpty,
        'periods': [for (final (start, end) in periodBlocks) {'start': start, 'end': end}],
        if (autoSelection != null)
          'autoPeriodSelection': {
            'clock': autoSelection.clock,
            'startTime': autoSelection.startTime,
            'nextSegment': nextSegment == null
                ? null
                : {
                    'startPeriod': nextSegment.startPeriod,
                    'startTime': nextSegment.startTime,
                  },
            'message': autoSelection.message,
          },
        'classrooms': rooms.length,
        'freeCount': free.length,
        'allFreeCount': hits.where((hit) => hit.allFree).length,
        'free': free,
        'floorGroups': [
          for (final group in groupFreeHitsByFloor(hits))
            {
              'building': group.building,
              'floor': group.floor,
              'label': group.label,
              'count': group.count,
              'rooms': [for (final hit in group.items) hit.room.name],
            },
        ],
      },
      meta: {'source': 'network'},
      human: autoSelection == null
          ? humanSummary
          : '${autoSelection.message}\n$humanSummary',
    );
  }

  Future<CliCommandResult> _rooms(CliRunContext ctx) async {
    const allowed = {
      'campus', 'use-defaults', 'query', 'account', 'data-dir', 'assets-dir',
      'timeout', 'json', 'human', 'verbose',
    };
    final unexpected = ctx.options.flags.keys.where((flag) => !allowed.contains(flag));
    if (unexpected.isNotEmpty) {
      throw CliUsageException('教室目录不支持 --${unexpected.first}');
    }
    final query = ctx.options.opt('query');
    if (ctx.options.has('query') && query == null) {
      throw CliUsageException('--query 需要教室名称或类型');
    }
    var campus = ctx.options.opt('campus')?.trim();
    if ((campus == null && !ctx.options.boolOf('use-defaults')) ||
        (ctx.options.has('campus') && (campus?.isEmpty ?? true))) {
      throw CliUsageException('请传入 --campus <校区码> 或使用 --use-defaults');
    }
    final campusLabel = campus == null
        ? (await ctx.kernel.myCampusPreference()).campus?.label
        : null;
    if (campus == null && campusLabel == null) {
      throw CliUsageException('未设置「我的校区」，请显式传入 --campus <校区码>');
    }
    final options = (await ctx.kernel.publicQuery()).options;
    final jsessionId = await _jsession(ctx);
    campus ??= await _matchCampus(options, jsessionId, campusLabel!);
    final directory = parseClassroomInfos(
      await options.classrooms(jsessionId: jsessionId, campusCode: campus),
      deduplicateNames: false,
    );
    final rooms = filterClassroomDirectory(directory, query ?? '');
    return CliCommandResult(
      {
        'mode': 'room-directory',
        'campus': campus,
        'count': rooms.length,
        'rooms': [
          for (final room in rooms)
            {
              'code': room.code,
              'name': room.name,
              'kind': room.kind,
              'capacity': room.capacity,
              'label': room.label,
            },
        ],
        'floorGroups': [
          for (final group in groupClassroomsByFloor(rooms))
            {
              'building': group.building,
              'floor': group.floor,
              'label': group.label,
              'count': group.count,
              'roomCodes': [for (final room in group.items) room.code],
            },
        ],
      },
      meta: {'source': 'network'},
      human: '校区 $campus：${rooms.length} 间符合条件的教室',
    );
  }

  Future<String> _matchCampus(
    PublicQueryOptionsService options,
    String jsessionId,
    String campusLabel,
  ) async {
    final campuses = await options.campuses(jsessionId: jsessionId);
    final campus = matchPublicQueryOption(campuses, campusLabel)?.code;
    if (campus == null || campus.isEmpty) {
      throw CliUsageException('「我的校区」无法匹配教务校区，请显式传入 --campus <校区码>');
    }
    return campus;
  }
}

Map<String, Object?> _freeWindowJson(FreeWindow window) => {
  'weekday': window.weekday,
  'weekdayLabel': weekdayLabel(window.weekday),
  'startPeriod': window.startPeriod,
  'endPeriod': window.endPeriod,
  'periods': window.periods,
  'label': window.compactLabel,
  if (window.week > 0) 'week': window.week,
};

List<int> _parseClassroomWeekdays(CliRunContext ctx) {
  final plural = ctx.options.opt('weekdays');
  final singular = ctx.options.opt('weekday');
  if (plural != null && singular != null) {
    throw CliUsageException('--weekday 与 --weekdays 不能同时使用');
  }
  final raw = plural ?? singular;
  if (raw == null) return [ctx.now.weekday];
  final values = raw.split(',').map((item) => int.tryParse(item.trim())).toList();
  if (values.any((value) => value == null || value < 1 || value > 7) ||
      values.toSet().length != values.length) {
    throw CliUsageException('--weekdays 只认 1..7 的不重复星期');
  }
  return values.cast<int>()..sort();
}

List<(int, int)> _parseClassroomPeriods(CliRunContext ctx) {
  final plural = ctx.options.opt('periods');
  final singular = ctx.options.opt('period');
  if (ctx.options.has('periods') && plural == null) {
    throw CliUsageException('--periods 需要节次范围，例如 1,3-4,8-9');
  }
  if (ctx.options.has('period') && singular == null) {
    throw CliUsageException('--period 只认 1..12');
  }
  if (plural != null && singular != null) {
    throw CliUsageException('--period 与 --periods 不能同时使用');
  }
  final raw = plural ?? singular;
  if (raw == null) return const [(1, 12)];
  if (plural == null) {
    final value = int.tryParse(raw);
    if (value == null || value < 1 || value > 12) {
      throw CliUsageException('--period 只认 1..12');
    }
    return [(value, value)];
  }
  final ranges = <(int, int)>[];
  for (final token in raw.split(',')) {
    final match = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(token.trim());
    if (match == null) throw CliUsageException('--periods 格式示例：1,3-4,8-9');
    final start = int.parse(match.group(1)!);
    final end = int.parse(match.group(2) ?? match.group(1)!);
    if (start < 1 || end > 12 || start > end) {
      throw CliUsageException('--periods 节次范围只认 1..12 且起始不能大于结束');
    }
    ranges.add((start, end));
  }
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  for (var i = 1; i < ranges.length; i++) {
    if (ranges[i].$1 <= ranges[i - 1].$2) {
      throw CliUsageException('--periods 节次不能重复或重叠');
    }
  }
  return ranges;
}

/// List GUI-backed selector options through the shared application service.
class PublicOptionsCommand extends CliCommand {
  @override
  String get name => 'public-options';

  @override
  String get summary => '列出公共查询的各类筛选选项';

  @override
  String get usage =>
      'sjxufe public-options <campuses|departments|colleges|majors|train-levels|buildings|classrooms|classes|teachers|courses> [过滤参数]\n'
      '  --year YYYY --college CODE --campus CODE --building CODE --term 2026,0\n'
      '  --department CODE --major CODE --grade YYYY\n'
      '  --query TEXT 按名称或代码搜索已筛选的候选（同 GUI 匹配规则）。\n'
      '  classes / teachers / courses 可用 --use-defaults 从已发布学期选择；显式 --term 优先。\n'
      '  classes --account-defaults 用账号预填班级候选范围，不选班；显式筛选不混用预填。\n'
      'sjxufe public-options account-defaults [--term 2026,0]';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    if (ctx.options.rest.length != 1) {
      throw CliUsageException('必须指定一个 public-options 选择器');
    }
    final selector = ctx.options.rest.single;
    final query = ctx.options.opt('query');
    if (ctx.options.has('query') &&
        (selector == 'account-defaults' || query == null)) {
      throw CliUsageException('--query TEXT 仅用于搜索候选列表');
    }
    if (selector == 'account-defaults') return _accountDefaults(ctx);
    if (!const {
      'campuses', 'departments', 'colleges', 'majors', 'train-levels',
      'buildings', 'classrooms', 'classes', 'teachers', 'courses',
    }.contains(selector)) {
      throw CliUsageException('未知选择器：$selector');
    }
    final accountDefaults = ctx.options.boolOf('account-defaults');
    if (accountDefaults && selector != 'classes') {
      throw CliUsageException('--account-defaults 仅适用于 classes 候选');
    }
    if (accountDefaults) _validateAccountPrefillTerm(ctx);
    String requiredFlag(String name) {
      final value = ctx.options.opt(name);
      if (value == null || value.trim().isEmpty) {
        throw CliUsageException('--$name 是该选择器的必填过滤条件');
      }
      return value;
    }

    final requested = _termOf(ctx);
    final prefill = accountDefaults && !_classScopeFlags.any(ctx.options.has);
    final account = prefill ? await ctx.ensureAccount() : null;
    final profile = account == null ? null : await _requireAccountProfile(ctx, account);
    final service = (await ctx.kernel.publicQuery(account: account)).options;
    final jsessionId = await _jsession(ctx, account: account);
    final termDependent = const {'classes', 'teachers', 'courses'}.contains(selector);
    final term = termDependent && _usePublishedDefault(ctx, accountDefaults: accountDefaults)
        ? await _requirePublishedTerm(service, jsessionId, requested)
        : requested;
    final year = ctx.options.optOr('year', requested.xn.toString());
    final defaults = profile == null ? null : await service.accountDefaults(
      jsessionId: jsessionId,
      profile: profile,
      term: term,
      fallbackYear: ctx.now.year,
      resolveClass: false,
    );
    final campus = defaults?.campus?.code ?? ctx.options.optOr('campus', '');
    final department = defaults?.college?.code ?? ctx.options.optOr('department', '');
    final major = defaults?.major?.code ?? ctx.options.optOr('major', '');
    final grade = defaults?.grade ?? ctx.options.optOr('grade', '');
    if (prefill && campus.isEmpty && department.isEmpty && major.isEmpty) {
      throw CliException(
        CliErrorCode.unavailable,
        '未能匹配到账号的校区、学院或专业，没有查询全校班级候选。',
        hint: '用 --campus、--department 或 --major 显式指定候选范围。',
      );
    }
    final options = switch (selector) {
      'campuses' => await service.campuses(jsessionId: jsessionId),
      'departments' => await service.departments(jsessionId: jsessionId),
      'colleges' => await service.colleges(jsessionId: jsessionId, year: year),
      'majors' => await service.majors(
          jsessionId: jsessionId,
          year: year,
          collegeCode: requiredFlag('college'),
        ),
      'train-levels' => await service.trainLevels(jsessionId: jsessionId),
      'buildings' => await service.buildings(
          jsessionId: jsessionId,
          campusCode: campus,
        ),
      'classrooms' => await service.classrooms(
          jsessionId: jsessionId,
          campusCode: campus,
          buildingCode: ctx.options.optOr('building', ''),
        ),
      'classes' || 'teachers' || 'courses' => await service.combo(
          jsessionId: jsessionId,
          request: PublicQueryRequest(
            kind: switch (selector) {
              'classes' => PublicQueryKind.klass,
              'teachers' => PublicQueryKind.teacher,
              _ => PublicQueryKind.course,
            },
            term: term,
            campusCode: campus,
            departmentCode: department,
            majorCode: major,
            grade: grade,
          ),
        ),
      _ => throw StateError('validated selector became invalid'),
    };
    final items = [
      for (final option in filterPublicQueryOptions(options, query ?? ''))
        {
          'code': option.code,
          'name': option.name,
          'displayName': option.displayName,
          'bracketCode': option.bracketCode,
        },
    ];
    final human = items.isEmpty
        ? '没有可用选项（$selector）'
        : items.map((item) {
            final code = item['code'];
            final name = item['displayName'];
            return '$code\t$name';
          }).join('\n');
    return CliCommandResult(
      {
        'selector': selector,
        'count': items.length,
        'items': items,
        if (termDependent && (ctx.options.boolOf('use-defaults') || accountDefaults))
          'term': _publicTermJson(term),
        if (accountDefaults) 'filters': {
          if (campus.isNotEmpty) 'campus': campus,
          if (department.isNotEmpty) 'department': department,
          if (major.isNotEmpty) 'major': major,
          'grade': grade.isEmpty ? '${term.xn}' : grade,
        },
      },
      meta: {'source': 'network'},
      human: human,
    );
  }

  Future<CliCommandResult> _accountDefaults(CliRunContext ctx) async {
    final requested = _termOf(ctx);
    final hasTerm = ctx.options.opt('term')?.trim().isNotEmpty ?? false;
    final account = await ctx.ensureAccount();
    final profile = await _requireAccountProfile(ctx, account);
    final service = (await ctx.kernel.publicQuery(account: account)).options;
    final jsessionId = await _jsession(ctx, account: account);
    final term = hasTerm
        ? requested
        : await _findPublishedTerm(service, jsessionId, requested);
    final defaults = await service.accountDefaults(
      jsessionId: jsessionId,
      profile: profile,
      term: term,
      fallbackYear: ctx.now.year,
    );
    return CliCommandResult({
      'selector': 'account-defaults',
      'term': term?.code,
      'grade': defaults.grade,
      'campus': defaults.campus?.code,
      'college': defaults.college?.code,
      'major': defaults.major?.code,
      'class': defaults.klass?.code,
    }, meta: {'source': 'network'});
  }
}

/// 多班共同空闲时段。复用 GUI 的公共查询服务与纯 Dart 空闲时段计算。
class FreeTimeCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'find_free_time',
      description: '计算本人、教师或班级的空闲时段。可传 teachers / classes 名称列表（可同时查询多人/多班），名称会唯一解析后交给公共课表与同一空闲算法；不传目标时查询本人课表缓存。',
      parameters: {
        'type': 'object',
        'properties': {
          'classes': {'type': 'array', 'items': {'type': 'string'}, 'maxItems': 6},
          'teachers': {'type': 'array', 'items': {'type': 'string'}, 'maxItems': 6},
          'date': {'type': 'string', 'description': 'today / tomorrow / YYYY-MM-DD / MM-DD'},
          'weekday': {'type': 'integer', 'minimum': 1, 'maximum': 7},
          'scope': {'type': 'string', 'enum': ['day', 'week']},
          'week': {
            'type': 'integer', 'minimum': 1, 'maximum': kFreeTimeMaxWeek,
            'description': '默认取所选学期的当前教学周；历史学期、开学前或无教学周时取第 1 周。',
          },
          'min_periods': {'type': 'integer', 'minimum': 1, 'maximum': 12},
          'xn': {'type': 'integer', 'minimum': 2000, 'maximum': 2100},
          'xq': {'type': 'integer', 'minimum': 0, 'maximum': 2},
        },
      },
    ),
    resolveInvocation: _resolveAiFreeTime,
  );

  static Future<CliAiToolInvocation> _resolveAiFreeTime(
    CliRunContext context,
    Map<String, dynamic> args,
  ) async {
    List<String> readNames(String key) {
      final value = args[key];
      if (value == null) return const [];
      if (value is! List || value.length > 6 ||
          value.any((item) => item is! String || item.trim().isEmpty)) {
        throw CliUsageException('$key 必须是最多六个非空名称组成的列表。');
      }
      final names = value.cast<String>().map((name) => name.trim()).toList();
      if (names.toSet().length != names.length) {
        throw CliUsageException('$key 中名称不能重复。');
      }
      return names;
    }
    final classNames = readNames('classes');
    final teacherNames = readNames('teachers');
    if (classNames.length + teacherNames.length > 6) {
      throw CliUsageException('teachers 与 classes 总计最多六个查询对象。');
    }
    final selfOnly = classNames.isEmpty && teacherNames.isEmpty;
    if (context.offline && !selfOnly) {
      throw CliException(CliErrorCode.cacheMiss, '教师和班级公共课表没有离线缓存。');
    }
    final year = args['xn'];
    final term = args['xq'];
    final weekArg = args['week'];
    final minPeriods = args['min_periods'];
    final weekdayArg = args['weekday'];
    final dateArg = args['date'];
    final scope = args['scope'] ?? 'day';
    if ((year != null && year is! int) || (term != null && term is! int) ||
        (weekArg != null && weekArg is! int) ||
        (minPeriods != null && minPeriods is! int) ||
        (weekdayArg != null && weekdayArg is! int) ||
        (dateArg != null && dateArg is! String) ||
        (scope is! String || !const {'day', 'week'}.contains(scope))) {
      throw CliUsageException('find_free_time 参数类型或 scope 值无效。');
    }
    if (weekdayArg is int && (weekdayArg < 1 || weekdayArg > 7) ||
        weekArg is int && (weekArg < 1 || weekArg > kFreeTimeMaxWeek) ||
        minPeriods is int && (minPeriods < 1 || minPeriods > 12)) {
      throw CliUsageException('weekday/week/min_periods 超出允许范围。');
    }

    final offlineTerms = AppKernel.offlineSemesterTerms();
    final current = currentSchoolTerm(context.now, terms: offlineTerms);
    final xn = year is int ? year : current.xn;
    final xq = term is int ? term : current.xq;
    var selected = PublicQueryTerm(xn: xn, xqM: xq, name: schoolTermLabel(xn, xq));
    var classCodes = const <String>[];
    var teacherCodes = const <String>[];
    if (!selfOnly) {
      final account = await context.ensureAccount();
      final options = (await context.kernel.publicQuery(account: account)).options;
      final session = await _jsession(context, account: account);
      selected = await _requirePublishedTerm(options, session, selected);
      if ((year != null || term != null) && !selected.matches(xn, xq)) {
        throw CliException(CliErrorCode.unavailable, '教务没有发布所选学期（$xn,$xq）的课表。');
      }
      Future<List<String>> resolveNames(PublicQueryKind kind, List<String> names) async {
        if (names.isEmpty) return const [];
        final items = await options.combo(
          jsessionId: session, request: PublicQueryRequest(kind: kind, term: selected),
        );
        return [for (final name in names) _freeTimeTargetCode(name, items)];
      }
      classCodes = await resolveNames(PublicQueryKind.klass, classNames);
      teacherCodes = await resolveNames(PublicQueryKind.teacher, teacherNames);
    }

    final selectedWeekday = weekdayArg is int
        ? weekdayArg
        : _aiWeekday(dateArg as String?, context.now);
    final week = weekArg is int
        ? weekArg
        : resolveScheduleTermContext(
            now: context.now,
            terms: offlineTerms,
            selected: (xn: selected.xn, xq: selected.xqM),
          ).currentWeek ?? 1;
    return (
      positionals: <String>[],
      flags: {
        if (selfOnly) 'self': 'true',
        if (classCodes.isNotEmpty) 'classes': classCodes.join(','),
        if (teacherCodes.isNotEmpty) 'teachers': teacherCodes.join(','),
        'term': selected.code,
        'week': '$week',
        'min-periods': '${minPeriods is int ? minPeriods : 1}',
        if (scope == 'week') 'weekend': 'true' else 'weekdays': '$selectedWeekday',
      },
    );
  }

  static String _freeTimeTargetCode(String name, List<PublicQueryOption> items) {
    final exact = items.where((item) =>
        item.displayName == name || item.name == name || item.code == name).toList();
    final matches = exact.isNotEmpty
        ? exact : items.where((item) => item.displayName.contains(name)).toList();
    if (matches.length == 1) return matches.single.code;
    final candidates = (matches.isEmpty ? items : matches).take(6)
        .map((item) => item.displayName).join('、');
    throw CliException(
      CliErrorCode.unavailable,
      matches.isEmpty ? '没有找到名称「$name」的对象。' : '名称「$name」不唯一，请澄清。',
      hint: candidates.isEmpty ? null : '候选：$candidates',
    );
  }

  static int _aiWeekday(String? value, DateTime now) {
    if (value == null || value.trim().isEmpty || value == 'today') return now.weekday;
    if (value == 'tomorrow') return now.add(const Duration(days: 1)).weekday;
    final parsed = DateTime.tryParse(value.trim()) ??
        DateTime.tryParse('${now.year}-$value');
    if (parsed == null) throw CliUsageException('date 使用 today/tomorrow/YYYY-MM-DD/MM-DD。');
    return parsed.weekday;
  }

  @override
  String get name => 'free-time';

  @override
  String get summary => '查本人、班级或教师的无课时段';

  @override
  String get usage =>
      'sjxufe free-time --self 或 --classes CODE[,CODE] 和/或 --teachers CODE[,CODE]\n'
      '            [--campus CODE] [--department CODE] [--major CODE]\n'
      '            [--term 2026,0] [--grade YEAR] [--train-level CODE]\n'
      '            [--week 1..$kFreeTimeMaxWeek] [--min-periods 1..12] [--weekend | --weekdays 1,3,5]\n'
      '  --use-defaults 默认查当前教学周，公共课表未指定学期时从已发布学期中选择。\n'
      '  班级培养层次默认本科 05；不限用 --train-level=';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final rawClasses = ctx.options.opt('classes');
    final rawTeachers = ctx.options.opt('teachers');
    final selfMode = ctx.options.boolOf('self');
    List<String> codes(String? raw, String key) {
      if (raw == null || raw.trim().isEmpty) return const [];
      final parsed = raw.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toList();
      if (parsed.length > 6 || parsed.toSet().length != parsed.length) {
        throw CliUsageException('--$key 要提供不超过六个不重复代码');
      }
      return parsed;
    }
    final classCodes = codes(rawClasses, 'classes');
    final teacherCodes = codes(rawTeachers, 'teachers');
    final ownMode = selfMode;
    if (selfMode && (classCodes.isNotEmpty || teacherCodes.isNotEmpty)) {
      throw CliUsageException('--self 不能与 --classes / --teachers 同时使用。');
    }
    if (!ownMode && classCodes.isEmpty && teacherCodes.isEmpty) {
      throw CliUsageException('需提供 --self、--classes 或 --teachers。');
    }
    if (classCodes.length + teacherCodes.length > 6) {
      throw CliUsageException('--classes 与 --teachers 总计最多六个对象。');
    }
    final campus = ctx.options.optOr('campus', '');

    int bounded(String name, int fallback, int max) {
      if (!ctx.options.has(name)) return fallback;
      final value = ctx.options.intOpt(name);
      if (value == null || value < 1 || value > max) {
        throw CliUsageException('--$name 只认 1..$max');
      }
      return value;
    }

    final useDefaults = ctx.options.boolOf('use-defaults');
    final week = bounded('week', useDefaults
        ? publicQueryDefaultWeek(ctx.now, AppKernel.offlineSemesterTerms()) : 1,
        kFreeTimeMaxWeek);
    final minPeriods = bounded('min-periods', 1, 12);
    final requestedTerm = _termOf(ctx);
    var term = requestedTerm;
    final trainLevel = classCodes.isEmpty ? '' : _classTrainLevel(ctx.options);
    final targets = <({String? code, String name, String kind, List<ScheduleSlot> slots})>[];
    final unresolved = <Map<String, String>>[];
    var source = 'network';
    if (ownMode) {
      final account = await ctx.ensureAccount();
      final cached = await ctx.kernel.readAccountScheduleCache(
        account: account,
        term: (xn: term.xn, xq: term.xqM),
      );
      final schedule = ctx.offline
          ? cached
          : (cached == null || cached.entries.isEmpty
                ? await ctx.kernel.refreshAccountSchedule(
              account: account,
              term: (xn: term.xn, xq: term.xqM),
                  )
                : cached);
      if (schedule == null || schedule.entries.isEmpty) {
        throw CliException(
          ctx.offline ? CliErrorCode.cacheMiss : CliErrorCode.unavailable,
          '没有读取到本人的课表。',
          hint: '先打开课表页生成缓存，或检查本人教务登录状态。',
        );
      }
      source = schedule.fromCache ? 'cache' : 'network';
      targets.add((
        code: null,
        name: '我',
        kind: 'self',
        slots: [
          for (final entry in schedule.entries)
            ...slotsFromClassTimes(entry.classTimes, owner: '我', courseName: entry.courseName),
        ],
      ));
    } else {
      if (ctx.offline) {
        throw CliException(CliErrorCode.cacheMiss, '教师/班级公共课表没有离线缓存。');
      }
      final account = await ctx.ensureAccount();
      final service = await ctx.kernel.publicQuery(account: account);
      final jsessionId = await _jsession(ctx, account: account);
      if (_usePublishedDefault(ctx)) {
        term = await _requirePublishedTerm(service.options, jsessionId, requestedTerm);
      }
      final grade = ctx.options.optOr('grade', term.xn.toString());
      Future<void> loadTarget(String kind, String code, PublicQueryRequest request) async {
        void record(String status) =>
            unresolved.add({'kind': kind, 'code': code, 'status': status});
        try {
          final result = await service.report(jsessionId: jsessionId, request: request);
          if (result.isEmpty) {
            record('no_report');
            return;
          }
          targets.add((
            code: code,
            name: result.timetables.first.owner,
            kind: kind,
            slots: slotsOfTimetables(result.timetables, ownerOf: (_) => '$kind:$code'),
          ));
        } on JwSessionExpiredException {
          record(CliErrorCode.auth.wire);
        } on DioException catch (error) {
          record(isJwSessionExpiredError(error)
              ? CliErrorCode.auth.wire : CliErrorCode.network.wire);
        }
      }

      for (final code in classCodes) {
        await loadTarget('class', code, PublicQueryRequest(
            kind: PublicQueryKind.klass,
            term: term,
            campusCode: campus,
            departmentCode: ctx.options.optOr('department', ''),
            majorCode: ctx.options.optOr('major', ''),
            classCode: code,
            grade: grade,
            trainLevel: trainLevel,
        ));
      }
      for (final code in teacherCodes) {
        await loadTarget('teacher', code, PublicQueryRequest(
            kind: PublicQueryKind.teacher,
            term: term,
            teacherCode: code,
        ));
      }
      if (targets.isEmpty) {
        final statuses = unresolved.map((target) => target['status']).toSet();
        final code = statuses.contains(CliErrorCode.auth.wire) ? CliErrorCode.auth
            : statuses.contains(CliErrorCode.network.wire) ? CliErrorCode.network
            : CliErrorCode.unavailable;
        throw CliException(
          code,
          '没有取得任何所选对象的课表，无法判断共同空闲。',
          details: {'unresolvedTargets': unresolved},
        );
      }
    }

    final weekends = ctx.options.boolOf('weekend');
    final weekdays = ctx.options.has('weekdays') || ctx.options.has('weekday')
        ? _parseClassroomWeekdays(ctx).toSet()
        : weekends ? const {1, 2, 3, 4, 5, 6, 7} : const {1, 2, 3, 4, 5};
    final slots = [for (final target in targets) ...target.slots];
    final complete = unresolved.isEmpty;
    final windows = !complete ? null : rankFreeWindows(findFreeWindows(
      slots: slots,
      week: week,
      weekdays: weekdays,
      minPeriods: minPeriods,
    ));
    final grid = buildOccupancyOwnerGrid(
      occupied: [
        for (final target in targets)
          for (final slot in target.slots)
            (owner: (kind: target.kind, code: target.code, name: target.name), slot: slot),
      ],
      week: week,
    );
    final data = <String, Object?>{
      'term': {'code': term.code, 'name': term.name},
      'campus': campus,
      'week': week,
      'minPeriods': minPeriods,
      'includeWeekend': weekends,
      'complete': complete,
      'unresolvedTargets': unresolved,
      'classes': [
        for (final target in targets)
          {
            if (target.code != null) 'code': target.code,
            'name': target.name,
            'kind': target.kind,
            'slotCount': target.slots.length,
          },
      ],
      'occupancy': [
        for (final day in (weekdays.toList()..sort()))
          {
            'weekday': day,
            'periods': [for (final owners in grid[day].skip(1)) owners.length],
            'ownersByPeriod': [
              for (final owners in grid[day].skip(1))
                [
                  for (final owner in owners)
                    {
                      'kind': owner.kind,
                      if (owner.code != null) 'code': owner.code,
                      'name': owner.name,
                    },
                ],
            ],
          },
      ],
      'freeCount': windows?.length,
      'longestFreePeriods': windows == null ? null : longestFreeWindowPeriods(windows),
      'free': windows == null ? null : [
        for (final window in windows)
          {
            'weekday': window.weekday,
            'weekdayLabel': window.label.split(' ').first,
            'startPeriod': window.startPeriod,
            'endPeriod': window.endPeriod,
            'periods': window.periods,
            'label': window.compactLabel,
            'week': window.week,
          },
      ],
    };
    final human = windows == null
        ? '只取得 ${targets.length} 个对象的课表，无法确认全部对象的共同空闲。\n'
              '未取得：${unresolved.map((item) => item['code']).join('、')}'
        : windows.isEmpty
        ? '所选对象第 $week 周没有共同空档'
        : '共同空闲时段（${windows.length} 段）：\n'
              '${windows.map((window) => '${window.compactLabel}（${window.periods} 节）').join('\n')}';
    return CliCommandResult(data, meta: {'source': source}, human: human);
  }
}
