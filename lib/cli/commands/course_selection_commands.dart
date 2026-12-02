import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_repository.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_filters.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart' show CourseSection;
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_write_check.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';

/// 教务选课查询和显式确认后的写入入口。
class CourseSelectionCommand extends CliCommand {
  @override
  String get name => 'course-selection';

  @override
  String get summary => '查询选课结果、可选课程和教学班；确认后可选课或退选';

  @override
  String get usage =>
      'sjxufe course-selection [result|all|cancelled|session|quota|scopes|departments|grade-majors|optional|sections|timetable|expansion] '
      '[--channel plan|cross-grade] [--scope CODE] [--department CODE] [--njzy CODE]\n'
      '  credit-gap [--cached]  查看毕业学分缺口与未修必修课，不进入选课轮次\n'
      '  optional [--keyword TEXT] [--vacancy true|false] [--category-key KEY] [--attribute TEXT] [--with-credit-targets]\n'
      '    --department only for zxknj; category-key = kclb2_kclb1 from returned categoryOptions\n'
      '    category-key / attribute filter the fetched list locally\n'
      '  sections --internal-code CODE [--course-name TEXT]\n'
      '  timetable|expansion [--channel plan|cross-grade]\n'
      '    displayValues 保留 GUI 显示的学分/人数原文，无法转换的数值为 null。\n'
      '  submit-preview --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false\n'
      '  submit 使用同样参数，另须 --force；预览不执行教务预检或提交\n'
      '    [--channel plan|cross-grade] [--scope CODE] [--department CODE] [--njzy CODE]\n'
      '    [--retake true|false] [--recommend-selection true|false] [--allow-time-conflict true|false]\n'
      '  drop-preview --item-code CODE --course-name NAME  只核对最新结果，不退选\n'
      '  drop --item-code CODE --course-name NAME --term LABEL --force';

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      options.rest.firstOrNull == 'credit-gap'
          ? CliCachedMode.readOnly
          : CliCachedMode.unavailable;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final mode = args.isEmpty ? 'result' : args.first;
    if (args.length > 1 || !const {
      'result', 'all', 'cancelled', 'session', 'quota', 'scopes', 'credit-gap',
      'departments', 'grade-majors', 'optional', 'sections', 'timetable', 'expansion',
      'drop', 'drop-preview', 'submit', 'submit-preview',
    }.contains(mode)) {
      throw CliUsageException(usage);
    }
    if (mode != 'optional' && ctx.options.has('with-credit-targets')) {
      throw CliUsageException('--with-credit-targets 仅适用于 optional。');
    }
    if (mode == 'credit-gap') return _readCreditGap(ctx);
    if (mode == 'drop-preview') return _dropPreview(ctx);
    if (mode == 'drop') return _drop(ctx);
    final channel = switch (ctx.options.optOr('channel', 'plan')) {
      'plan' => SelectionChannel.plan,
      'cross-grade' => SelectionChannel.crossGrade,
      final value => throw CliUsageException(
        '--channel 只认 plan / cross-grade（收到 "$value"）',
      ),
    };
    if (mode == 'submit') return _submit(ctx, channel);
    if (mode == 'submit-preview') return _submit(ctx, channel, preview: true);
    final account = await ctx.ensureAccount();
    try {
      final application = await ctx.kernel.courseSelectionApplication(account: account);
      if (mode == 'all') {
        final result = await application.history();
        if (result == null) {
          throw CliException(
            CliErrorCode.unavailable,
            '未找到本账号的教务学号，请先同步学籍信息。',
            hint: '对同一账号运行 sjxufe student --refresh。',
          );
        }
        return _selectionResult(result);
      }
      if (mode == 'departments') {
        final rows = await application.departments();
        return CliCommandResult({
          'count': rows.length,
          'options': [for (final row in rows) {'code': row.code, 'name': row.name}],
        }, meta: {'source': 'network'});
      }
      if (mode == 'cancelled') {
        final courses = await application.cancelledCourses();
        return CliCommandResult({
          'count': courses.length,
          'courses': [for (final course in courses) {
            'courseCode': course.courseCode,
            'name': course.name,
            'credits': course.credits,
            'teacher': course.teacher,
            'classCode': course.classCode,
            'reason': course.reason,
          }],
        }, meta: {'source': 'network'});
      }
      if (mode == 'result') {
        final result = await application.result();
        return _selectionResult(result);
      }

      final session = await application.session(channel);
      if (mode == 'session') {
        return CliCommandResult(_sessionJson(session), meta: {'source': 'network'});
      }
      if (mode == 'scopes') {
        final rows = await application.scopes(channel);
        final effective = [
          for (var i = 0; i < session.scopeCodes.length; i++)
            {
              'code': session.scopeCodes[i],
              'name': i < session.scopeNames.length ? session.scopeNames[i] : '',
            },
        ];
        return CliCommandResult({
          'options': effective.isNotEmpty
              ? effective
              : [for (final row in rows) {'code': row.code, 'name': row.name}],
          'source': effective.isNotEmpty ? 'session' : 'dropdown',
        }, meta: {'source': 'network'});
      }
      if (mode == 'optional') {
        return await _readOptionalCourses(ctx, application, session, channel);
      }
      if (mode == 'sections') {
        return await _readCourseSections(ctx, application, session, channel);
      }
      if (mode == 'timetable' || mode == 'expansion') {
        if (!session.ok) {
          throw CliException(CliErrorCode.unavailable, '未取得有效的选课轮次信息。');
        }
        final studentId = await application.studentId(session);
        if (studentId.isEmpty) {
          throw CliException(
            CliErrorCode.unavailable,
            '未找到本账号的教务学号，请先同步学籍信息。',
            hint: '对同一账号运行 sjxufe student --refresh。',
          );
        }
        final result = mode == 'timetable'
            ? await application.timetable(session: session)
            : await application.expansion(session: session);
        final isTimetable = mode == 'timetable';
        return CliCommandResult({
          'channel': channel == SelectionChannel.plan ? 'plan' : 'cross-grade',
          'term': session.xnxqDesc,
          'total': result.total,
          'count': result.rows.length,
          'rows': [
            for (final row in result.rows) _extraRowJson(row, isTimetable),
          ],
        }, meta: {'source': 'network'});
      }
      if (mode == 'quota' || mode == 'grade-majors') {
        if (!session.ok) {
          throw CliException(CliErrorCode.unavailable, '未取得有效的选课轮次信息。');
        }
        final studentId = await application.studentId(session);
        if (studentId.isEmpty) {
          throw CliException(
            CliErrorCode.unavailable,
            '未找到本账号的教务学号，请先同步学籍信息。',
            hint: '对同一账号运行 sjxufe student --refresh。',
          );
        }
        if (mode == 'quota') {
          final quota = await application.quota(session);
          if (quota == null) {
            throw CliException(CliErrorCode.unavailable, '未取得有效的选课轮次或本人学号。');
          }
          return CliCommandResult(_quotaJson(quota), meta: {'source': 'network'});
        }
        final scope = ctx.options.opt('scope')?.trim() ?? '';
        if (scope.isEmpty) {
          throw CliUsageException('grade-majors 必须指定 --scope CODE');
        }
        final rows = await application.gradeMajors(
          session: session,
          query: GradeMajorQuery(
            channel: channel,
            scope: scope,
            department: ctx.options.optOr('department', ''),
          ),
        );
        return CliCommandResult({
          'count': rows.length,
          'options': [for (final row in rows) {'code': row.code, 'name': row.name}],
        }, meta: {'source': 'network'});
      }
      throw CliUsageException(usage);
    } on SelectionSessionExpired {
      throw CliException(CliErrorCode.auth, '教务选课会话已失效，请重新登录。');
    }
  }

  Future<CliCommandResult> _submit(
    CliRunContext ctx,
    SelectionChannel channel, {
    bool preview = false,
  }) async {
    final options = ctx.options;
    String value(String name) => options.opt(name)?.trim() ?? '';
    bool explicitBool(String name, {bool required = false}) {
      if (!required && !options.has(name)) return false;
      return switch (options.flags[name]) {
        'true' => true,
        'false' => false,
        _ => throw CliUsageException('--$name 必须明确指定 true 或 false。'),
      };
    }
    final internalCode = value('internal-code');
    final courseCode = value('course-code');
    final name = value('course-name');
    final classCode = value('class-code');
    final term = value('term');
    if (internalCode.isEmpty || courseCode.isEmpty || name.isEmpty || term.isEmpty ||
        !RegExp(r'^[A-Za-z0-9]+-\d+$').hasMatch(classCode) ||
        (preview ? options.has('force') : !options.boolOf('force')) ||
        options.flags.keys.any((key) => !const {
          'internal-code', 'course-code', 'course-name', 'class-code', 'term',
          'buy-book', 'force', 'channel', 'scope', 'department', 'njzy', 'retake',
          'recommend-selection', 'allow-time-conflict', 'account', 'data-dir',
          'assets-dir', 'timeout', 'json', 'human', 'verbose',
        }.contains(key))) {
      throw CliUsageException(
        preview
            ? '选课预览须明确指定课程、教学班、学期和教材选项，不接受 --force。'
            : '选课须明确指定课程、教学班、学期和教材选项，并用 --force 确认。',
        hint: usage,
      );
    }
    final buyBook = explicitBool('buy-book', required: true);
    final retake = explicitBool('retake');
    final recommend = explicitBool('recommend-selection');
    final allowConflict = explicitBool('allow-time-conflict');
    final query = OptionalCourseQuery(
      channel: channel, scope: value('scope'), department: value('department'), njzy: value('njzy'),
    );
    final account = await ctx.ensureAccount();
    final application = await ctx.kernel.courseSelectionApplication(account: account);
    if (preview) {
      try {
        final prepared = await application.prepareSubmit(
          query: query, expectedTerm: term, internalCode: internalCode,
          courseCode: courseCode, courseName: name, classCode: classCode,
        );
        final course = prepared.course;
        final section = prepared.section;
        if (course == null || section == null) {
          throw CliException(
            prepared.freshReadFailed ? CliErrorCode.network : CliErrorCode.unavailable,
            prepared.message,
            details: const {'writeAttempted': false},
          );
        }
        return CliCommandResult({
          'term': prepared.termLabel,
          'round': prepared.roundName,
          'scope': prepared.scope,
          'course': _optionalCourseJson(course, null),
          'section': _sectionJson(section),
          'options': {
            'buyBook': buyBook,
            'retake': retake,
            'recommendSelection': recommend,
            'allowTimeConflict': allowConflict,
          },
          'writeAttempted': false,
        }, meta: {'source': 'network'},
          human: '已核对《${course.name}》· 教学班 ${section.classCode}，购买教材：${buyBook ? '是' : '否'}。未执行教务预检，未提交。');
      } on SelectionSessionExpired {
        throw CliException(CliErrorCode.auth, '教务选课会话已失效，请重新登录。');
      }
    }
    final target = {
      'courseCode': courseCode, 'name': name, 'classCode': classCode, 'term': term,
    };
    const hint = '先用同一账号运行 sjxufe course-selection result 核对；不要直接重试。';
    final timeoutOutcome = CliException(
      CliErrorCode.outcomeUnknown,
      '选课请求可能已到达教务，但未能及时核对结果。',
      hint: hint,
      details: target,
    );
    try {
      final outcome = await application.submitChecked(
        query: query,
        expectedTerm: term,
        internalCode: internalCode,
        courseCode: courseCode,
        courseName: name,
        classCode: classCode,
        buyBook: buyBook,
        isCx: retake,
        isYxtj: recommend,
        allowTimeConflict: allowConflict,
        beforeSend: () => ctx.beginRemoteWrite(timeoutOutcome),
      );
      if (!outcome.writeAttempted) {
        throw CliException(outcome.freshReadFailed ? CliErrorCode.network : CliErrorCode.unavailable, outcome.message);
      }
      final check = outcome.check;
      final data = {...target, 'verdict': check?.verdict.name ?? 'unverifiable'};
      if (check?.ok != true) {
        throw CliException(CliErrorCode.outcomeUnknown, outcome.message, details: data, hint: hint);
      }
      return CliCommandResult(data, human: outcome.message, meta: {'source': 'network'});
    } on SelectionSessionExpired {
      throw CliException(CliErrorCode.auth, '教务选课会话已失效，请重新登录。');
    }
  }

  static final _dropItemCode = RegExp(r'^[A-Za-z0-9]+-\d+$');
  static const _dropTargetFlags = {
    'item-code', 'course-name', 'account', 'data-dir', 'assets-dir',
    'timeout', 'json', 'human', 'verbose',
  };

  Future<CliCommandResult> _dropPreview(CliRunContext ctx) async {
    final options = ctx.options;
    final itemCode = options.opt('item-code')?.trim() ?? '';
    final name = options.opt('course-name')?.trim() ?? '';
    if (!_dropItemCode.hasMatch(itemCode) || name.isEmpty ||
        options.flags.keys.any((key) => !_dropTargetFlags.contains(key))) {
      throw CliUsageException('退选预览只接受退选码和课程名，不使用 --force。', hint: usage);
    }
    final account = await ctx.ensureAccount();
    final application = await ctx.kernel.courseSelectionApplication(account: account);
    final preparation = await application.prepareCancel(itemCode: itemCode, courseName: name);
    final course = preparation.course;
    if (!preparation.ok || course == null) {
      throw CliException(
        preparation.readFailed ? CliErrorCode.network : CliErrorCode.unavailable,
        preparation.message,
        details: {'writeAttempted': false, if (preparation.fresh case final fresh?)
          'verdict': fresh.verdict.name},
      );
    }
    return CliCommandResult({
      'termLabel': preparation.termLabel,
      'course': course.toJson(),
      'writeAttempted': false,
    }, meta: {'source': 'network'},
      human: '核对到《${course.name}》（${course.itemCode}），学期：${preparation.termLabel}。未退选；正式操作仍会重新核对。');
  }

  Future<CliCommandResult> _drop(CliRunContext ctx) async {
    final options = ctx.options;
    final itemCode = options.opt('item-code')?.trim() ?? '';
    final name = options.opt('course-name')?.trim() ?? '';
    final term = options.opt('term')?.trim() ?? '';
    if (!_dropItemCode.hasMatch(itemCode) ||
        name.isEmpty || term.isEmpty || !options.boolOf('force') ||
        options.flags.keys.any((key) => !const {
          ..._dropTargetFlags, 'term', 'force',
        }.contains(key))) {
      throw CliUsageException('退选须明确指定退选码、课程名和学期，并用 --force 确认。', hint: usage);
    }
    final account = await ctx.ensureAccount();
    final application = await ctx.kernel.courseSelectionApplication(account: account);
    final unknown = CliException(
      CliErrorCode.outcomeUnknown,
      '退选请求可能已到达教务，但无法确认结果。',
      hint: '先运行 sjxufe course-selection result 核对；不要直接重试。',
    );
    final outcome = await application.cancelChecked(
      itemCode: itemCode,
      courseName: name,
      expectedTerm: term,
      beforeSend: () => ctx.beginRemoteWrite(unknown),
    );
    final check = outcome.check;
    if (!outcome.writeAttempted) {
      throw CliException(
        outcome.freshReadFailed ? CliErrorCode.network : CliErrorCode.unavailable,
        outcome.message,
      );
    }
    if (check == null || check.verdict == SelectionCancelVerdict.unverifiable) {
      throw unknown;
    }
    final data = {
      'verdict': check.verdict.name,
      'requestedName': check.requestedName,
      'droppedNames': check.droppedNames,
      'extraDroppedNames': check.extraDroppedNames,
    };
    if (!check.ok) {
      throw CliException(
        check.alarming ? CliErrorCode.outcomeUnknown : CliErrorCode.unavailable,
        check.message,
        hint: unknown.hint,
        details: data,
      );
    }
    return CliCommandResult(data, human: check.message, meta: {'source': 'network'});
  }
}

