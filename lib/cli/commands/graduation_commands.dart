import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_gap.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

class GraduationCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => const CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_graduation_credits',
      description: '读取本人已修进度、差额与未归类课程；missing 列出缺项，requirementsStatus 区分要求表未返回、读取失败与离线快照状态。',
      parameters: {
        'type': 'object',
        'properties': {
          'item': {'type': 'string', 'description': '只列分项标题包含关键词的选修要求，保留整体进度'},
        },
      },
    ),
    invocation: _aiInvocation,
    projectResult: _projectAi,
  );

  static CliAiToolInvocation _aiInvocation(Map<String, dynamic> args) {
    final item = args['item'];
    if (item != null && item is! String) throw CliUsageException('item 必须是字符串。');
    return emptyCliAiToolInvocation(args);
  }

  static AiToolResult? _projectAi(CliCommandResult result, Map<String, dynamic> args, DateTime _) {
    final item = (args['item'] as String?)?.trim();
    if (item == null || item.isEmpty) return null;
    final data = result.data;
    final electives = (data['electives'] as List).cast<Map>();
    final wanted = electives.where((e) => (e['title'] as String).contains(item)).toList();
    final compulsory = cliAiScalarFields(data['compulsory'],
        ['available', 'earned', 'required', 'remaining', 'satisfied', 'doneCount', 'totalCount']);
    if (electives.isEmpty && compulsory['available'] != true) {
      final notice = cliAiScalarFields(data['requirementsNotice'], ['message']);
      return AiToolResult.fail(notice['message'] as String? ?? '教务没有返回毕业学分构成表。');
    }
    final unmatched = data['unmatched'] as List;
    return cliAiJsonResult({
      for (final key in ['ready', 'requirementsStatus', 'requirementsNotice', 'missing',
        'remaining', 'satisfied', 'earnedTotal', 'electiveCounted', 'electiveRequired',
        'electiveRemaining', 'electiveSummary', 'unmatchedCredits'])
        key: data[key],
      'compulsory': compulsory,
      'item': item,
      if (electives.isNotEmpty && wanted.isEmpty) 'message': '没有分项名含「$item」的学分要求行。',
      'electives': [for (final row in wanted)
        cliAiScalarFields(row, ['title', 'required', 'earned', 'remaining', 'satisfied', 'rule', 'recognized'])],
      'unmatchedCount': unmatched.length,
      'unmatched': [for (final row in unmatched.take(10)) cliAiScalarFields(row, ['name', 'reason'])],
    });
  }

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'graduation';

  @override
  String get summary => '毕业学分进度、差额和逐门课程（与毕业页同口径）';

  @override
  String get usage =>
      'sjxufe graduation [--cached]\n'
      '  --cached  仅使用本地数据（含同账号上次成功获取的教务要求表）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final report = await ctx.kernel.graduationCreditReport(
      account: await ctx.ensureAccount(), now: ctx.now, cacheOnly: ctx.offline,
    );
    final progress = report.progress;
    final gap = report.gap;
    final requirementsStatus = report.requirementsStatus;
    final requirementsNotice = requirementsStatus.notice;
    final failedCourses = progress.failedCourses;
    final failedWarning = graduationFailedWarning(failedCourses);
    final compulsory = progress.compulsory;
    final pending = compulsory.pendingCourses;
    final pendingCredits = compulsory.pendingCredits;
    final practice = progress.practice;
    return CliCommandResult(
      {
        'ready': gap.ready,
        'requirementsStatus': requirementsStatus.code,
        'requirementsNotice': requirementsNotice?.toJson(),
        'missing': [
          if (!gap.curriculumReady) 'curriculum',
          if (!gap.requirementsReady) 'requirements',
          if (!gap.practiceReady) 'practice',
        ],
        'remaining': gap.ready ? gap.remaining : null,
        'satisfied': gap.ready ? gap.satisfied : null,
        'gapSummary': {
          'text': gap.totalText,
          'missingReasons': gap.missing,
        },
        'earnedTotal': progress.earnedTotal,
        'inProgressTotal': progress.inProgressTotal,
        'electiveCounted': gap.requirementsReady ? progress.electiveCounted : null,
        'electiveRequired': gap.requirementsReady ? progress.electiveRequired : null,
        'electiveRemaining': gap.requirementsReady ? progress.electiveRemaining : null,
        'electiveSummary': gap.requirementsReady ? {
          'totalCount': progress.electives.length,
          'doneCount': progress.satisfiedElectives.length,
          'satisfied': progress.electivesSatisfied,
          'ratio': progress.electiveRatio,
          'inProgressRatio': progress.electiveInProgressRatio,
          'inProgress': progress.electiveInProgress,
        } : null,
        'unmatchedCredits': progress.unmatchedCredits,
        'notCountedCredits': progress.notCountedCredits,
        'hasFailed': failedCourses.isNotEmpty,
        'failedCredits': failedWarning?.credits ?? 0.0,
        'failedWarning': failedWarning != null ? {
          'title': failedWarning.title,
          'message': failedWarning.message,
        } : null,
        'failedCourses': failedCourses.map(_taken).toList(),
        'curriculumLabel': progress.curriculumLabel,
        'catalogSheets': progress.catalogScope?.sheetTitles ?? const <String>[],
        'compulsory': {
          'available': compulsory.available,
          'required': compulsory.available ? compulsory.required : null,
          'earned': compulsory.available ? compulsory.earned : null,
          'inProgress': compulsory.available ? compulsory.inProgress : null,
          'doneCount': compulsory.available ? compulsory.doneCount : null,
          'totalCount': compulsory.available ? compulsory.totalCount : null,
          'remaining': compulsory.available ? compulsory.remaining : null,
          'satisfied': compulsory.available ? compulsory.satisfied : null,
          'ratio': compulsory.available ? compulsory.ratio : null,
          'inProgressRatio': compulsory.available ? compulsory.inProgressRatio : null,
          'courses': compulsory.courses.map(_compulsoryCourse).toList(),
          'pending': compulsory.available ? {
            'count': pending.length,
            'credits': pendingCredits,
            'message': pending.isEmpty ? null : creditGapText(pendingCredits),
            'courses': [for (final course in pending) {
              ..._compulsoryCourse(course), 'statusText': course.statusText,
            }],
          } : null,
        },
        'practice': {
          'available': practice.available,
          'label': practice.label,
          'required': practice.available ? practice.required : null,
          'earned': practice.available ? practice.earned : null,
          'inProgress': practice.available ? practice.inProgress : null,
          'doneCount': practice.available ? practice.doneCount : null,
          'totalCount': practice.available ? practice.totalCount : null,
          'remaining': practice.available ? practice.remaining : null,
          'satisfied': practice.available ? practice.satisfied : null,
          'ratio': practice.available ? practice.ratio : null,
          'inProgressRatio': practice.available ? practice.inProgressRatio : null,
          'stages': [for (final s in practice.stages) {
            'code': s.code, 'name': s.name, 'credit': s.credit,
            'earned': s.earned, 'inProgress': s.inProgress, 'attempted': s.attempted,
            'done': s.done, 'failed': s.failed, 'category': s.category, 'semester': s.semester,
          }],
        },
        'electives': [for (final e in progress.electives) {
          'title': e.title, 'label': e.label, 'required': e.required,
          'earned': e.recognized ? e.earned : null,
          'counted': e.recognized ? e.counted : null,
          'overflow': e.recognized ? e.overflow : null,
          'satisfied': e.recognized ? e.satisfied : null,
          'ratio': e.recognized ? e.ratio : null,
          'inProgressRatio': e.recognized ? e.inProgressRatio : null,
          'remaining': e.recognized ? e.remaining : null,
          'inProgress': e.recognized ? e.inProgress : null,
          'recognized': e.recognized, 'rule': e.rule,
          'poolCount': e.poolCount, 'poolCredits': e.poolCredits,
          'courses': e.courses.map(_taken).toList(),
          'inProgressCourses': e.inProgressCourses.map(_taken).toList(),
        }],
        'unmatched': [for (final u in progress.unmatched) {
          ..._taken(u.course), 'reason': u.reason,
        }],
        'notCounted': progress.notCounted.map(_taken).toList(),
        'notes': progress.notes,
        'displayNotes': progress.displayNotes,
      },
      meta: {'source': ctx.offline ? 'cache' : 'cache-or-network'},
      human: [
        if (failedWarning != null) ...[failedWarning.title, failedWarning.message],
        gap.totalText,
        if (pending.isNotEmpty) ...[
          '待修必修课 ${pending.length} 门 · ${creditGapText(pendingCredits)}',
          for (final course in pending) '  ${course.name} · ${course.statusText}',
        ],
        if (gap.requirementsReady) ...[
          '选修课 已修 ${creditTextOf(progress.electiveCounted)} 学分 · '
              '要求 ${creditTextOf(progress.electiveRequired)} 学分 · '
              '${progress.electives.length} 项 · '
              '${progress.satisfiedElectives.length} 项已满足 · '
              '${progress.electivesSatisfied ? '选修要求已全部满足' : creditGapText(progress.electiveRemaining)}',
          if (progress.electiveInProgress > 0)
            '  另有 ${creditTextOf(progress.electiveInProgress)} 学分已选未考',
        ] else
          '选修课 暂无法统计',
        if (practice.available) ...[
          '实践环节 已修 ${creditTextOf(practice.earned)} 学分 · '
              '要求 ${creditTextOf(practice.required)} 学分 · '
              '${practice.doneCount}/${practice.totalCount} 项已修 · '
              '${practice.satisfied ? '实践环节已全部修完' : creditGapText(practice.remaining)}',
          if (practice.inProgress > 0)
            '  另有 ${creditTextOf(practice.inProgress)} 学分已选未考',
        ] else
          '实践环节表拿不到，暂无法统计',
        if (requirementsNotice != null) ...[
          if (requirementsNotice.title != null) requirementsNotice.title!,
          requirementsNotice.message,
        ],
      ].join('\n'),
    );
  }

  static Map<String, Object?> _compulsoryCourse(CompulsoryCourseState c) => {
    'code': c.code, 'name': c.name, 'credit': c.credit,
    'earned': c.earned, 'inProgress': c.inProgress, 'attempted': c.attempted,
    'done': c.done, 'failed': c.failed, 'score': c.score, 'category': c.category,
    'semester': c.semester,
  };

  static Map<String, Object?> _taken(TakenCourse course) => {
    'code': course.code,
    'name': course.name,
    'credit': course.credit,
    'earned': course.earned,
    'semester': course.semester,
    'score': course.score,
  };
}
