/// 校历命令：`calendar`（学年/学期 + 月历 + 假期）。
///
/// 三件互不相同的东西别混：
/// - **学年/学期口径**：`currentSchoolTerm`（校历区间优先，假期取下一学期）——
///   「现在是哪个学期」的**唯一出处**；
/// - **教学周**：`resolveTeachingWeek`（第 1 周 = 学期起始周）；
/// - **月历本体**：这里 `SchoolCalendar`（教务 `SchoolCalendar.show.jsp` 的
///   周次表，行首即教学周号）。
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time_timeline.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// `sjxufe calendar` —— 当前学期 / 教学周 / 校历月历 / 假期。
class CalendarCommand extends CliCommand {
  CalendarCommand({this.includeSchoolYear = true, this.dashboardDate});

  /// The overview card only needs the selected term; avoid extra requests there.
  final bool includeSchoolYear;

  /// Match the date of the dashboard's course list without changing the clock.
  final DateTime? dashboardDate;

  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_school_calendar',
      description: '从内置快照读取学年学期、教学周和官方安排。可按月筛选有日期的安排；快照不含教务逐日标注。',
      parameters: {
        'type': 'object',
        'properties': {
          'xn': {'type': 'integer', 'minimum': 2000, 'maximum': 2100},
          'xq': {'type': 'integer', 'minimum': 0, 'maximum': 2},
          'month': {'type': 'integer', 'minimum': 1, 'maximum': 12,
            'description': '只列与该月相交的官方安排（含跨月事件）'},
        },
      },
    ),
    requiresAccount: false,
    cachedByDefault: true,
    invocation: (args) {
      final year = args['xn'];
      final term = args['xq'];
      final month = args['month'];
      if (month != null && (month is! int || month < 1 || month > 12)) {
        throw CliUsageException('month 须为 1 到 12 的整数。');
      }
      if (year != null && year is! int || term != null && term is! int) {
        throw CliUsageException('xn / xq 参数类型应为整数。');
      }
      return (
        positionals: const [],
        flags: {
          'no-fetch': 'true',
          if (year is int) 'year': '$year',
          if (term is int) 'term': '$term',
        },
      );
    },
    projectResult: _aiCalendarProjection,
  );

  static AiToolResult _aiCalendarProjection(CliCommandResult result,
      Map<String, dynamic> args, DateTime _) {
    final month = args['month'] as int?;
    final data = result.data;
    final arrangement = data['arrangement'] as Map?;
    if (month == null) return cliAiJsonResult(data);
    final events = <Map>[];
    var count = 0;
    var remaining = 19000;
    final sourceEvents = arrangement?['events'] as List? ?? const [];
    for (final event in sourceEvents.whereType<Map>()) {
      final start = DateTime.parse(event['from'] as String);
      final end = DateTime.parse(event['to'] as String);
      // 从起始月份往后，第一次遇到目标月份是否仍在事件区间内。
      final year = month < start.month ? start.year + 1 : start.year;
      if (DateTime(year, month).isAfter(end)) continue;
      count++;
      if (remaining < 0) continue;
      remaining -= jsonEncode(event).length + 1;
      if (remaining >= 0) events.add(event);
    }
    return AiToolResult.ok(jsonEncode({
      'currentTerm': data['currentTerm'],
      'teachingWeek': data['teachingWeek'],
      'queriedTerm': data['queriedTerm'],
      'month': month,
      'arrangement': arrangement == null ? null : {
        'start': arrangement['start'], 'end': arrangement['end'],
        'style': arrangement['style'], 'events': events,
      },
      'count': count,
      if (count != events.length) 'truncated': true,
      'coverage': sourceEvents.isEmpty ? 'no_dated_events' : 'snapshot_events',
    }));
  }

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'calendar';

  @override
  String get summary => '学年学期、教学周、校历月历与假期安排';

  @override
  String get usage =>
      'sjxufe calendar [--year 2026] [--term 0|1|2] [--no-fetch] [--cached]\n'
      'sjxufe calendar day YYYY-MM-DD [--no-fetch | --cached]\n'
      '  --year/--term  指定学期（默认「当下学期」）\n'
      '  --no-fetch     只用内置快照（不联网读取教务月历和学年时间线）\n'
      '  --cached       等价 --no-fetch';

  @override
  bool get needsLogin => false;

  @override
  void validateOptions(CliOptions options) => _validateOptions(options);

  void _validateOptions(CliOptions options, {bool inheritedAccount = false}) {
    final args = options.rest;
    final allowed = {
      'year', 'term', 'cached', 'no-refresh', 'no-fetch', 'data-dir',
      'assets-dir', 'timeout', 'json', 'human', 'verbose',
      if (inheritedAccount) 'account',
    };
    if (options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final isDay = args.firstOrNull == 'day';
    if (isDay ? args.length != 2 : args.isNotEmpty) {
      throw CliUsageException(usage);
    }
    if (isDay) {
      if (parseCliCalendarDate(args[1]) == null) {
        throw CliUsageException('日期必须为有效的 YYYY-MM-DD。');
      }
    }
    final year = options.intOpt('year');
    final term = options.intOpt('term');
    if (options.has('year') && (year == null || year < 2000 || year > 2100)) {
      throw CliUsageException('--year 必须是 2000~2100 的学年起始年份。');
    }
    if (options.has('term') && !const {0, 1, 2}.contains(term)) {
      throw CliUsageException('--term 必须是 0（第一学期）、1（第二学期）或 2（第二阶段）。');
    }
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final noFetch = ctx.offline || ctx.options.boolOf('no-fetch');
    // AI 调度会继承当前账号。公共快照不读取账号，直接命令仍先走 validateOptions。
    _validateOptions(ctx.options, inheritedAccount: noFetch && ctx.options.rest.isEmpty);
    if (ctx.options.rest.firstOrNull == 'day') return _day(ctx, noFetch: noFetch);
    // Match the GUI: live arrangements supply events, not the teaching anchor.
    final offlineTerms = AppKernel.offlineSemesterTerms();
    final current = currentSchoolTerm(ctx.now, terms: offlineTerms);
    final date = dashboardDate;
    final selected = date == null ? current : currentSchoolTerm(date, terms: offlineTerms);
    final teaching = resolveTeachingWeek(date ?? ctx.now, terms: offlineTerms, forTerm: selected);

    final xn = ctx.options.intOpt('year') ?? selected.xn;
    final xq = ctx.options.intOpt('term') ?? selected.xq;

    final official = await ctx.kernel.wxcalArrangements(cachedOnly: noFetch);
    final terms = official.terms;
    final arrangement = terms.where((term) => term.matches(xn: xn, xq: xq))
        .firstOrNull;
    final emptyReason = WxArrangementEmptyReason.forTerm(arrangement, xq: xq);

    SchoolCalendar? calendar;
    Object? fetchError;
    if (!noFetch) {
      try {
        final repo = ctx.kernel.schoolCalendarRepository;
        calendar = await repo.fetchCalendar(xn: xn, xq: xq);
      } catch (e) {
        // 校历取不到不算失败：内置快照仍然能回答「学期起止 + 假期」。
        fetchError = '$e';
      }
    }

    final Map<String, Object?>? schoolYear;
    final CalendarMarkIndex? marks;
    if (includeSchoolYear && calendar != null) {
      final viewer = await ctx.kernel.calendarViewer();
      final table = await ctx.kernel.schoolTimeTable(xn, loadedCalendar: calendar);
      schoolYear = _schoolYearJson(table, xn, arrangement, audience: viewer.trainLevel);
      marks = CalendarMarkIndex.build(
        terms: terms,
        options: (await ctx.kernel.calendarDisplayPrefs()).markOptions(viewer),
      );
    } else {
      schoolYear = null;
      marks = null;
    }

    final data = <String, Object?>{
      'now': ctx.now.toIso8601String(),
      if (date != null) 'queryDate': _date(date),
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
              'style': arrangement.style.name,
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
      'arrangementEmptyReason': emptyReason?.name,
      if (calendar != null) 'calendar': _calendarJson(calendar, marks: marks),
      if (includeSchoolYear) 'schoolYear': schoolYear,
      if (fetchError != null) 'fetchError': fetchError,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': calendar == null ? 'snapshot' : 'network',
        'arrangementSource': official.isLive ? 'network' : 'snapshot',
        'months': calendar?.months.length ?? 0,
      },
      human: _human(
        data,
        arrangementIsLive: official.isLive,
        arrangement: arrangement,
        emptyReason: emptyReason,
      ),
    );
  }

  Future<CliCommandResult> _day(CliRunContext ctx, {required bool noFetch}) async {
    final args = ctx.options.rest;
    const allowed = {'cached', 'no-refresh', 'no-fetch', 'data-dir', 'assets-dir',
      'timeout', 'json', 'human', 'verbose'};
    if (args.length != 2 || ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final raw = args[1];
    final date = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)
        ? DateTime.tryParse(raw) : null;
    if (date == null || date.year < 1 || _date(date) != raw) {
      throw CliUsageException('日期必须为有效的 YYYY-MM-DD。');
    }

    final selected = currentSchoolTerm(date, terms: AppKernel.offlineSemesterTerms());
    final official = await ctx.kernel.wxcalArrangements(cachedOnly: noFetch);
    final viewer = await ctx.kernel.calendarViewer();
    final prefs = await ctx.kernel.calendarDisplayPrefs();
    CalendarMonth? month;
    var calendarCoverage = 'not_requested';
    if (!noFetch) {
      ctx.ensureActive();
      try {
        final calendar = await ctx.kernel.fetchSchoolCalendar(
          xn: selected.xn, xq: selected.xq,
        );
        month = calendar.months.where((m) => m.year == date.year &&
            m.month == date.month).firstOrNull;
        calendarCoverage = month == null ? 'month_missing' : 'month_available';
      } catch (_) {
        calendarCoverage = 'unavailable';
      }
    }
    final row = month?.byDay[date.day];
    final mark = CalendarMarkIndex.build(
      terms: official.terms, options: prefs.markOptions(viewer),
    ).markOf(date, calendarKind: row?.kind);
    final hasDateEvidence = mark.events.isNotEmpty || row != null ||
        official.terms.any((term) => term.coversDailyEvents(date));
    return CliCommandResult({
      'date': raw,
      'weekday': date.weekday,
      'calendarCoverage': calendarCoverage,
      'weekNo': row?.weekNo,
      'dayMark': hasDateEvidence ? _dayMarkJson(mark) : null,
    }, meta: {
      'arrangementSource': official.isLive ? 'network' : 'snapshot',
      'source': noFetch ? 'snapshot' : 'mixed',
    }, human: [
      raw,
      if (!hasDateEvidence) '没有覆盖该日的校历资料' else ...[
        if (mark.hasBadge) '${mark.badge} · ${mark.reason}' else mark.reason,
        for (final event in mark.events) '${event.rangeText} ${event.text}',
      ],
      if (row == null) '未取得该日的教务月历标注',
    ].join('\n'));
  }

  static String _human(
    Map<String, Object?> data, {
    required bool arrangementIsLive,
    required WxSemesterArrangement? arrangement,
    required WxArrangementEmptyReason? emptyReason,
  }) {
    final lines = <String>[];
    if (data['queryDate'] != null) {
      final selected = data['queriedTerm'] as Map;
      lines.add('查询日期：${data['queryDate']}');
      lines.add('查询学期：${selected['label']}（${selected['code']}）');
    } else {
      final cur = data['currentTerm'] as Map;
      lines.add('当下学期：${cur['label']}（${cur['code']}）');
    }
    final week = data['teachingWeek'] as Map?;
    if (week != null) {
      lines.add('教学周：${week['label']}（第 1 周周一 ${week['firstMonday']}）');
    }
    final year = data['schoolYear'] as Map?;
    if (year != null) {
      lines.add('学年时间：${year['label']}');
      lines.add('  ${year['rangeText']}');
      for (final slot in year['slots'] as List) {
        lines.add('  ${slot['name']}：${slot['rangeText']}');
      }
    }
    lines.add('官方安排来源：${arrangementIsLive ? '实时' : '内置快照'}');
    if (arrangement != null) {
      lines.add('学期起止：${_date(arrangement.start)} ~ ${_date(arrangement.end)}');
    }
    if (emptyReason != null) {
      lines.add(emptyReason.message);
    } else if (arrangement != null) {
      if (arrangement.style == WxArrangementStyle.paragraph) {
        lines.addAll(['官方安排原文：', ...arrangement.notes]);
      } else if (arrangement.events.isNotEmpty) {
        lines.add('校历事件：');
        for (final event in arrangement.eventsByDate) {
          final category = event.category == null ? '' : '（${event.category}）';
          lines.add('  ${_date(event.from)}~${_date(event.to)} ${event.text}$category');
        }
      }
    }
    return lines.join('\n');
  }

  static String _date(DateTime d) => schoolDayText(d);

  static Map<String, Object?> _schoolYearJson(
    SchoolTimeTable table,
    int xn,
    WxSemesterArrangement? arrangement, {
    required String? audience,
  }) {
    String? dateOrNull(DateTime? date) => date == null ? null : _date(date);
    final year = table.yearOf(xn);
    final axis = schoolTimelineAxis(table, xn);
    final slots = schoolTimelineSlots(table: table, xn: xn, axis: axis);
    return {
      'xn': xn,
      'label': year.label,
      'firstDay': dateOrNull(year.firstDay),
      'lastDay': dateOrNull(year.lastDay),
      'rangeText': year.rangeText,
      'slots': [
        for (final slot in slots)
          {
            'name': slot.name,
            'kind': slot.kind.name,
            'start': dateOrNull(slot.knownStart),
            'end': dateOrNull(slot.knownEnd),
            'certain': slot.certain,
            'rangeText': slot.rangeText,
          },
      ],
      'events': [
        for (final event in schoolTimelineEvents(
          arrangement?.events ?? const [],
          audience: audience,
        ))
          {
            'start': _date(event.date),
            'end': _date(event.end),
            'mid': _date(event.mid),
            'text': event.text,
            'major': event.major,
          },
      ],
    };
  }

  /// 月历 → JSON。`days` 用**日号数字**（null = 不在本月），`kinds` 用枚举名。
  static Map<String, Object?> _calendarJson(
    SchoolCalendar c, {
    CalendarMarkIndex? marks,
  }) => {
    'title': c.title,
    'xn': c.xn,
    'xq': c.xq,
    'notes': c.notes,
    'months': [
      for (final m in c.months)
        {
          'year': m.year,
          'month': m.month,
          if (marks != null) 'dayMarks': _dayMarksJson(m, marks),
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

  static List<Map<String, Object?>> _dayMarksJson(
    CalendarMonth month,
    CalendarMarkIndex marks,
  ) {
    final byDay = month.byDay;
    return [
      for (var day = 1; day <= month.daysInMonth; day++)
        _dayMarkJson(marks.markOf(
          DateTime(month.year, month.month, day),
          calendarKind: byDay[day]?.kind,
        )),
    ];
  }

  static Map<String, Object?> _dayMarkJson(CalendarDayMark mark) => {
    'date': _date(mark.day),
    'kind': mark.kind?.name,
    'badge': mark.badge,
    'label': mark.label,
    'calendarKind': mark.calendarKind?.name,
    'reason': mark.reason,
    'events': [
      for (final event in mark.events)
        {
          'from': _date(event.from),
          'to': _date(event.to),
          'text': event.text,
          'category': event.category,
        },
    ],
  };
}