// Keep portal column names inside this adapter and never serialize a raw row.
Map<String, Object?> _extraRowJson(SelectionExtraRow row, bool isTimetable) => {
    'courseCode': row.course.code,
    'name': row.course.name,
    'classCode': row.classCode,
    'teacher': row.teacher,
    'time': row.time,
    'place': row.place,
    'enrolled': int.tryParse(row.enrolledText ?? ''),
    if (isTimetable) ...{
      'credits': _finiteDoubleOrNull(row.creditsText),
      'available': int.tryParse(row.availableText ?? ''),
      'category': row.category,
      'department': row.department,
      'campus': row.campus,
      'weeks': row.weeks,
      'totalHours': row.totalHours,
    } else ...{
      'limit': int.tryParse(row.limitText ?? ''),
      'reviewStatus': row.reviewStatus,
      'reviewOpinion': row.reviewOpinion,
    },
    'displayValues': {
      if (row.enrolledText case final String value when value.isNotEmpty) 'enrolled': value,
      if (row.creditsText case final String value when value.isNotEmpty) 'credits': value,
      if (row.availableText case final String value when value.isNotEmpty) 'available': value,
      if (row.limitText case final String value when value.isNotEmpty) 'limit': value,
    },
  };

double? _finiteDoubleOrNull(String? text) {
  final value = double.tryParse(text ?? '');
  return value != null && value.isFinite ? value : null;
}

