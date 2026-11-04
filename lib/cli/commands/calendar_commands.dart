/// 校历命令：`calendar`（学年/学期 + 月历 + 假期）。
///
/// 三件互不相同的东西别混：
/// - **学年/学期口径**：`currentSchoolTerm`（校历区间优先，假期取下一学期）——
///   「现在是哪个学期」的**唯一出处**；
/// - **教学周**：`resolveTeachingWeek`（第 1 周 = 学期起始周）；
/// - **月历本体**：这里 `SchoolCalendar`（教务 `SchoolCalendar.show.jsp` 的
///   周次表，行首即教学周号）。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

/// `sjxufe calendar` —— 当前学期 / 教学周 / 校历月历 / 假期。
class CalendarCommand extends CliCommand {
  @override
  String get name => 'calendar';

  @override
  String get summary => '学年学期、教学周、校历月历与假期安排';

  @override
  String get usage =>
      'sjxufe calendar [--year 2026] [--term 0|1|2] [--no-fetch] [--cached]\n'
      '  --year/--term  指定学期（默认「当下学期」）\n'
      '  --no-fetch     只用内置快照（不联网取教务月历）\n'
      '  --cached       等价 --no-fetch';

  @override
  bool get needsLogin => false;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final terms = wxcalOfflineToDomain();
    final current = currentSchoolTerm(ctx.now, terms: terms);
    final teaching = resolveTeachingWeek(ctx.now, terms: terms);

    final xn = ctx.options.intOpt('year') ?? current.xn;
    final xq = ctx.options.intOpt('term') ?? current.xq;

    // 内置快照里这一学期的官方安排（起止 + 事件）。
    WxSemesterArrangement? arrangement;
    for (final t in terms) {
      if (t.xn == xn && t.xq == xq) {
        arrangement = t;
        break;
      }
    }

    final noFetch = ctx.offline || ctx.options.boolOf('no-fetch');
    SchoolCalendar? calendar;
    Object? fetchError;
    if (!noFetch) {
      try {
        final repo = await ctx.kernel.schoolCalendarRepository();
        calendar = await repo.fetchCalendar(xn: xn, xq: xq);
      } catch (e) {
        // 校历取不到不算失败：内置快照仍然能回答「学期起止 + 假期」。
        fetchError = '$e';
      }
    }

    final data = <String, Object?>{
      'now': ctx.now.toIso8601String(),
      'currentTerm': {
        'xn': current.xn,
        'xq': current.xq,
        'label': schoolTermLabel(current.xn, current.xq),
        'code': schoolTermCode(current.xn, current.xq),
      },
      'teachingWeek': teaching == null
          ? null
          : {
              'week': teaching.week,
              'label': teaching.label,
              'isBeforeTerm': teaching.isBeforeTerm,
              'firstMonday': _date(teaching.firstMonday),
              'weekMonday': _date(teaching.weekMonday),
            },
      'queriedTerm': {
        'xn': xn,
        'xq': xq,
        'label': schoolTermLabel(xn, xq),
        'code': schoolTermCode(xn, xq),
      },
      'arrangement': arrangement == null
          ? null
          : {
              'start': _date(arrangement.start),
              'end': _date(arrangement.end),
              'notes': arrangement.notes,
              'events': [
                for (final e in arrangement.events)
                  {
                    'from': _date(e.from),
                    'to': _date(e.to),
                    'text': e.text,
                    'category': e.category,
                  },
              ],
            },
      'calendar': calendar == null ? null : _calendarJson(calendar),
      if (fetchError != null) 'fetchError': fetchError,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': calendar == null ? 'snapshot' : 'network',
        'months': calendar?.months.length ?? 0,
      },
      human: _human(data),
    );
  }

  static String? _human(Map<String, Object?> data) {
    final lines = <String>[];
    final cur = data['currentTerm'] as Map;
    lines.add('当下学期：${cur['label']}（${cur['code']}）');
    final week = data['teachingWeek'] as Map?;
    if (week != null) {
      lines.add('教学周：${week['label']}（第 1 周周一 ${week['firstMonday']}）');
    }
    final arr = data['arrangement'] as Map?;
    if (arr != null) {
      lines.add('学期起止：${arr['start']} ~ ${arr['end']}');
      final events = arr['events'] as List;
      if (events.isNotEmpty) {
        lines.add('校历事件：');
        for (final e in events.take(20)) {
          final m = e as Map;
          lines.add('  ${m['from']}~${m['to']} ${m['text']}');
        }
      }
    }
    return lines.join('\n');
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// 月历 → JSON。`days` 用**日号数字**（null = 不在本月），`kinds` 用枚举名。
  static Map<String, Object?> _calendarJson(SchoolCalendar c) => {
    'title': c.title,
    'xn': c.xn,
    'xq': c.xq,
    'notes': c.notes,
    'months': [
      for (final m in c.months)
        {
          'year': m.year,
          'month': m.month,
          'weeks': [
            for (final w in m.rows)
              {
                'weekNo': w.weekNo,
                'days': w.days,
                'kinds': [for (final k in w.kinds) k?.name],
              },
          ],
        },
    ],
  };
}
