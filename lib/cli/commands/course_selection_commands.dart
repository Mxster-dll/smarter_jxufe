import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/selection_result_human.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart'
    show SelectionSessionExpired;
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_confirmation.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_form.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_filters.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart'
    show CourseSection, SelectionReportException;
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_queries.dart';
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
      '  result|all [--with-drop-status]  附带正选窗口和各课程的退选菜单状态，不执行退选\n'
      '  result|all [--with-credit-gap]  附带选课页同源的毕业学分缺口，依据不足时不填数字\n'
      '  credit-gap [--cached] [--human]  查看毕业学分缺口与未修必修课明细，不进入选课轮次\n'
      '  session [--human]  按选课状态卡查看轮次、时段与可选范围\n'
      '  scopes | departments | grade-majors --scope CODE [--department CODE]  用 --human 查看筛选参数\n'
      '  optional [--keyword TEXT] [--vacancy true|false] [--category-key KEY] [--attribute TEXT] [--with-credit-targets]\n'
      '    --department only for zxknj; category-key = kclb2_kclb1 from returned categoryOptions\n'
      '    category-key / attribute filter the fetched list locally\n'
      '    --reconcile-filters 按 GUI 规则清除失效的筛选项，并返回 appliedFilters；默认拒绝无效值。\n'
      '    alreadySelected 与 GUI「已选」同源；仅表示列表状态，不是写入许可。\n'
      '  sections --internal-code CODE [--scope CODE] [--course-name TEXT]\n'
      '    只读教学班、表单必填项与当前轮次状态，不代表教务允许提交。\n'
      '  timetable|expansion [--channel plan|cross-grade]\n'
      '    displayValues 保留 GUI 显示的学分/人数原文，无法转换的数值为 null。\n'
      '    timetable / expansion / cancelled 的 display 与 --human 使用 GUI 同源的行摘要。\n'
      '    expansion 只读审核列表；提交须前往教务系统「申请扩容」页。\n'
      '  submit-preview --internal-code CODE --course-code CODE --course-name NAME --class-code CODE --term LABEL --buy-book true|false\n'
      '  submit 使用同样参数，另须 --round-ref REF --force；从预览结果取得 roundRef\n'
      '    预览不执行教务预检或提交。\n'
      '    [--channel plan|cross-grade] [--scope CODE] [--department CODE] [--njzy CODE]\n'
      '    [--retake true|false] [--recommend-selection true|false] [--allow-time-conflict true|false]\n'
      '  drop-preview --item-code CODE --course-name NAME  仅在正选窗口开放且目标可核对时提供预览，不退选\n'
      '    用 result --with-drop-status 查看当前窗口和逐门退选入口；窗口关闭或无法确认时不可预览。\n'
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
    if (ctx.options.has('reconcile-filters')) {
      if (mode != 'optional') {
        throw CliUsageException('--reconcile-filters 仅适用于 optional。');
      }
      if (!const {'true', 'false'}.contains(ctx.options.flags['reconcile-filters'])) {
        throw CliUsageException('--reconcile-filters 只接受 true / false。');
      }
    }
    if (mode != 'result' && mode != 'all') {
      for (final flag in ['with-drop-status', 'with-credit-gap']) {
        if (ctx.options.has(flag)) {
          throw CliUsageException('--$flag 仅适用于 result 和 all。');
        }
      }
    }
    final withDropStatus = ctx.options.boolOf('with-drop-status');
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
      if (mode == 'departments') {
        final rows = await application.departments();
        return CliCommandResult({
          'count': rows.length,
          'options': [for (final row in rows) _scopeJson(row)],
        }, human: _filterChoices('院(系)/部（仅 --scope zxknj）', 'department', rows),
            meta: {'source': 'network'});
      }
      if (mode == 'cancelled') {
        final courses = await application.cancelledCourses();
        final rows = [
          for (final course in courses)
            (course: course, display: SelectionExtraDisplay.cancelled(course)),
        ];
        return CliCommandResult({
          'count': courses.length,
          if (courses.isEmpty)
            'emptyMessage': SelectionExtraPage.cancelled.emptyMessage,
          'courses': [for (final (:course, :display) in rows) {
            'courseCode': course.courseCode,
            'name': course.name,
            'credits': course.credits,
            'teacher': course.teacher,
            'classCode': course.classCode,
            'reason': course.reason,
            'display': _extraDisplayJson(display),
          }],
        }, human: _extraHuman(
          SelectionExtraPage.cancelled, rows.map((row) => row.display),
        ), meta: {'source': 'network'});
      }
      if (mode == 'result' || mode == 'all') {
        SelectionSession? planSession;
        final SelectionResult result;
        if (mode == 'all') {
          if (withDropStatus) {
            planSession = await application.session(SelectionChannel.plan);
          }
          result = await application.history(planSession: planSession);
        } else {
          result = await application.result();
          if (withDropStatus) {
            planSession = await _readDropWindowSession(application);
          }
        }
        return _selectionResult(
          result, withDropStatus: withDropStatus, session: planSession,
          scope: mode == 'all'
              ? SelectionResultScope.history
              : SelectionResultScope.currentTerm,
          gap: ctx.options.boolOf('with-credit-gap')
              ? await _readOptionalCreditGap(ctx, account)
              : null,
        );
      }

      final session = await application.session(channel);
      if (mode == 'session') {
        return CliCommandResult(
          _sessionJson(session, channel),
          human: session.statusCardLines.join('\n'),
          meta: {'source': 'network'},
        );
      }
      if (mode == 'scopes') {
        final sessionScopes = session.scopeOptions;
        final rows = sessionScopes.isNotEmpty
            ? sessionScopes
            : await application.scopes(channel);
        return CliCommandResult({
          'options': [for (final row in rows) _scopeJson(row)],
          'source': sessionScopes.isNotEmpty ? 'session' : 'dropdown',
        }, human: _filterChoices('课程范围', 'scope', rows), meta: {'source': 'network'});
      }
      if (mode == 'optional') {
        return await _readOptionalCourses(ctx, application, session, channel);
      }
      if (mode == 'sections') {
        return await _readCourseSections(ctx, application, session, channel);
      }
      if (mode == 'timetable' || mode == 'expansion') {
        final isTimetable = mode == 'timetable';
        final page = isTimetable
            ? SelectionExtraPage.timetable
            : SelectionExtraPage.expansion;
        final result = isTimetable
            ? await application.timetable(session: session)
            : await application.expansion(session: session);
        final rows = [for (final row in result.rows) (row: row, display: row.display)];
        return CliCommandResult({
          'channel': channel == SelectionChannel.plan ? 'plan' : 'cross-grade',
          'term': session.xnxqDesc,
          'total': result.total,
          'count': result.rows.length,
          if (result.rows.isEmpty) 'emptyMessage': page.emptyMessage,
          if (!isTimetable) 'application': {
            'channel': 'academic_portal',
            'message': SelectionExtraPage.expansionApplicationMessage,
          },
          'rows': [
            for (final (:row, :display) in rows) _extraRowJson(row, isTimetable, display),
          ],
        }, human: _extraHuman(page, rows.map((row) => row.display)),
            meta: {'source': 'network'});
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
          final display = quota.display;
          return CliCommandResult(
            _quotaJson(quota, display),
            human: display == null
                ? '没有可显示的选课额度摘要。'
                : [
                    [
                      display.selectedCreditsText,
                      ?display.selectedCountText,
                    ].join(' · '),
                    ?display.requiredCreditsText,
                    ?display.feeText,
                  ].join('\n'),
            meta: {'source': 'network'},
          );
        }
        if ((ctx.options.opt('scope')?.trim() ?? '').isEmpty) {
          throw CliUsageException('grade-majors 必须指定 --scope CODE');
        }
        final scope = (await _readCourseScope(ctx, application, session, channel)).code;
        final department = await _readCourseDepartment(ctx, application, scope);
        final rows = selectionScopeUsesGradeMajor(scope)
            ? await application.gradeMajors(
                session: session,
                query: GradeMajorQuery(
                  channel: channel,
                  scope: scope,
                  department: department,
                ),
              )
            : const <CourseScope>[];
        return CliCommandResult({
          'count': rows.length,
          'options': [for (final row in rows) _scopeJson(row)],
        }, human: selectionScopeUsesGradeMajor(scope)
            ? _filterChoices('年级/专业', 'njzy', rows)
            : '该课程范围不使用年级/专业，无需指定 --njzy。',
            meta: {'source': 'network'});
      }
      throw CliUsageException(usage);
    } on SelectionQueryUnavailable catch (error) {
      throw CliException(
        CliErrorCode.unavailable,
        error.message,
        hint: error.missingStudentId ? '对同一账号运行 sjxufe student --refresh。' : null,
      );
    } on SelectionSessionExpired {
      throw CliException(CliErrorCode.auth, '教务选课会话已失效，请重新登录。');
    } on SelectionReportException catch (error) {
      throw CliException(CliErrorCode.network, error.message);
    }
  }

  Future<CliCommandResult> _submit(
    CliRunContext ctx,
    SelectionChannel channel, {
    bool preview = false,
  }) async {
    final options = ctx.options;
    String value(String name) => options.opt(name)?.trim() ?? '';
    bool explicitBool(String name, {required bool? fallback}) {
      if (fallback != null && !options.has(name)) return fallback;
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
    final roundRef = value('round-ref');
    if (internalCode.isEmpty || courseCode.isEmpty || name.isEmpty || term.isEmpty ||
        !RegExp(r'^[A-Za-z0-9]+-\d+$').hasMatch(classCode) ||
        (preview ? options.has('force') : !options.boolOf('force')) ||
        (preview ? options.has('round-ref') : !RegExp(r'^[0-9a-f]{64}$').hasMatch(roundRef)) ||
        options.flags.keys.any((key) => !const {
          'internal-code', 'course-code', 'course-name', 'class-code', 'term', 'round-ref',
          'buy-book', 'force', 'channel', 'scope', 'department', 'njzy', 'retake',
          'recommend-selection', 'allow-time-conflict', 'account', 'data-dir',
          'assets-dir', 'timeout', 'json', 'human', 'verbose',
        }.contains(key))) {
      throw CliUsageException(
        preview
            ? '选课预览须明确指定课程、教学班、学期和教材选项，不接受 --force 或 --round-ref。'
            : '选课须明确指定课程、教学班、学期和教材选项，传入预览的 --round-ref，并用 --force 确认。',
        hint: usage,
      );
    }
    final buyBook = explicitBool('buy-book', fallback: selectionFormDefaults.buyBook);
    final retake = explicitBool('retake', fallback: selectionFormDefaults.retake);
    final recommend = explicitBool(
      'recommend-selection', fallback: selectionFormDefaults.recommendSelection,
    );
    final allowConflict = explicitBool(
      'allow-time-conflict', fallback: selectionFormDefaults.allowTimeConflict,
    );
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
        final confirmation = SelectionConfirmation.submit(
          course: course, section: section, buyBook: buyBook,
        );
        return CliCommandResult({
          'term': prepared.termLabel,
          'round': prepared.roundName,
          'roundRef': prepared.roundRef,
          'scope': prepared.scope,
          'course': _optionalCourseJson(course, null),
          'section': _sectionJson(section),
          'confirmation': confirmation.toJson(),
          'options': {
            'buyBook': buyBook,
            'retake': retake,
            'recommendSelection': recommend,
            'allowTimeConflict': allowConflict,
          },
          'writeAttempted': false,
        }, meta: {'source': 'network'},
          human: [
            confirmation.courseLabel,
            '学期：${prepared.termLabel}',
            if (prepared.roundName case final roundName? when roundName.isNotEmpty)
              '选课轮次：$roundName',
            ...confirmation.details,
            '未执行教务预检，未提交。',
            confirmation.acknowledgement,
            '确认轮次引用：${prepared.roundRef}',
          ].join('\n'));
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
        expectedRoundRef: roundRef,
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
    final session = await _readDropWindowSession(application);
    final dropWindow = SelectionDropWindowState.fromSession(session);
    final dropWindowJson = _dropWindowJson(dropWindow, session);
    if (dropWindow != SelectionDropWindowState.open) {
      throw CliException(
        CliErrorCode.unavailable,
        dropWindow.notice!,
        details: {'dropWindow': dropWindowJson, 'writeAttempted': false},
      );
    }
    final preparation = await application.prepareCancel(itemCode: itemCode, courseName: name);
    final course = preparation.course;
    if (!preparation.ok || course == null) {
      throw CliException(
        preparation.readFailed ? CliErrorCode.network : CliErrorCode.unavailable,
        preparation.message,
        details: {'dropWindow': dropWindowJson, 'writeAttempted': false, if (preparation.fresh case final fresh?)
          'verdict': fresh.verdict.name},
      );
    }
    final confirmation = SelectionConfirmation.drop(
      course: course, termLabel: preparation.termLabel,
    );
    return CliCommandResult({
      'termLabel': preparation.termLabel,
      'course': course.toJson(),
      'dropWindow': dropWindowJson,
      'confirmation': confirmation.toJson(),
      'writeAttempted': false,
    }, meta: {'source': 'network'},
      human: [
        confirmation.courseLabel,
        '正选窗口开放，退选入口可用。',
        ...confirmation.details,
        ...confirmation.notices,
        confirmation.acknowledgement,
        '未退选；正式操作仍会重新核对。',
      ].join('\n'));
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
Map<String, Object?> _extraRowJson(
  SelectionExtraRow row, bool isTimetable, SelectionExtraDisplay display,
) => {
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
    'display': _extraDisplayJson(display),
  };

Map<String, Object?> _extraDisplayJson(SelectionExtraDisplay display) => {
  'title': display.title,
  'trailing': display.trailing,
  'subtitle': display.subtitle,
  'details': [
    for (final entry in display.details) {'label': entry.label, 'value': entry.value},
  ],
};

String _extraHuman(
  SelectionExtraPage page, Iterable<SelectionExtraDisplay> rows,
) => [
  if (page == SelectionExtraPage.expansion)
    SelectionExtraPage.expansionApplicationMessage,
  if (rows.isEmpty) page.emptyMessage,
  for (final row in rows) ...[
    [row.title, row.trailing].where((text) => text.isNotEmpty).join(' · '),
    if (row.subtitle.isNotEmpty) '  ${row.subtitle}',
    for (final entry in row.details) '  ${entry.label}：${entry.value}',
  ],
].join('\n');

double? _finiteDoubleOrNull(String? text) {
  final value = double.tryParse(text ?? '');
  return value != null && value.isFinite ? value : null;
}

// 年级专业代码常含管道符，例如 2025|DEMO，展示参数时保留为一个值。
String _filterArg(String value) => RegExp(r'^[a-zA-Z0-9_.\u4e00-\u9fff-]+$').hasMatch(value)
    ? value
    : "'${value.replaceAll("'", "''")}'";

String _filterChoices(String title, String flag, List<CourseScope> rows) => [
  '$title（${rows.length}）',
  if (rows.isEmpty) '（无可选项）',
  for (final row in rows) '${row.name} · --$flag ${_filterArg(row.code)}',
].join('\n');

Future<({String code, bool fallback})> _readCourseScope(
  CliRunContext context,
  CourseSelectionApplication application,
  SelectionSession session,
  SelectionChannel channel,
) async {
  final requested = context.options.opt('scope')?.trim();
  if (requested == '') {
    throw CliUsageException('--scope 必须是该选课轮次提供的课程范围代码。');
  }
  var options = session.scopeOptions;
  if (options.isEmpty) {
    try {
      options = await application.scopes(channel);
    } on SelectionSessionExpired {
      rethrow;
    } on Exception {
      // 与 GUI 一样，备用下拉不可用时仍可查询默认范围。
      if (requested != null) rethrow;
    }
  }
  if (requested == null) {
    return (
      code: options.isEmpty ? kSelectionDefaultScope : options.first.code,
      fallback: options.isEmpty,
    );
  }
  if (options.isEmpty) {
    throw CliException(
      CliErrorCode.unavailable,
      '没有取到选课范围选项，不能验证 --scope。',
    );
  }
  if (!options.any((item) => item.code == requested)) {
    throw CliUsageException('--scope 必须是该选课轮次提供的课程范围代码。');
  }
  return (code: requested, fallback: false);
}

Future<String> _readCourseDepartment(
  CliRunContext context,
  CourseSelectionApplication application,
  String scope,
) async {
  final department = context.options.optOr('department', '').trim();
  if (department.isEmpty) return department;
  if (scope != kSelectionScopeCrossTerm) {
    throw CliUsageException('--department 仅适用于 --scope zxknj。');
  }
  final departments = await application.departments();
  if (!departments.any((item) => item.code == department)) {
    throw CliUsageException('--department 必须是教务返回的院系代码。');
  }
  return department;
}

void _requireAvailableRound(SelectionSession session) {
  final notice = session.availabilityNotice;
  if (notice == null) return;
  throw CliException(
    CliErrorCode.unavailable,
    notice.message,
    details: {'availabilityNotice': _availabilityNoticeJson(notice)},
  );
}

Future<CliCommandResult> _readOptionalCourses(
  CliRunContext context,
  CourseSelectionApplication application,
  SelectionSession session,
  SelectionChannel channel,
) async {
  _requireAvailableRound(session);
  final studentId = await application.studentId(session);
  if (studentId.isEmpty) {
    throw CliException(
      CliErrorCode.unavailable,
      '未找到本账号的教务学号，请先同步学籍信息。',
      hint: '对同一账号运行 sjxufe student --refresh。',
    );
  }

  final resolvedScope = await _readCourseScope(context, application, session, channel);
  final scope = resolvedScope.code;
  final usesGradeMajor = selectionScopeUsesGradeMajor(scope);
  final department = await _readCourseDepartment(context, application, scope);

  var njzy = context.options.optOr('njzy', '').trim();
  if (!usesGradeMajor && njzy.isNotEmpty) {
    throw CliUsageException('该课程范围不使用 --njzy。');
  }
  if (usesGradeMajor) {
    var majors = const <CourseScope>[];
    try {
      majors = await application.gradeMajors(
        session: session,
        query: GradeMajorQuery(
          channel: channel,
          scope: scope,
          department: department,
        ),
      );
    } on SelectionSessionExpired {
      rethrow;
    } on Exception {
      if (njzy.isNotEmpty || selectionSearchNeedsGradeMajor(scope, njzy)) {
        rethrow;
      }
    }
    if (njzy.isNotEmpty && !majors.any((item) => item.code == njzy)) {
      throw CliUsageException('--njzy 必须是当前课程范围/院系对应的年级专业代码。');
    }
    njzy = selectionGradeMajorForQuery(
      scope: scope, selected: njzy, options: majors,
    );
  }
  if (selectionSearchNeedsGradeMajor(scope, njzy)) {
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
  final reconcile = context.options.boolOf('reconcile-filters');
  final categories = optionalCourseCategoryOptions(result.courses);
  final attributes = optionalCourseAttributeOptions(result.courses);
  if (!reconcile) {
    if (categoryKey.isNotEmpty && !categories.any((item) => item.key == categoryKey)) {
      throw CliUsageException('--category-key 必须是本次结果中返回的类别键。');
    }
    if (attribute.isNotEmpty && !attributes.contains(attribute)) {
      throw CliUsageException('--attribute 必须是本次结果中返回的课程属性。');
    }
  }
  final filters = reconcile
      ? reconcileOptionalCourseFilters(
          result.courses, categoryKey: categoryKey, attribute: attribute,
        )
      : (categoryKey: categoryKey, attribute: attribute);
  final filtered = filterOptionalCourses(
    result.courses,
    categoryKey: filters.categoryKey,
    attribute: filters.attribute,
  );
  final display = optionalCourseListDisplay(
    returned: result.courses,
    filtered: filtered,
    total: result.total,
    windowOpen: session.open,
    onlyWithVacancy: onlyWithVacancy,
  );
  final empty = display.empty;
  final emptyAction = empty?.suggestedAction;
  final emptyActionHelp = switch (emptyAction) {
    OptionalCourseSearchAction.clearCategoryAttribute => '移除 --category-key 和 --attribute 后重试',
    OptionalCourseSearchAction.includeFullCourses => '使用 --vacancy false 重试',
    null => null,
  };
  final report = context.options.boolOf('with-credit-targets')
      ? await context.kernel.graduationCreditReport(
          account: await context.ensureAccount(), now: context.now,
        )
      : null;
  final credit = report?.selectionCredit;
  final targets = credit?.targets;
  final channelName = channel == SelectionChannel.plan ? 'plan' : 'cross-grade';
  List<String>? sectionsArgv(OptionalCourse course) {
    if (course.alreadySelected || course.internalCode.trim().isEmpty) return null;
    // A default used without a scope list cannot be validated as an explicit
    // --scope on the next read. Let sections use the same defaulting rule.
    List<String> option(String flag, String value) =>
        value.startsWith('-') ? ['$flag=$value'] : [flag, value];
    return [
      'course-selection', 'sections', '--channel', channelName,
      if (!resolvedScope.fallback) ...option('--scope', scope),
      ...option('--internal-code', course.internalCode),
      if (course.name.isNotEmpty) ...option('--course-name', course.name),
    ];
  }
  final rows = [
    for (final course in filtered)
      (course, course.display, targets?.resolve(code: course.courseCode, name: course.name)),
  ];
  return CliCommandResult(
    {
      'channel': channelName,
      'term': session.xnxqDesc,
      'scope': scope,
      'department': department,
      'njzy': njzy,
      'keyword': keyword,
      'onlyWithVacancy': onlyWithVacancy,
      'windowOpen': session.open,
      'listTitle': display.title,
      'emptyState': empty == null ? null : {
        'reason': empty.reason.wire,
        'suggestedAction': emptyAction?.wire,
        'message': empty.reason.message,
        'actionLabel': emptyAction?.label,
      },
      'total': result.total,
      'returnedCount': result.courses.length,
      'count': filtered.length,
      'categoryOptions': [
        for (final item in categories) {'key': item.key, 'label': item.label},
      ],
      'attributeOptions': attributes,
      if (reconcile) 'appliedFilters': {
        'categoryKey': filters.categoryKey.isEmpty ? null : filters.categoryKey,
        'attribute': filters.attribute.isEmpty ? null : filters.attribute,
      },
      if (credit != null) ...{
        'creditGap': _selectionCreditGapJson(credit.gap),
        'creditTargetsReady': targets != null,
      },
      'courses': [
        for (final (course, display, target) in rows)
          {
            ..._optionalCourseJson(course, target),
            'sectionsArgv': sectionsArgv(course),
            'display': {
              'title': display.title,
              'subtitle': display.subtitle,
              'trailingLabel': display.trailingLabel,
            },
          },
      ],
    },
    human: [
      ?display.title,
      if (empty != null) empty.reason.message,
      if (emptyAction != null) '${emptyAction.label}：$emptyActionHelp',
      [
        '检索条件：--channel $channelName',
        resolvedScope.fallback ? '（默认范围 $scope）' : '--scope ${_filterArg(scope)}',
        if (department.isNotEmpty) '--department ${_filterArg(department)}',
        if (njzy.isNotEmpty) '--njzy ${_filterArg(njzy)}',
        if (keyword.isNotEmpty) '--keyword ${_filterArg(keyword)}',
        onlyWithVacancy ? '（限未选满的课程）' : '（含已选满的课程）',
        if (filters.categoryKey.isNotEmpty) '--category-key ${_filterArg(filters.categoryKey)}',
        if (filters.attribute.isNotEmpty) '--attribute ${_filterArg(filters.attribute)}',
      ].join(' '),
      if (categories.isNotEmpty) ...[
        '课程类别：',
        for (final item in categories) '  ${item.label} · --category-key ${_filterArg(item.key)}',
      ],
      if (attributes.isNotEmpty)
        '课程属性：${attributes.map((item) => '--attribute ${_filterArg(item)}').join(' / ')}',
      if (credit != null) '毕业学分缺口：${credit.gap.headlineText}',
      for (final (course, display, target) in rows) ...[
        '${display.title} · ${display.trailingLabel}',
        if (display.subtitle.isNotEmpty) '  ${display.subtitle}',
        if (sectionsArgv(course) case final argv?)
          '  查询教学班：sjxufe ${argv.map(_filterArg).join(' ')}',
        if (target != null) '  ${selectionCourseCreditTagText(target)}',
      ],
    ].join('\n'),
    meta: {'source': 'network'},
  );
}

Future<CliCommandResult> _readCourseSections(
  CliRunContext context,
  CourseSelectionApplication application,
  SelectionSession session,
  SelectionChannel channel,
) async {
  _requireAvailableRound(session);
  final internalCode = context.options.opt('internal-code')?.trim() ?? '';
  if (internalCode.isEmpty) {
    throw CliUsageException('sections 必须指定 --internal-code CODE。');
  }
  final scope = (await _readCourseScope(context, application, session, channel)).code;
  final courseName = context.options.optOr('course-name', '');
  final sections = await application.sections(
    session: session,
    query: CourseSectionQuery(
      channel: channel,
      internalCode: internalCode,
      courseName: courseName,
      scope: scope,
    ),
  );
  return CliCommandResult(
    {
      'scope': scope,
      'term': session.xnxqDesc,
      'round': session.lcmc,
      'windowOpen': session.open,
      'form': {
        'status': !session.open ? 'window_closed' :
            sections.isEmpty ? 'no_sections' : 'awaiting_input',
        'submitLabel': SelectionForm.actionLabel(windowOpen: session.open),
        'requiredFields': [
          {'flag': '--class-code', 'label': SelectionForm.classLabel},
          {
            'flag': '--buy-book', 'label': SelectionForm.buyBookLabel,
            'choices': [
              for (final choice in SelectionForm.buyBookChoices.entries)
                {'value': choice.key, 'label': choice.value},
            ],
          },
        ],
        'switches': [
          {'flag': '--retake', 'label': SelectionForm.retakeLabel},
          {'flag': '--recommend-selection', 'label': SelectionForm.recommendSelectionLabel},
          {'flag': '--allow-time-conflict', 'label': SelectionForm.allowTimeConflictLabel},
        ],
      },
      'formDefaults': {
        'buyBook': selectionFormDefaults.buyBook,
        'retake': selectionFormDefaults.retake,
        'recommendSelection': selectionFormDefaults.recommendSelection,
        'allowTimeConflict': selectionFormDefaults.allowTimeConflict,
      },
      'count': sections.length,
      if (sections.isEmpty) 'emptyMessage': CourseSection.emptyMessage,
      'sections': [for (final section in sections) _sectionJson(section)],
    },
    meta: {'source': 'network'},
    human: [
      '查询课程：${courseName.isEmpty ? internalCode : '$courseName（$internalCode）'}',
      if (session.xnxqDesc.isNotEmpty) '学期：${session.xnxqDesc}',
      if (session.lcmc.isNotEmpty) '选课轮次：${session.lcmc}',
      if (!session.open) SelectionForm.windowClosedLabel,
      if (sections.isEmpty) CourseSection.emptyMessage,
      for (final section in sections) ...[
        section.display.title,
        if (section.display.details.isNotEmpty) '  ${section.display.details}',
        if (section.classCode.isNotEmpty) '  --class-code ${_filterArg(section.classCode)}',
      ],
      if (session.open && sections.isNotEmpty) ...[
        '${SelectionForm.classLabel}（必填）：从上述教学班选择',
        '${SelectionForm.buyBookLabel}（必填）：${SelectionForm.buyBookChoices.values.join(' / ')}',
        '可选：${SelectionForm.retakeLabel} / ${SelectionForm.recommendSelectionLabel} / ${SelectionForm.allowTimeConflictLabel}',
        '选定后可运行 course-selection submit-preview 核对；本查询不执行教务预检或提交。',
      ],
    ].join('\n'),
  );
}

Future<SelectionSession?> _readDropWindowSession(
  CourseSelectionApplication application,
) async {
  try {
    return await application.session(SelectionChannel.plan);
  } on Exception {
    // 读取失败时只能判定窗口未知。
    return null;
  }
}

Map<String, Object?> _dropWindowJson(
  SelectionDropWindowState state,
  SelectionSession? session,
) => {
  'state': state.name,
  'notice': state.notice,
  'label': session?.windowLabel ?? '',
};

CliCommandResult _selectionResult(
  SelectionResult result, {
  SelectionResultScope scope = SelectionResultScope.currentTerm,
  required bool withDropStatus,
  required SelectionSession? session,
  CreditGap? gap,
}) {
  final dropWindow = SelectionDropWindowState.fromSession(session);
  return CliCommandResult({
    ...result.toJson(),
    'remainingCredits': result.remainingCredits,
    if (gap != null) 'creditGap': _selectionCreditGapJson(gap),
    if (result.courses.isEmpty) 'emptyMessage': scope.emptyMessage,
    'display': {
      'scopeLabel': scope.label,
      'coursesTitle': result.courses.isEmpty ? null : result.coursesTitle,
      'metrics': [
        for (final metric in result.displayMetrics)
          {'label': metric.label, 'value': metric.value},
      ],
      'categoryLabels': result.displayCategoryLabels,
    },
    if (withDropStatus)
      'dropWindow': _dropWindowJson(dropWindow, session),
    'courses': [
      for (final course in result.courses) {
        ...course.toJson(),
        'display': {
          'subtitle': course.displaySubtitle,
          'classLabel': course.displayClassLabel,
        },
        if (withDropStatus) 'showsDropMenu': dropWindow.showsDropMenu(course),
      },
    ],
  },
    human: [
      if (gap != null) gap.headlineText,
      selectionResultHuman(
        result,
        dropWindow: withDropStatus ? dropWindow : null,
        scope: scope,
      ),
    ].join('\n'),
    meta: {'source': 'network'},
  );
}

Future<CreditGap> _readOptionalCreditGap(CliRunContext context, String account) async {
  try {
    return await _loadCreditGap(context, account);
  } on Exception {
    // 缺口卡没有取到，不影响已取得的选课结果。
    return CreditGap.empty;
  }
}

Future<CreditGap> _loadCreditGap(CliRunContext context, String account) async {
  final report = await context.kernel.graduationCreditReport(
    account: account,
    now: context.now,
    cacheOnly: context.offline,
  );
  return report.gap;
}

Future<CliCommandResult> _readCreditGap(CliRunContext context) async {
  final gap = await _loadCreditGap(context, await context.ensureAccount());
  // This is the local receipt time, including for reports loaded from cache.
  final receivedAt = DateTime.now();
  return CliCommandResult(
    {
      ..._selectionCreditGapJson(gap),
      'reportReceivedAt': receivedAt.toUtc().toIso8601String(),
    },
    meta: {'source': context.offline ? 'cache' : 'cache-or-network'},
    human: [
      gap.headlineText,
      '本次报告接收时间：${receivedAt.toLocal().toIso8601String()}',
      if (gap.ready) ...[
        for (final line in gap.lines)
          '${line.label}：${line.detailText} · ${line.detailStatusText}',
        if (gap.pendingCompulsory.isNotEmpty) ...[
          '还没修的必修课（${gap.pendingCompulsory.length} 门 · '
              '${creditTextOf(gap.pendingCompulsoryCredits)} 学分）',
          for (final course in gap.pendingCompulsory)
            [
              course.name,
              selectionPendingCompulsoryDetailText(course),
              '${creditTextOf(course.credit)} 学分',
            ].where((part) => part.isNotEmpty).join(' · '),
        ],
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
      'detailText': line.detailText,
      'detailStatusText': line.detailStatusText,
    }],
    'pendingCompulsoryCredits': gap.pendingCompulsoryCredits,
    'pendingCompulsory': [for (final course in gap.pendingCompulsory) {
      'code': course.code, 'name': course.name, 'credit': course.credit,
      'inProgress': course.inProgress, 'failed': course.failed,
      'category': course.category, 'score': course.score,
      'detailText': selectionPendingCompulsoryDetailText(course),
    }],
  },
};

Map<String, Object?> _optionalCourseJson(
  OptionalCourse course,
  CreditCourseTarget? target,
) {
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
    'alreadySelected': course.alreadySelected,
    if (target != null)
      'creditTarget': {
        'kind': target.kind.name,
        'recognized': target.recognized,
        'displayText': selectionCourseCreditTagText(target),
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

Map<String, Object?> _sectionJson(CourseSection section) {
  final display = section.display;
  return {
    'classCode': section.classCode,
    'classGroupCode': section.classGroupCode,
    'className': section.className,
    'teacher': section.teacher,
    'time': section.time,
    'place': section.place,
    'timePlace': section.timePlace,
    'campus': section.campus,
    'enrolled': section.enrolled,
    'limit': section.limit,
    'available': section.available,
    'teachMode': section.teachMode,
    'display': {'title': display.title, 'details': display.details},
  };
}

Map<String, Object?> _scopeJson(CourseScope scope) => {
  'code': scope.code,
  'name': scope.name,
};

Map<String, String> _availabilityNoticeJson(SelectionAvailabilityNotice notice) =>
    {'code': notice.code, 'message': notice.message};

Map<String, Object?> _sessionJson(
  SelectionSession session,
  SelectionChannel channel,
) {
  final notice = session.availabilityNotice;
  return {
    'ok': session.ok,
    if (notice != null) ...{
      'unavailableReason': SelectionAvailabilityNotice.unavailable.code,
      'availabilityNotice': _availabilityNoticeJson(notice),
    },
    'channel': channel == SelectionChannel.plan ? 'plan' : 'cross-grade',
    'term': {'year': session.xn, 'term': session.xqM, 'label': session.xnxqDesc},
    'round': session.lcmc,
    'window': {
      'start': session.qssj,
      'end': session.jssj,
      'label': session.windowLabel,
      'isOpen': session.open,
      'isValidDailyWindow': session.isValidRxksj,
      'dailyStart': session.rxksjqs,
      'dailyEnd': session.rxksjjs,
      'dailyLabel': session.dailyLabel,
    },
    'student': {
      'grade': session.nj,
      'majorCode': session.zydm,
      'majorName': session.zymc,
    },
    'scopeLabel': session.kcfwmc,
    'scopeOptions': [for (final scope in session.scopeOptions) _scopeJson(scope)],
  };
}

Map<String, Object?> _quotaJson(
  SelectionQuota quota,
  SelectionQuotaDisplay? display,
) {
  final summary = quota.creditSummary;
  return {
    'specifiedCredits': quota.specifiedCredits,
    'specifiedCount': quota.specifiedCount,
    'usedCredits': quota.usedCredits,
    'usedCount': quota.usedCount,
    'totalCredits': quota.totalCredits,
    'totalCount': quota.totalCount,
    'feeText': quota.feeText,
    'creditSummary': summary == null ? null : {
      'selectedCredits': summary.selectedCredits,
      'requiredCredits': summary.requiredCredits,
      'progress': summary.progress,
    },
    'display': display == null
        ? null
        : {
            'selectedCreditsText': display.selectedCreditsText,
            'selectedCountText': display.selectedCountText,
            'requiredCreditsText': display.requiredCreditsText,
            'feeText': display.feeText,
          },
  };
}