Future<CliCommandResult> _readOptionalCourses(
  CliRunContext context,
  CourseSelectionApplication application,
  SelectionSession session,
  SelectionChannel channel,
) async {
  if (!session.ok) {
    throw CliException(CliErrorCode.unavailable, '未取得有效的选课轮次信息。');
  }
  final studentId = await application.studentId(session);
  if (studentId.isEmpty) {
    throw CliException(
      CliErrorCode.unavailable,
      '未找到本账号的教务学号，请先同步学籍信息。',
      hint: '对同一账号运行 sjxufe student --refresh。',
    );
  }

  final options = session.scopeCodes.isNotEmpty
      ? [
          for (var i = 0; i < session.scopeCodes.length; i++)
            CourseScope(
              code: session.scopeCodes[i],
              name: i < session.scopeNames.length
                  ? session.scopeNames[i]
                  : session.scopeCodes[i],
            ),
        ]
      : await application.scopes(channel);
  final requestedScope = context.options.opt('scope')?.trim();
  final scope = requestedScope ?? (options.isNotEmpty ? options.first.code : 'zxbnj');
  if (requestedScope != null && options.isEmpty) {
    throw CliException(
      CliErrorCode.unavailable,
      '没有取到选课范围选项，不能验证 --scope。',
    );
  }
  if (options.isNotEmpty && !options.any((item) => item.code == scope)) {
    throw CliUsageException('--scope 必须是该选课轮次提供的课程范围代码。');
  }

  const scopesWithoutGradeMajor = {'zxggrx', 'tspyggrx'};
  final hidesGradeMajor = scopesWithoutGradeMajor.contains(scope);
  final isCrossTerm = scope == 'zxknj';
  var department = context.options.optOr('department', '').trim();
  if (!isCrossTerm && department.isNotEmpty) {
    throw CliUsageException('--department 仅适用于 --scope zxknj。');
  }
  if (isCrossTerm && department.isNotEmpty) {
    final departments = await application.departments();
    if (!departments.any((item) => item.code == department)) {
      throw CliUsageException('--department 必须是教务返回的院系代码。');
    }
  }

  var njzy = context.options.optOr('njzy', '').trim();
  if (hidesGradeMajor && njzy.isNotEmpty) {
    throw CliUsageException('该课程范围不使用 --njzy。');
  }
  if (!hidesGradeMajor) {
    final majors = await application.gradeMajors(
      session: session,
      query: GradeMajorQuery(
        channel: channel,
        scope: scope,
        department: department,
      ),
    );
    if (njzy.isEmpty && majors.isNotEmpty) njzy = majors.first.code;
    if (njzy.isNotEmpty && !majors.any((item) => item.code == njzy)) {
      throw CliUsageException('--njzy 必须是当前课程范围/院系对应的年级专业代码。');
    }
  }
  if (isCrossTerm && njzy.isEmpty) {
    throw CliUsageException('跨学期范围 zxknj 需要 --njzy；必要时同时指定 --department。');
  }

  final vacancy = context.options.opt('vacancy');
  final onlyWithVacancy = switch (vacancy?.toLowerCase()) {
    null => true,
    'true' => true,
    'false' => false,
    _ => throw CliUsageException('--vacancy 只接受 true / false。'),
  };
  final keyword = context.options.optOr('keyword', '').trim();
  final result = await application.optionalCourses(
    session: session,
    query: OptionalCourseQuery(
      channel: channel,
      scope: scope,
      keyword: keyword,
      njzy: njzy,
      department: department,
      onlyWithVacancy: onlyWithVacancy,
    ),
  );

  final categoryKey = context.options.optOr('category-key', '').trim();
  final attribute = context.options.optOr('attribute', '').trim();
  final categories = optionalCourseCategoryOptions(result.courses);
  final attributes = optionalCourseAttributeOptions(result.courses);
  if (categoryKey.isNotEmpty && !categories.any((item) => item.key == categoryKey)) {
    throw CliUsageException('--category-key 必须是本次结果中返回的类别键。');
  }
  if (attribute.isNotEmpty && !attributes.contains(attribute)) {
    throw CliUsageException('--attribute 必须是本次结果中返回的课程属性。');
  }
  final filtered = filterOptionalCourses(
    result.courses,
    categoryKey: categoryKey,
    attribute: attribute,
  );
  final report = context.options.boolOf('with-credit-targets')
      ? await context.kernel.graduationCreditReport(
          account: await context.ensureAccount(), now: context.now,
        )
      : null;
  final credit = report?.selectionCredit;
  final targets = credit?.targets;
  return CliCommandResult(
    {
      'channel': channel == SelectionChannel.plan ? 'plan' : 'cross-grade',
      'term': session.xnxqDesc,
      'scope': scope,
      'department': department,
      'njzy': njzy,
      'keyword': keyword,
      'onlyWithVacancy': onlyWithVacancy,
      'total': result.total,
      'returnedCount': result.courses.length,
      'count': filtered.length,
      'categoryOptions': [
        for (final item in categories) {'key': item.key, 'label': item.label},
      ],
      'attributeOptions': attributes,
      if (credit != null) ...{
        'creditGap': _selectionCreditGapJson(credit.gap),
        'creditTargetsReady': targets != null,
      },
      'courses': [for (final course in filtered) _optionalCourseJson(course, targets)],
    },
    meta: {'source': 'network'},
  );
}

