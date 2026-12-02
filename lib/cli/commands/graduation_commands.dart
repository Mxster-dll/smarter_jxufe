import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

class GraduationCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => const CliAiToolDescriptor(
    spec: AiToolSpec(
      name: 'get_graduation_credits',
      description: '读取 GUI 毕业学分页同口径的本人已修进度、差额与未归类课程；缺少资料会明确返回 missing。',
    ),
    invocation: emptyCliAiToolInvocation,
  );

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
    final compulsory = progress.compulsory;
    final practice = progress.practice;
    return CliCommandResult(
      {
        'ready': gap.ready,
        'missing': [
          if (!gap.curriculumReady) 'curriculum',
          if (!gap.requirementsReady) 'requirements',
          if (!gap.practiceReady) 'practice',
        ],
        'remaining': gap.ready ? gap.remaining : null,
        'satisfied': gap.ready ? gap.satisfied : null,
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
        'hasFailed': progress.hasFailed,
        'failedCredits': progress.failedCredits,
        'failedCourses': progress.failedCourses.map(_taken).toList(),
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
          'courses': [for (final c in compulsory.courses) {
            'code': c.code, 'name': c.name, 'credit': c.credit,
            'earned': c.earned, 'inProgress': c.inProgress, 'attempted': c.attempted,
            'done': c.done, 'failed': c.failed, 'score': c.score, 'category': c.category,
            'semester': c.semester,
          }],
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
      },
      meta: {'source': ctx.offline ? 'cache' : 'cache-or-network'},
      human: gap.totalText,
    );
  }

  static Map<String, Object?> _taken(TakenCourse course) => {
    'code': course.code,
    'name': course.name,
    'credit': course.credit,
    'earned': course.earned,
    'semester': course.semester,
    'score': course.score,
  };
}
