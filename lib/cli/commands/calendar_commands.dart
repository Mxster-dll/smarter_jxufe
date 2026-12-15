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
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_source.dart';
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
      'sjxufe calendar day YYYY-MM-DD [--year 2026] [--term 0|1|2] [--no-fetch | --cached]\n'
      'sjxufe calendar source [--cached]  查看官方安排的数据源说明（不联网）\n'
      '  --year/--term  指定学段（总览默认当下学期；单日默认按查询日期推定）\n'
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
    if (args.firstOrNull == 'source') {
      if (args.length != 1 || options.has('year') || options.has('term')) {
        throw CliUsageException(usage);
      }
      return;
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
    if (ctx.options.rest.firstOrNull == 'source') return _sourceGuide(ctx);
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

    final grid = noFetch ? null : await ctx.kernel.refreshSchoolCalendarGrid(
      xn: xn,
      xq: xq,
      isActive: () => !ctx.timedOut,
    );
    final calendar = grid?.calendar;
    final cachedAt = grid?.cachedAt;
    final fetchError = grid?.error;

    final Map<String, Object?>? schoolYear;
    final CalendarMarkIndex? marks;
    if (includeSchoolYear && calendar != null) {
      final viewer = await ctx.kernel.calendarViewer();
      if (cachedAt == null) {
        final table = await ctx.kernel.schoolTimeTable(
          xn,
          loadedCalendar: calendar,
        );
        schoolYear = _schoolYearJson(
          table,
          xn,
          arrangement,
          audience: viewer.trainLevel,
        );
      } else {
        schoolYear = null;
      }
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
      'currentTerm': _termJson(current.xn, current.xq),
      'teachingWeek': teaching == null
          ? null
          : {
              'week': teaching.week,
              'label': teaching.label,
              'isBeforeTerm': teaching.isBeforeTerm,
              'firstMonday': _date(teaching.firstMonday),
              'weekMonday': _date(teaching.weekMonday),
            },
      'queriedTerm': _termJson(xn, xq),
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
      'fetchError': ?fetchError,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': switch (grid) {
          (calendar: null, cachedAt: _, error: _) || null => 'snapshot',
          (calendar: _, cachedAt: null, error: _) => 'network',
          _ => 'cache',
        },
        ..._sourceMeta(official.sourceReason),
        ..._gridMeta(grid),
        'months': calendar?.months.length ?? 0,
      },
      human: _human(
        data,
        source: official.sourceReason,
        arrangement: arrangement,
        emptyReason: emptyReason,
        cachedAt: cachedAt,
      ),
    );
  }

  CliCommandResult _sourceGuide(CliRunContext ctx) {
    const guide = wxCalendarSourceGuide;
    const commands = {
      'guide': 'sjxufe settings guid guide',
      'status': 'sjxufe settings guid status',
      'set': 'sjxufe settings guid set --stdin',
      'clear': 'sjxufe settings guid clear --force',
    };
    return CliCommandResult({
      'title': guide.title,
      'description': guide.description,
      'snapshotMonth': guide.snapshotMonth,
      'privacyNotice': guide.privacyNotice,
      'guidCommands': commands,
    }, meta: const {'source': 'built-in', 'account': null}, human: [
      guide.title, guide.description, guide.privacyNotice, ...commands.values,
    ].join('\n'));
  }

  static Map<String, String> _sourceMeta(WxArrangementSourceReason source) => {
    'arrangementSource': source.source,
    'arrangementSourceReason': source.name,
  };

  static Map<String, Object> _termJson(int xn, int xq) => {
    'xn': xn,
    'xq': xq,
    'label': schoolTermLabel(xn, xq),
    'code': schoolTermCode(xn, xq),
  };

  Future<CliCommandResult> _day(CliRunContext ctx, {required bool noFetch}) async {
    final args = ctx.options.rest;
    final raw = args[1];
    final date = DateTime.parse(raw);

    final year = ctx.options.intOpt('year');
    final term = ctx.options.intOpt('term');
    final inferred = currentSchoolTerm(date, terms: AppKernel.offlineSemesterTerms());
    final xn = year ?? inferred.xn;
    final xq = term ?? inferred.xq;
    final official = await ctx.kernel.wxcalArrangements(cachedOnly: noFetch);
    final viewer = await ctx.kernel.calendarViewer();
    final prefs = await ctx.kernel.calendarDisplayPrefs();
    final grid = noFetch ? null : await ctx.kernel.refreshSchoolCalendarGrid(
      xn: xn,
      xq: xq,
      isActive: () => !ctx.timedOut,
    );
    final calendar = grid?.calendar;
    final calendarTitle = calendar?.title;
    final month = calendar?.months.where((month) =>
        month.year == date.year && month.month == date.month).firstOrNull;
    final calendarCoverage = switch ((noFetch, calendar, month)) {
      (true, _, _) => 'not_requested',
      (_, null, _) => 'unavailable',
      (_, _, null) => 'month_missing',
      _ => 'month_available',
    };
    final row = month?.byDay[date.day];
    final mark = CalendarMarkIndex.build(
      terms: official.terms, options: prefs.markOptions(viewer),
    ).markOf(date, calendarKind: row?.kind);
    // Like the GUI month grid, project every day of a fetched month.
    final hasDateEvidence = month != null || mark.events.isNotEmpty ||
        official.terms.any((term) => term.coversDailyEvents(date));
    return CliCommandResult({
      'date': raw,
      'weekday': date.weekday,
      'queriedTerm': _termJson(xn, xq),
      'calendarTitle': calendarTitle,
      'calendarCoverage': calendarCoverage,
      'weekNo': row?.weekNo,
      'dayMark': hasDateEvidence ? _dayMarkJson(mark) : null,
    }, meta: {
      ..._sourceMeta(official.sourceReason),
      ..._gridMeta(grid),
      'source': noFetch ? 'snapshot' : 'mixed',
    }, human: [
      raw,
      calendarTitle ?? schoolTermLabel(xn, xq),
      if (grid?.cachedAt case final cachedAt?) _gridCacheNotice(cachedAt),
      if (!hasDateEvidence) '没有覆盖该日的校历资料' else ...[
        if (mark.hasBadge) '${mark.badge} · ${mark.reason}' else mark.reason,
        if (mark.events.isEmpty) '该日无官方安排',
        for (final event in mark.events) '${event.rangeText} ${event.text}',
      ],
      if (row == null) '未取得该日的教务月历标注',
      if (row?.weekNo case final weekNo?) '教务周次：$weekNo',
      official.sourceReason.message,
    ].join('\n'));
  }

  static Map<String, Object?> _gridMeta(SchoolCalendarGridRefresh? grid) => {
    'calendarSource': switch (grid) {
      null => 'not_requested',
      (calendar: null, cachedAt: _, error: _) => 'unavailable',
      (calendar: _, cachedAt: null, error: _) => 'network',
      _ => 'cache',
    },
    if (grid?.cachedAt case final cachedAt?)
      'calendarFetchedAt': cachedAt.toIso8601String(),
  };

  static String _gridCacheNotice(DateTime savedAt) =>
      '教务月历刷新失败，显示缓存（${savedAt.toLocal().toIso8601String()}）';

  static String _human(
    Map<String, Object?> data, {
    required WxArrangementSourceReason source,
    required WxSemesterArrangement? arrangement,
    required WxArrangementEmptyReason? emptyReason,
    required DateTime? cachedAt,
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
    if (cachedAt != null) lines.add(_gridCacheNotice(cachedAt));
    final year = data['schoolYear'] as Map?;
    if (year != null) {
      lines.add('学年时间：${year['label']}');
      lines.add('  ${year['rangeText']}');
      for (final slot in year['slots'] as List) {
        lines.add('  ${slot['name']}：${slot['rangeText']}');
      }
    }
    lines.add('官方安排来源：${source.description}');
    if (!source.isLive) lines.add(source.message);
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
    SchoolCalendar calendar, {
    CalendarMarkIndex? marks,
  }) {
    final json = encodeSchoolCalendarGrid(calendar);
    if (marks != null) {
      final months = json['months'] as List<Map<String, Object?>>;
      for (final (index, month) in calendar.months.indexed) {
        months[index]['dayMarks'] = _dayMarksJson(month, marks);
      }
    }
    return json;
  }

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