Future<CliCommandResult> _readCourseSections(
  CliRunContext context,
  CourseSelectionApplication application,
  SelectionSession session,
  SelectionChannel channel,
) async {
  if (!session.ok) {
    throw CliException(CliErrorCode.unavailable, '未取得有效的选课轮次信息。');
  }
  final internalCode = context.options.opt('internal-code')?.trim() ?? '';
  if (internalCode.isEmpty) {
    throw CliUsageException('sections 必须指定 --internal-code CODE。');
  }
  final studentId = await application.studentId(session);
  if (studentId.isEmpty) {
    throw CliException(
      CliErrorCode.unavailable,
      '未找到本账号的教务学号，请先同步学籍信息。',
      hint: '对同一账号运行 sjxufe student --refresh。',
    );
  }
  final sections = await application.sections(
    session: session,
    query: CourseSectionQuery(
      channel: channel,
      internalCode: internalCode,
      courseName: context.options.optOr('course-name', ''),
    ),
  );
  return CliCommandResult(
    {
      'count': sections.length,
      'sections': [for (final section in sections) _sectionJson(section)],
    },
    meta: {'source': 'network'},
  );
}

CliCommandResult _selectionResult(SelectionResult result) => CliCommandResult({
  ...result.toJson(),
  'remainingCredits': result.remainingCredits,
}, meta: {'source': 'network'});

Future<CliCommandResult> _readCreditGap(CliRunContext context) async {
  final report = await context.kernel.graduationCreditReport(
    account: await context.ensureAccount(),
    now: context.now,
    cacheOnly: context.offline,
  );
  final gap = report.gap;
  return CliCommandResult(
    _selectionCreditGapJson(gap),
    meta: {'source': context.offline ? 'cache' : 'cache-or-network'},
    human: [
      gap.headlineText,
      if (gap.ready) ...[
        for (final line in gap.lines)
          '${line.label}：${!line.recognized ? '未识别该项口径' : line.satisfied ? '已修满' : line.remainingText}',
        if (gap.pendingCompulsory.isNotEmpty)
          '未修必修课：${gap.pendingCompulsory.map((course) => course.name).join('、')}',
      ],
    ].join('\n'),
  );
}

Map<String, Object?> _selectionCreditGapJson(CreditGap gap) => {
  'ready': gap.ready,
  'headline': gap.headlineText,
  'missing': gap.missing,
  'remaining': gap.ready ? gap.remaining : null,
  'satisfied': gap.ready ? gap.satisfied : null,
  if (gap.ready) ...{
    'lines': [for (final line in gap.lines) {
      'title': line.title, 'label': line.label, 'required': line.required,
      'earned': line.recognized ? line.earned : null,
      'inProgress': line.recognized ? line.inProgress : null,
      'remaining': line.recognized ? line.remaining : null,
      'satisfied': line.recognized ? line.satisfied : null,
      'recognized': line.recognized, 'rule': line.rule,
      'poolCount': line.poolCount, 'poolCredits': line.poolCredits,
    }],
    'pendingCompulsoryCredits': gap.pendingCompulsoryCredits,
    'pendingCompulsory': [for (final course in gap.pendingCompulsory) {
      'code': course.code, 'name': course.name, 'credit': course.credit,
      'inProgress': course.inProgress, 'failed': course.failed,
      'category': course.category, 'score': course.score,
    }],
  },
};

Map<String, Object?> _optionalCourseJson(
  OptionalCourse course,
  CreditTargetResolver? targets,
) {
  final target = targets?.resolve(code: course.courseCode, name: course.name);
  return {
    'courseCode': course.courseCode,
    'internalCode': course.internalCode,
    'name': course.name,
    'credits': course.credits,
    'totalHours': course.totalHours,
    'category': course.category,
    'categoryKey': optionalCourseCategoryKey(course),
    'attribute': course.attribute,
    'selectionMethod': course.selectionMethod,
    'status': course.status,
    if (target != null)
      'creditTarget': {
        'kind': target.kind.name,
        'recognized': target.recognized,
        if (target.recognized) ...{
          'itemTitle': target.itemTitle,
          'itemLabel': target.itemLabel,
          'itemSatisfied': target.itemSatisfied,
          'itemRemaining': target.itemRemaining,
        },
        if (target.reason.isNotEmpty) 'reason': target.reason,
      },
  };
}

Map<String, Object?> _sectionJson(CourseSection section) => {
  'classCode': section.classCode,
  'classGroupCode': section.classGroupCode,
  'className': section.className,
  'teacher': section.teacher,
  'time': section.time,
  'place': section.place,
  'campus': section.campus,
  'enrolled': section.enrolled,
  'limit': section.limit,
  'available': section.available,
  'teachMode': section.teachMode,
};

Map<String, Object?> _sessionJson(SelectionSession session) => {
  'ok': session.ok,
  'channel': session.xktype == SelectionChannel.plan.xktype
      ? 'plan'
      : 'cross-grade',
  'term': {'year': session.xn, 'term': session.xqM, 'label': session.xnxqDesc},
  'round': session.lcmc,
  'window': {
    'start': session.qssj,
    'end': session.jssj,
    'isOpen': session.open,
    'isValidDailyWindow': session.isValidRxksj,
    'dailyStart': session.rxksjqs,
    'dailyEnd': session.rxksjjs,
  },
  'student': {'grade': session.nj, 'majorCode': session.zydm, 'majorName': session.zymc},
  'scopeOptions': [
    for (var i = 0; i < session.scopeCodes.length; i++)
      {
        'code': session.scopeCodes[i],
        'name': i < session.scopeNames.length ? session.scopeNames[i] : '',
      },
  ],
};

Map<String, Object?> _quotaJson(SelectionQuota quota) => {
  'specifiedCredits': quota.specifiedCredits,
  'specifiedCount': quota.specifiedCount,
  'usedCredits': quota.usedCredits,
  'usedCount': quota.usedCount,
  'totalCredits': quota.totalCredits,
  'totalCount': quota.totalCount,
  'feeText': quota.feeText,
};
