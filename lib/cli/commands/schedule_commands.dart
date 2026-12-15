/// 课表类命令：整学期课表、今日课程、上课实况与调课记录维护。
///
/// 口径与 GUI **同源**：
/// - 「当下学期」= `currentSchoolTerm`（校历区间优先，假期取下一学期）；
/// - 「第几教学周」= `resolveTeachingWeek`（锚点 = 学期起始周，见 `teaching_week.dart` 的长注释）；
/// - 课表查询、账号缓存键由内核统一解析；今日课程叠加校历效应与本地调课记录。
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/live_class_watch.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/cached_schedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/effective_mark_display.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/live_session.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_board.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_display_days.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_week_dates.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule_engine.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/term_weeks.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_effect.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 离线学期快照（同步、内置；见 `wxcal_offline_data.dart`）。
List<WxSemesterArrangement> _terms() => AppKernel.offlineSemesterTerms();

/// 解析「本次要查哪个学期」：`--year/--term` 优先，否则按当下学期。
({int xn, int xq}) _resolveTerm(CliRunContext ctx, {DateTime? date}) {
  final year = ctx.options.intOpt('year');
  final term = ctx.options.intOpt('term');
  if (year != null && term != null) return (xn: year, xq: term);
  if (year != null) return (xn: year, xq: term ?? 0);
  if (term != null) {
    final cur = currentSchoolTerm(date ?? ctx.now, terms: _terms());
    return (xn: cur.xn, xq: term);
  }
  return currentSchoolTerm(date ?? ctx.now, terms: _terms());
}

/// 取课表：离线只读缓存；默认刷新，失败降级到本人缓存。
Future<CachedSchedule> _loadSchedule(
  CliRunContext ctx, {
  required ({int xn, int xq}) term,
  required String account,
  bool preferCache = false,
}) async {
  if (ctx.offline) {
    final cached = await ctx.kernel.readAccountScheduleCache(
      account: account,
      term: term,
    );
    if (cached == null || cached.entries.isEmpty) {
      throw CliException(
        CliErrorCode.cacheMiss,
        '本地没有 ${term.xn}-${term.xq} 的课表缓存。',
        hint: '去掉 `--cached` 联网取一次（会写入缓存）。',
      );
    }
    return cached;
  }
  try {
    if (preferCache) {
      final application = await ctx.kernel.scheduleApplication(account: account);
      return await application.cacheFirst(term: term);
    }
    return await ctx.kernel.refreshAccountSchedule(
      account: account,
      term: term,
    );
  } catch (e) {
    throw CliException(
      CliErrorCode.network,
      '取课表失败：$e',
      hint: '教务会话过期时可先 `sjxufe login`；只想看缓存加 `--cached`。',
    );
  }
}

typedef _ScheduleSlot = ({ScheduleDayPlan plan, EffectiveClass course});

Map<String, Object?> _editorFieldsJson(RescheduleEditorFields fields) => {
  'kind': fields.kind.name,
  'scope': fields.scope.name,
  'week': fields.week,
  'courseName': fields.courseName,
  'targetDay': fields.day.name,
  'targetStartPeriod': fields.startPeriod,
  'targetEndPeriod': fields.endPeriod,
  'targetClassroom': fields.classroom,
  'teacher': fields.teacher,
  'note': fields.note,
};

Map<String, Object?> _recordJson(Reschedule record) => {
  ...record.toJson(),
  'summary': record.summary,
  'scopeText': record.scopeText,
  'originText': record.originText,
  'targetText': record.targetText,
};

String _calendarSource(bool isLive) => isLive ? 'live' : 'offline-snapshot';

String _markSuffix(String? mark) => switch (mark) {
  'moved' => '｜调课',
  'extra' => '｜补课',
  'cancelled' => '｜停课',
  'movedAway' => '｜已调走',
  _ => '',
};

/// `sjxufe schedule` —— 与 GUI 同源的周课表与整学期模板。
class ScheduleCommand extends CliCommand {
  @override
  CliAiToolDescriptor? get aiToolDescriptor => CliAiToolDescriptor(
    spec: const AiToolSpec(
      name: 'get_my_schedule',
      description:
          '读取本人课表，默认当前教学周或历史学期模板。周课表包含校历、调课后的实际安排。',
      parameters: {
        'type': 'object',
        'properties': {
          'scope': {'type': 'string', 'enum': ['today', 'week', 'all'],
            'description': '指定一天、本周或整学期。显式 week 优先选周。'},
          'date': {'type': 'string',
            'description': '指定一天，如今天、明天、昨天、YYYY-MM-DD 或 MM-DD。省略 scope 时也可用。'},
          'weekday': {'type': 'integer', 'minimum': 1, 'maximum': 7,
            'description': '只看周一（1）至周日（7）的实际课节，优先于 date。'},
          'course': {'type': 'string', 'description': '按课程名包含匹配'},
          'week': {'type': 'integer', 'minimum': 1},
          'xn': {'type': 'integer', 'minimum': 2000, 'maximum': 2100},
          'xq': {'type': 'integer', 'minimum': 0, 'maximum': 2},
        },
      },
    ),
    resolveInvocation: (ctx, args) async {
      final week = args['week'];
      final year = args['xn'];
      final term = args['xq'];
      final scope = args['scope'];
      final weekday = args['weekday'];
      if (week != null && week is! int ||
          year != null && year is! int ||
          term != null && term is! int) {
        throw CliUsageException('week / xn / xq 参数类型应为整数。');
      }
      if (scope != null && !const {'today', 'week', 'all'}.contains(scope) ||
          weekday != null && (weekday is! int || weekday < 1 || weekday > 7) ||
          args['course'] != null && args['course'] is! String ||
          args['date'] != null && args['date'] is! String) {
        throw CliUsageException('请检查 scope / weekday / course / date。');
      }
      final terms = _terms();
      final current = currentSchoolTerm(ctx.now, terms: terms);
      // 与直接命令一致：只给学年时取该学年第一学期。
      final selected = (xn: year as int? ?? current.xn,
          xq: term as int? ?? (year == null ? current.xq : 0));
      final day = _aiScheduleDay(args, ctx.now, selected);
      var selectedWeek = week as int?;
      if (selectedWeek == null && day != null &&
          (selected == current || args['date'] != null)) {
        final teaching = resolveTeachingWeek(day, terms: terms, forTerm: selected);
        if (teaching == null) {
          throw CliException(CliErrorCode.unavailable, scheduleTermDatesUnavailableText);
        }
        selectedWeek = teaching.week;
      }
      if (selected != current && scope != 'all' &&
          (scope == 'week' || day != null || weekday != null)) {
        selectedWeek ??= 1;
      }
      return (
        positionals: const <String>[],
        flags: {
          if (selectedWeek != null) 'week': '$selectedWeek'
          else if (scope == 'all') 'template': 'true',
          if (year is int) 'year': '$year',
          if (term is int) 'term': '$term',
        },
      );
    },
    projectResult: _aiScheduleProjection,
  );

  static DateTime? _aiScheduleDay(Map<String, dynamic> args, DateTime now,
      ({int xn, int xq}) selected) {
    final scope = args['scope'];
    if (args['weekday'] != null ||
        !(scope == 'today' || scope == null && args['date'] != null)) {
      return null;
    }
    final raw = (args['date'] as String?)?.trim().toLowerCase();
    final offset = switch (raw) {
      null || '' || '今天' || 'today' => 0,
      '明天' || 'tomorrow' => 1,
      '昨天' || 'yesterday' => -1,
      _ => null,
    };
    if (offset != null) return DateTime(now.year, now.month, now.day + offset);
    final parts = scheduleParseDateInput(raw!);
    if (parts == null) throw CliUsageException(scheduleInvalidDateText);
    var year = parts.year ?? now.year;
    if (parts.year == null) {
      final term = _terms().where((t) => t.matches(xn: selected.xn, xq: selected.xq))
          .firstOrNull;
      if (term != null) {
        final start = firstTeachingMondayOf(term.start);
        year = start.year + (parts.month < start.month ? 1 : 0);
      }
    }
    final day = DateTime(year, parts.month, parts.day);
    if (day.month != parts.month) throw CliUsageException(scheduleInvalidDateText);
    return day;
  }

  static AiToolResult? _aiScheduleProjection(CliCommandResult result,
      Map<String, dynamic> args, DateTime now) {
    // 无新筛选时走既有工具返回，保留旧 week / xn / xq 的字段和默认排版。
    if (['scope', 'date', 'weekday', 'course'].every((key) => args[key] == null)) {
      return null;
    }
    final data = result.data;
    final term = data['term'] as Map;
    final day = _aiScheduleDay(args, now, (xn: term['xn'] as int, xq: term['xq'] as int));
    final weekday = args['weekday'] as int? ?? day?.weekday;
    final dayName = weekday == null ? null : DayOfWeek.values[weekday - 1].name;
    final course = (args['course'] as String?)?.trim() ?? '';
    if (args['scope'] == 'week' && data['week'] == null) {
      return const AiToolResult.fail('没有可确认的本周课表。');
    }
    final courses = <Map<String, Object?>>[];
    var count = 0;
    var truncated = false;
    // 留出学期、计数和截断标记的位置，只返回完整的课节 JSON。
    var remaining = 20000 - jsonEncode(term).length - 128;
    for (final row in (data['courses'] as List).whereType<Map>()) {
      if (!(row['courseName'] as String).contains(course)) continue;
      final slots = (row['classTimes'] as List).whereType<Map>()
          .where((slot) => dayName == null || slot['dayOfWeek'] == dayName);
      if (slots.isEmpty) continue;
      count++;
      if (truncated) continue;
      final times = <Map>[];
      final item = {
        for (final key in ['courseCode', 'courseName', 'teacherName', 'classroom'])
          if (row.containsKey(key)) key: row[key],
        'classTimes': times,
      };
      remaining -= jsonEncode(item).length + 1;
      for (final slot in slots) {
        remaining -= jsonEncode(slot).length + 1;
        if (remaining < 0) {
          truncated = true;
          break;
        }
        times.add(slot);
      }
      if (times.isNotEmpty) courses.add(item);
    }
    return AiToolResult.ok(jsonEncode({
      'term': term, 'week': data['week'], 'count': count, 'courses': courses,
      if (truncated) 'truncated': true,
    }));
  }

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'schedule';

  @override
  String get summary => '本人课表（当前教学周、按周数或日期选周、整学期模板）';

  @override
  String get usage =>
      'sjxufe schedule [--year 2026] [--term 0|1] [--week N | --date DATE | --template] [--all] [--with-editor] [--cached]\n'
      '  --year / --term  指定学期（默认「当下学期」，含假期取下一学期）\n'
      '  --week N         指定教学周（不超过学期上界）；默认当前教学周，历史学期或未开学默认模板\n'
      '  --date DATE      在当下学期按日期选周（如 10-02 或 2026-10-02），不自动切换学期\n'
      '  --template       整学期模板（无具体日期，应用长期调课）\n'
      '  --all            连「已调走 / 停课」的占位一并列出\n'
      '  --with-editor    JSON 每个课节附上点选后的调课表单预填\n'
      '  --cached         只读本地课表、作息与调课记录，使用内置校历，不联网';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final requestedWeek = ctx.options.intOpt('week');
    final byDate = ctx.options.has('date');
    final template = ctx.options.boolOf('template');
    if (ctx.options.has('week') &&
        (requestedWeek == null || requestedWeek < 1)) {
      throw CliUsageException('--week 必须为正整数。');
    }
    if (template && requestedWeek != null) {
      throw CliUsageException('--template 不能与 --week 一起使用。');
    }
    if (byDate && (template || requestedWeek != null)) {
      throw CliUsageException('--date 不能与 --week 或 --template 一起使用。');
    }
    final date = byDate
        ? scheduleParseDateInput(ctx.options.optOr('date', ''))
        : null;
    if (byDate && date == null) {
      throw CliException(CliErrorCode.usage, scheduleInvalidDateText,
        details: const {'reason': 'invalid_date'});
    }
    final account = await ctx.ensureAccount();
    final term = _resolveTerm(ctx);
    final terms = _terms();
    final termContext = resolveScheduleTermContext(
      now: ctx.now,
      terms: terms,
      selected: term,
    );
    if (date != null && termContext.firstMonday == null) {
      throw CliException(CliErrorCode.unavailable, scheduleTermDatesUnavailableText,
        details: const {'reason': 'term_dates_unavailable'});
    }
    final schedule = await _loadSchedule(ctx, term: term, account: account);
    SchoolCalendar? schoolCalendar;
    if (!ctx.offline) {
      try {
        schoolCalendar = await ctx.kernel.fetchSchoolCalendar(
          xn: term.xn,
          xq: term.xq,
        );
      } on Exception {
        // 与 GUI 一样，教务周次表不可用时仍然能查询课表。
      }
    }
    final limit = resolveTeachingWeekLimit(
      calendar: schoolCalendar,
      entries: schedule.entries,
    );
    final lastWeek = limit.lastWeek;
    final lastWeekSource = switch (limit.source) {
      TeachingWeekLimitSource.schoolCalendar => 'school-calendar',
      TeachingWeekLimitSource.schedule => 'schedule',
      TeachingWeekLimitSource.fallback => 'fallback',
    };
    if (requestedWeek != null && requestedWeek > lastWeek) {
      throw CliException(
        CliErrorCode.usage,
        '--week 超出该学期可选范围（1–$lastWeek）。',
        hint: ctx.offline ? '去掉 --cached 可尝试获取教务校历周次。' : null,
        details: {'lastWeek': lastWeek, 'lastWeekSource': lastWeekSource},
      );
    }
    int? dateWeek;
    if (date != null) {
      final mondayOf = ScheduleCalendarContext(
        termFirstMonday: termContext.firstMonday,
      ).mondayOfWeek;
      dateWeek = scheduleWeekOfDate(date, lastWeek: lastWeek, mondayOf: mondayOf);
      if (dateWeek == null) {
        final range = scheduleTermRangeText(lastWeek: lastWeek, mondayOf: mondayOf);
        throw CliException(CliErrorCode.usage, scheduleOutsideTermText(range),
          details: {
            'reason': 'outside_term',
            'termRange': range,
            'lastWeek': lastWeek,
            'lastWeekSource': lastWeekSource,
          },
        );
      }
    }
    final week = template ? null : dateWeek ?? requestedWeek ?? termContext.currentWeek;
    final reschedules = await ctx.kernel.reschedulesFor(
      account: account,
      year: '${term.xn}',
      semester: '${term.xq}',
    );
    final displayPrefs = await ctx.kernel.scheduleDisplayPrefs();
    final hidesEmptyWeekend = !displayPrefs.showSaturday || !displayPrefs.showSunday;
    final needsCalendar = termContext.firstMonday != null &&
        (week != null || hidesEmptyWeekend);
    final (periodTable, calendarEffects) = await (
      ctx.kernel.periodTableRepository.getCurrentTable(
        now: ctx.now,
        terms: terms,
        cachedOnly: ctx.offline,
      ),
      needsCalendar
          ? ctx.kernel.calendarEffects(cachedOnly: ctx.offline)
          : Future.value(null),
    ).wait;
    final calendar = ScheduleCalendarContext(
      termFirstMonday: termContext.firstMonday,
      effects: calendarEffects?.index,
      lastWeek: lastWeek,
    );
    final columns = scheduleBoardColumns(
      entries: schedule.entries,
      reschedules: reschedules,
      week: week,
      weekMonday: week == null ? null : calendar.mondayOfWeek(week),
      calendar: calendar,
    );
    // 模板数据不按日期改写，但可见列按 GUI 的实际课次逐周判断。
    final daysWithClass = week == null && calendarEffects != null
        ? scheduleDaysWithClass(
            entries: schedule.entries,
            reschedules: reschedules,
            calendar: calendar,
          )
        : {for (final column in columns) if (column.hasClass) column.dayIndex};
    final visibleDays = scheduleVisibleDays(
      showSaturday: displayPrefs.showSaturday,
      showSunday: displayPrefs.showSunday,
      daysWithClass: daysWithClass,
    );
    final includePlaceholders = ctx.options.boolOf('all');
    final byEntry = {
      for (final entry in schedule.entries) entry: <_ScheduleSlot>[],
    };
    for (final column in columns) {
      for (final courses in column.slots.values) {
        for (final course in courses) {
          if (!includePlaceholders && !course.isLive) continue;
          byEntry.putIfAbsent(course.entry, () => []).add((
            plan: column.plan,
            course: course,
          ));
        }
      }
    }
    byEntry.removeWhere((_, slots) => slots.isEmpty);
    final onceMarks = week == null ? onceMarksBySlot(reschedules) : null;
    final editorWeek = ctx.options.boolOf('with-editor')
        ? week ?? termContext.currentWeek ?? 1
        : null;

    // Match the GUI's term-level empty state even when a week is selected.
    final termNotStarted = termContext.isCurrent && termContext.currentWeek == null;
    final emptyMessage = schedule.entries.isEmpty
        ? (termNotStarted ? '课表还没出来' : '暂无课表数据')
        : null;
    final data = <String, Object?>{
      'term': {
        'xn': term.xn,
        'xq': term.xq,
        'label': schoolTermLabel(term.xn, term.xq),
        'code': schoolTermCode(term.xn, term.xq),
      },
      'week': week,
      'lastWeek': lastWeek,
      'count': byEntry.length,
      if (emptyMessage case final message?) 'emptyMessage': message,
      'periodTable': periodTable.toJson(),
      'display': {
        'visibleDays': [for (final day in visibleDays) DayOfWeek.values[day].name],
        'showGridLines': displayPrefs.showGridLines,
      },
      'days': [for (final column in columns) _dayJson(column.plan)],
      'courses': [
        for (final item in byEntry.entries)
          {
            ...item.key.toJson(),
            'classTimes': [
              for (final slot in item.value) _slotJson(slot, onceMarks, editorWeek),
            ],
          },
      ],
    };

    return CliCommandResult(
      data,
      meta: {
        'source': schedule.fromCache ? 'cache' : 'network',
        'fetchedAt': schedule.fetchedAt?.toIso8601String(),
        'lastWeekSource': lastWeekSource,
        if (week != null && calendarEffects != null)
          'calendar': _calendarSource(calendarEffects.isLive),
        if (schedule.refreshError != null)
          'refreshError': schedule.refreshError,
      },
      human: [
        if (schedule.fromCache)
          '课表来源：${scheduleSourceLabel(fromCache: schedule.fromCache, refreshFailed: !ctx.offline && schedule.refreshError != null)}',
        _human(byEntry, columns, term, week, lastWeek, onceMarks, periodTable),
        if (emptyMessage != null) ...[
          emptyMessage,
          if (termNotStarted) '${term.xn}-${term.xq} 学期课表尚未发布，可稍后重新查询。',
        ],
      ].join('\n'),
    );
  }

  static Map<String, Object?> _dayJson(ScheduleDayPlan plan) {
    final date = plan.date;
    final source = plan.sourceDayIndex;
    return {
      'dayOfWeek': DayOfWeek.values[plan.dayIndex].name,
      'date': date == null ? null : schoolDayText(date),
      'effect': plan.effect.name,
      'effectLabel': plan.effectLabel,
      'sourceHint': plan.sourceHint,
      'sourceWeek': plan.sourceWeek,
      'sourceDayOfWeek': source == null ? null : DayOfWeek.values[source].name,
    };
  }

  static int _onceCount(EffectiveClass course, Map<String, int>? onceMarks) =>
      onceMarks?[classSlotKey(course.courseCode, course.classTime)] ?? 0;

  static Map<String, Object?> _slotJson(
    _ScheduleSlot slot,
    Map<String, int>? onceMarks,
    int? editorWeek,
  ) {
    final (plan: plan, course: course) = slot;
    final date = plan.date;
    return {
      ...course.classTime.toJson(),
      'dayOfWeek': DayOfWeek.values[plan.dayIndex].name,
      'date': date == null ? null : schoolDayText(date),
      'week': plan.week,
      // 补课日的周次范围和单双周来自排课源，实际发生周看 week。
      if (course.dayIndex != plan.dayIndex + 1)
        'sourceDayOfWeek': course.classTime.dayOfWeek.name,
      'mark': course.mark.name,
      'teacher': course.teacherName,
      if (course.reschedule != null) 'rescheduleId': course.reschedule!.id,
      if (onceMarks != null) 'onceRescheduleCount': _onceCount(course, onceMarks),
      if (editorWeek != null) 'editor': _courseEditorJson(course, editorWeek),
    };
  }

  static Map<String, Object?> _courseEditorJson(EffectiveClass course, int week) {
    final (existing: existing, origin: origin) = rescheduleEditorSource(course);
    return {
      'record': existing == null ? null : _recordJson(existing),
      'origin': origin == null ? null : {
        'courseCode': origin.courseCode,
        'courseName': origin.courseName,
        'classCode': origin.classCode,
        'teacher': origin.teacher,
        'day': origin.day.name,
        'startPeriod': origin.startPeriod,
        'endPeriod': origin.endPeriod,
        'classroom': origin.classroom,
      },
      'fields': _editorFieldsJson(rescheduleEditorFields(
        existing: existing, origin: origin, initialWeek: week,
      )),
    };
  }

  static String _human(
    Map<ScheduleEntry, List<_ScheduleSlot>> byEntry,
    List<ScheduleColumn> columns,
    ({int xn, int xq}) term,
    int? week,
    int lastWeek,
    Map<String, int>? onceMarks,
    PeriodTable periodTable,
  ) {
    final lines = <String>[
      '${schoolTermLabel(term.xn, term.xq)}${week == null ? '' : '｜第 $week 教学周'}'
          '｜${byEntry.length} 门课',
      '可选教学周：1–$lastWeek',
      '',
      for (final column in columns)
        if (column.plan.hasEffectLabel)
          '校历：${DayOfWeek.values[column.dayIndex].displayName} ${column.plan.effectLabel}',
    ];
    for (final slots in byEntry.values) {
      for (final (plan: plan, course: course) in slots) {
        final day = DayOfWeek.values[plan.dayIndex];
        final start = periodTable.periodOf(course.startPeriod)?.start;
        final end = periodTable.periodOf(course.endPeriod)?.end;
        final time = start == null || end == null ? '' : ' $start–$end';
        final count = _onceCount(course, onceMarks);
        final suffix = count > 0 ? '｜$count 条单次调课记录' : '';
        lines.add(
          '${day.displayName} ${course.periodText}$time ${course.courseName}'
          '（${course.teacherName}）@${course.classroom}'
          '${week == null ? ' ${course.classTime.fullWeekText}' : ''}'
          '${_markSuffix(course.mark.name)}$suffix',
        );
      }
    }
    return lines.join('\n');
  }
}

/// `sjxufe reschedules` —— 读取或维护当前账号某学期的本地调课记录。
class ReschedulesCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'reschedules';

  @override
  String get summary => '列出或维护本人某学期的调课、停课与补课记录';

  @override
  String get usage =>
      'sjxufe reschedules [list|add|edit ID|delete ID] [--year 2026] [--term 0|1|2]\n'
      'sjxufe reschedules editor [ID | [--week N] [--day monday..sunday --period N]] [--account ID] [--year YEAR] [--term 0|1|2] [--cached]\n'
      'sjxufe reschedules extra-courses [--account ID] [--year YEAR] [--term 0|1|2] [--cached]\n'
      'sjxufe reschedules conflict-preview --record-json JSON [--account ID] [--year YEAR] [--term 0|1|2] [--cached]\n'
      'sjxufe reschedules delete-preview ID [--year YEAR] [--term 0|1|2] [--cached]\n'
      'sjxufe reschedules clear-preview --account ID --year YEAR --term 0|1|2 [--cached]\n'
      'sjxufe reschedules clear --account ID --year YEAR --term 0|1|2 --force\n'
      '  add/edit --record-json JSON  使用完整记录 JSON 新增或替换记录（字段见 list 输出）\n'
      '  --year / --term             指定学期（默认「当下学期」，含假期取下一学期）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final action = args.isEmpty ? 'list' : args.first;
    final editor = action == 'editor';
    final extraCourses = action == 'extra-courses';
    final conflictPreview = action == 'conflict-preview';
    final removalPreview = action == 'delete-preview' || action == 'clear-preview';
    final preview = editor || conflictPreview || removalPreview;
    if (!const {'list', 'add', 'edit', 'delete', 'clear'}.contains(action) && !preview && !extraCourses) {
      throw CliUsageException(usage);
    }
    if (action != 'list' && !preview && !extraCourses && ctx.offline) {
      throw CliUsageException('写入调课记录不能与 --cached 一起使用。');
    }
    final extraPositionals = args.skip(1).toList();
    final clear = action == 'clear' || action == 'clear-preview';
    if (clear) _validateClear(ctx, preview: preview);
    final slotDay = editor ? DayOfWeek.values.where(
      (day) => day.name == ctx.options.opt('day'),
    ).firstOrNull : null;
    final slotPeriod = editor ? ctx.options.intOpt('period') : null;
    if (conflictPreview || extraCourses || editor) {
      final options = ctx.options;
      final year = options.intOpt('year');
      final readFlags = {
        'account', 'year', 'term', 'data-dir', 'assets-dir', 'timeout',
        'json', 'human', 'verbose', 'cached', 'no-refresh',
        if (editor) ...['week', 'day', 'period'],
      };
      final week = options.intOpt('week');
      if (extraPositionals.length > (editor ? 1 : 0) ||
          (editor && extraPositionals.any((id) => id.trim().isEmpty)) ||
          (editor && options.has('week') && (extraPositionals.isNotEmpty ||
              week == null || week < 1 || week > rescheduleEditorMaxWeek)) ||
          (editor && (options.has('day') || options.has('period')) &&
              (extraPositionals.isNotEmpty || slotDay == null ||
                  slotPeriod == null || slotPeriod < 1 || slotPeriod > schedulePeriodCount)) ||
          ((extraCourses || editor) && options.flags.keys.any((key) => !readFlags.contains(key))) ||
          (options.has('year') && (year == null || year < 1000 || year > 9999)) ||
          (options.has('term') && !const {0, 1, 2}.contains(options.intOpt('term')))) {
        throw CliUsageException(usage);
      }
    }
    if (action == 'delete-preview' &&
        (extraPositionals.length != 1 || extraPositionals.single.trim().isEmpty)) {
      throw CliUsageException('用法：sjxufe reschedules delete-preview ID');
    }
    final account = await ctx.ensureAccount();
    final term = _resolveTerm(ctx);
    if ((clear || preview || extraCourses) && await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '指定账号未保存在本机。');
    }
    if (extraCourses) return _extraCourses(ctx, account: account, term: term);
    if (editor) return _editor(
      ctx, account: account, term: term, id: extraPositionals.firstOrNull,
      day: slotDay, period: slotPeriod,
    );
    final application = await ctx.kernel.rescheduleApplication(account: account);
    if (removalPreview) {
      final records = await application.list(
        year: '${term.xn}', semester: '${term.xq}', previewOnly: true,
      );
      final target = clear ? null : records
          .where((record) => record.id == extraPositionals.single).firstOrNull;
      if (!clear && target == null) {
        throw CliException(CliErrorCode.unavailable, '没有找到该调课记录。');
      }
      final confirmation = target == null
          ? RescheduleRemovalPreview.clear('${term.xn}', '${term.xq}', records.length)
          : RescheduleRemovalPreview.single(target);
      return CliCommandResult(
        {
          'previewOnly': true,
          'term': _termJson(term.xn, term.xq),
          'affectedCount': clear ? records.length : 1,
          if (target != null) 'record': _recordJson(target),
          'confirmationTitle': confirmation.title,
          'confirmationText': confirmation.message,
        },
        meta: {'source': 'local'},
        human: '${confirmation.title}\n${confirmation.message}',
      );
    }
    if (action == 'clear') {
      ctx.ensureActive();
      try {
        await application.clear(year: '${term.xn}', semester: '${term.xq}');
      } catch (_) {
        throw CliException(CliErrorCode.unavailable, '未能清空指定学期的调课记录。');
      }
    } else if (action == 'delete') {
      if (extraPositionals.length != 1 || extraPositionals.single.trim().isEmpty) {
        throw CliUsageException('用法：sjxufe reschedules delete ID');
      }
      final deleted = await application.remove(
        year: '${term.xn}',
        semester: '${term.xq}',
        id: extraPositionals.single,
      );
      if (!deleted) {
        throw CliException(CliErrorCode.unavailable, '没有找到该调课记录。');
      }
    } else if (action == 'add' || action == 'edit' || conflictPreview) {
      if ((action == 'add' && extraPositionals.isNotEmpty) ||
          (action == 'edit' &&
              (extraPositionals.length != 1 || extraPositionals.single.trim().isEmpty))) {
        final target = action == 'edit' ? ' ID' : '';
        throw CliUsageException(
          '用法：sjxufe reschedules $action$target --record-json JSON',
        );
      }
      final raw = ctx.options.opt('record-json');
      if (raw == null || raw.isEmpty) {
        throw CliUsageException('$action 需要 --record-json JSON；结构参考 reschedules list 输出。');
      }
      final decoded = _decodeReschedule(raw);
      final record = Reschedule.fromJson(decoded);
      if (record == null) {
        throw CliUsageException('--record-json 缺少有效的 id、courseName 或 week。');
      }
      if (action == 'edit' && record.id != extraPositionals.single) {
        throw CliUsageException('编辑时 JSON 中的 id 必须与命令 ID 相同。');
      }
      final validation = validateRescheduleRecord(record);
      if (validation != null) throw CliUsageException(validation);
      if (conflictPreview) {
        final schedule = record.isCancel
            ? null
            : await ctx.kernel.readAccountScheduleCache(account: account, term: term);
        final result = schedule == null ? null : previewRescheduleConflicts(
          entries: schedule.entries,
          reschedules: await application.list(
            year: '${term.xn}', semester: '${term.xq}', previewOnly: true,
          ),
          week: record.week,
          day: record.targetDay!,
          startPeriod: record.targetStartPeriod!,
          endPeriod: record.targetEndPeriod!,
          courseCode: record.courseCode,
          editingId: record.id,
        );
        return CliCommandResult(
          {
            'previewOnly': true,
            'term': _termJson(term.xn, term.xq),
            'week': record.week,
            'status': record.isCancel ? 'not_applicable'
                : result == null ? 'schedule_unavailable' : 'checked',
            'conflicts': result == null ? null : [
              for (final course in result.conflicts) {
                'courseCode': course.courseCode,
                'courseName': course.courseName,
                'dayOfWeek': course.classTime.dayOfWeek.name,
                'startPeriod': course.startPeriod,
                'endPeriod': course.endPeriod,
                'periodText': course.periodText,
                'mark': course.mark.name,
                'rescheduleId': course.reschedule?.id,
              },
            ],
            'hint': result?.hint,
          },
          meta: {'source': 'local'},
          human: result?.hint ?? (record.isCancel ? '停课无需检查目标时段。'
              : result == null ? '没有本学期的课表缓存，未检查时段冲突。'
              : '该时段未发现课程冲突。'),
        );
      }
      final existing = await application.list(
        year: '${term.xn}',
        semester: '${term.xq}',
      );
      final exists = existing.any((item) => item.id == record.id);
      if (action == 'add' && exists) {
        throw CliUsageException('该 ID 已存在；请使用 edit 替换记录。');
      }
      if (action == 'edit' && !exists) {
        throw CliException(CliErrorCode.unavailable, '没有找到要编辑的调课记录。');
      }
      await application.upsert(
        year: '${term.xn}',
        semester: '${term.xq}',
        record: record,
      );
    } else if (extraPositionals.isNotEmpty) {
      throw CliUsageException('用法：sjxufe reschedules [list]');
    }
    final records = action == 'clear'
        ? const <Reschedule>[]
        : await application.list(year: '${term.xn}', semester: '${term.xq}');
    final rows = records.map(_recordJson).toList();
    final currentWeek = action == 'list' ? resolveScheduleTermContext(
      now: ctx.now, terms: _terms(), selected: term,
    ).currentWeek : null;
    final groups = action == 'list'
        ? groupReschedules(records, currentWeek: currentWeek)
        : null;
    return CliCommandResult(
      {
        'term': _termJson(term.xn, term.xq),
        'count': rows.length,
        'records': rows,
        if (groups != null) ...{
          'currentWeek': currentWeek,
          'groups': {
            'activeOrUpcoming': [for (final record in groups.activeOrUpcoming) record.id],
            'expired': [for (final record in groups.expired) record.id],
          },
        },
      },
      meta: {'source': 'local'},
      human: rows.isEmpty
          ? '${schoolTermLabel(term.xn, term.xq)}｜'
              '${action == 'clear' ? '已清空调课记录' : '没有调课记录'}'
          : [
              '${schoolTermLabel(term.xn, term.xq)}｜${rows.length} 条调课记录',
              '',
              if (groups == null) ...records.map(_recordLine) else ...[
                if (groups.activeOrUpcoming.isNotEmpty) ...[
                  rescheduleActiveOrUpcomingLabel,
                  ...groups.activeOrUpcoming.map(_recordLine),
                ],
                if (groups.expired.isNotEmpty) ...[
                  rescheduleExpiredLabel,
                  ...groups.expired.map(_recordLine),
                ],
              ],
            ].join('\n'),
    );
  }

  Future<CliCommandResult> _editor(
    CliRunContext ctx, {
    required String account,
    required ({int xn, int xq}) term,
    required String? id,
    required DayOfWeek? day,
    required int? period,
  }) async {
    final currentWeek = resolveScheduleTermContext(
      now: ctx.now, terms: _terms(), selected: term,
    ).currentWeek;
    Reschedule? existing;
    if (id != null) {
      final application = await ctx.kernel.rescheduleApplication(account: account);
      final records = await application.list(
        year: '${term.xn}', semester: '${term.xq}', previewOnly: true,
      );
      existing = records.where((record) => record.id == id).firstOrNull;
      if (existing == null) {
        throw CliException(CliErrorCode.unavailable, '没有找到该调课记录。');
      }
    }
    final fields = rescheduleEditorFields(
      existing: existing,
      asExtra: true,
      initialWeek: ctx.options.intOpt('week') ?? currentWeek ?? 1,
      initialDay: day,
      initialStartPeriod: period,
    );
    return CliCommandResult(
      {
        'previewOnly': true,
        'term': _termJson(term.xn, term.xq),
        'currentWeek': currentWeek,
        'record': existing == null ? null : _recordJson(existing),
        'fields': _editorFieldsJson(fields),
      },
      meta: {'source': 'local'},
      human: existing == null
          ? '新建补课 · 第 ${fields.week} 周 · ${fields.day.displayName}第 ${fields.startPeriod} 节（仅预览）'
          : _recordLine(existing),
    );
  }

  Future<CliCommandResult> _extraCourses(
    CliRunContext ctx, {
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    final schedule = await ctx.kernel.readAccountScheduleCache(account: account, term: term);
    final courses = schedule == null ? null : extraCourseChoices(schedule.entries).values;
    return CliCommandResult(
      {
        'term': _termJson(term.xn, term.xq),
        'status': courses == null ? 'schedule_unavailable' : 'available',
        'customCourseAllowed': true,
        'courses': courses == null ? null : [
          for (final course in courses) {
            'courseName': course.courseName,
            'courseCode': course.courseCode,
            'classCode': course.classCode,
            'teacherName': course.teacherName,
          },
        ],
      },
      meta: {'source': 'local'},
      human: courses == null
          ? '没有本学期的课表缓存；仍可使用自定义课程。'
          : [
              '自定义课程…',
              for (final course in courses) course.courseName,
            ].join('\n'),
    );
  }

  String _recordLine(Reschedule record) =>
      '${record.courseName}｜${record.kind.label}｜${record.summary}｜${record.scopeText}';

  Map<String, Object?> _termJson(int year, int term) => {
    'xn': year,
    'xq': term,
    'label': schoolTermLabel(year, term),
    'code': schoolTermCode(year, term),
  };

  void _validateClear(CliRunContext ctx, {required bool preview}) {
    final options = ctx.options;
    final year = options.intOpt('year');
    final flags = {
      'account', 'year', 'term', 'data-dir', 'assets-dir',
      'timeout', 'json', 'human', 'verbose',
      if (preview) ...['cached', 'no-refresh'] else 'force',
    };
    if (options.rest.length != 1 ||
        (options.opt('account')?.trim().isEmpty ?? true) ||
        year == null || year < 1000 || year > 9999 ||
        !const {0, 1, 2}.contains(options.intOpt('term')) ||
        (!preview && !options.boolOf('force')) ||
        options.flags.keys.any((key) => !flags.contains(key))) {
      throw CliUsageException(
        preview
            ? '用法：sjxufe reschedules clear-preview --account ID --year YEAR --term 0|1|2 [--cached]。'
            : '用法：sjxufe reschedules clear --account ID --year YEAR --term 0|1|2 --force。'
              '只清空指定账号该学期的本机调课记录。',
      );
    }
  }

  Object? _decodeReschedule(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException();
      return decoded;
    } on FormatException {
      throw CliUsageException('--record-json 必须是有效的 JSON 对象。');
    }
  }
}

/// 校历可用、个人课表不可用的首页卡片结果。独立 today 仍抛出原错误。
class TodayCardPartialResult extends CliCommandResult {
  TodayCardPartialResult(super.data, this.scheduleError, {super.meta, super.human});

  final CliException scheduleError;
}

/// `sjxufe today` —— 今天有哪些课。
///
/// **认校历**（这一条与 GUI 首页「今日课程」、实况窗、课前提醒同源）：
/// - 假期 → 只剩「搬到这一天」的课；
/// - 补课日（`补第4周周五的课`）→ 改取**被补那一周那一星期**的课；
/// - 本地调课记录（改时间/地点/停课/补课）一并生效。
///
/// 唯一实现 = `features/ims/schedule/domain/schedule_board.dart` 的
/// [effectiveClassesOfDate]，本命令只负责把 CLI 参数与 JSON 接起来。
class TodayCommand extends CliCommand {
  TodayCommand() : _dashboard = false, _guest = false;
  TodayCommand.dashboard({bool guest = false}) : _dashboard = true, _guest = guest;

  /// 首页既保留停课标记，也在个人课表缺失时单独显示校历。
  final bool _dashboard;
  final bool _guest;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'today';

  @override
  String get summary => '今天有哪些课（认校历：假期不排课 / 补课日换课 / 调课生效）';

  @override
  String get usage =>
      'sjxufe today [--date 2026-11-04] [--cached] [--no-effects] [--all]\n'
      '  --date YYYY-MM-DD  按指定日期选择学期和教学周（默认今天）\n'
      '  --cached           只读本地课表缓存\n'
      '  --no-effects       不套校历效应与调课（只按星期 + 教学周过滤，旧行为）\n'
      '  --all              连「已调走 / 停课」的占位一并列出';

  @override
  void validateOptions(CliOptions options) {
    options.calendarDateOpt('date');
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final date = ctx.options.calendarDateOpt('date') ?? ctx.now;
    final account = _guest ? null : await ctx.ensureAccount();
    final term = _resolveTerm(ctx, date: date);
    CachedSchedule? schedule;
    CliException? scheduleError;
    if (account == null) {
      scheduleError = CliException(CliErrorCode.notLoggedIn, '登录后可查看个人课表。');
    } else {
      try {
        schedule = await _loadSchedule(ctx, term: term, account: account);
      } on CliException catch (error) {
        if (!_dashboard) rethrow;
        scheduleError = error;
      }
    }

    final weekInfo = resolveTeachingWeek(date, terms: _terms(), forTerm: term);
    final weekdayIndex = date.weekday;

    final calendarEffects = ctx.options.boolOf('no-effects')
        ? null
        : await ctx.kernel.calendarEffects(cachedOnly: ctx.offline || _guest);
    final effects = calendarEffects?.index;
    final effect = effects?.effectOf(date);
    // Week zero is before the term. Only an unknown week uses weekday fallback.
    final week = weekInfo?.week ?? effects?.weekOf(date);

    final courses = <Map<String, Object?>>[];

    if (schedule != null && account != null && effects != null && week != null) {
      // ── 认校历那条路（与 GUI 同源）──
      final reschedules = await ctx.kernel.reschedulesFor(
        account: account,
        year: '${term.xn}',
        semester: '${term.xq}',
      );
      final classes = effectiveClassesOfDate(
        entries: schedule.entries,
        reschedules: reschedules,
        week: week,
        date: date,
        calendar: ScheduleCalendarContext(
          effects: effects,
          termFirstMonday: weekInfo?.firstMonday,
        ),
      );
      for (final c in classes) {
        final visible = ctx.options.boolOf('all') ||
            (_dashboard ? !c.isMovedAway : c.isLive);
        if (!visible) continue;
        courses.add({
          'courseName': c.courseName,
          'courseCode': c.courseCode,
          'teacher': c.teacherName,
          'classroom': c.classroom,
          'campus': c.campus,
          'startPeriod': c.startPeriod,
          'endPeriod': c.endPeriod,
          'weeks': c.classTime.fullWeekText,
          'className': c.entry.className,
          // normal / moved / cancelled / movedAway / extra（补课）
          'mark': c.mark.name,
        });
      }
    } else if (schedule != null) {
      // ── 旧行为：只按星期 + 教学周过滤 ──
      for (final e in schedule.entries) {
        final times = e.classTimes.where(
          (t) =>
              t.dayOfWeek.dayIndex == weekdayIndex &&
              (week == null || t.appliesInWeek(week)),
        );
        for (final t in times) {
          courses.add({
            'courseName': e.courseName,
            'courseCode': e.courseCode,
            'teacher': e.teacherName,
            'classroom': t.classroom,
            'campus': t.campus,
            'startPeriod': t.startPeriod,
            'endPeriod': t.endPeriod,
            'weeks': t.fullWeekText,
            'className': e.className,
            'mark': 'normal',
          });
        }
      }
    }

    courses.sort(
      (a, b) => (a['startPeriod'] as int).compareTo(b['startPeriod'] as int),
    );

    final dateText =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final noClassReason = schedule != null && week != null && courses.isEmpty && effects != null
        ? noClassReasonText(
            effect: effect,
            isWeekend: date.weekday >= DateTime.saturday,
            beforeTermStart: effects.weekOf(date) == null,
          )
        : null;

    final data = <String, Object?>{
      'date': dateText,
      'weekday': weekdayIndex,
      'teachingWeek': week == 0 ? null : week,
      'term': {
        'xn': term.xn,
        'xq': term.xq,
        'label': schoolTermLabel(term.xn, term.xq),
      },
      'effect': effect == null
          ? null
          : {
              'kind': effect.kind.name,
              'label': effect.badge,
              'reason': effect.reason,
              'sourceWeek': effect.sourceWeek,
              'sourceWeekday': effect.sourceWeekday,
              'isBreak': effect.isBreak,
              'events': [
                for (final e in effect.events)
                  {
                    'text': e.text,
                    if (e.category != null) 'category': e.category,
                  },
              ],
            },
      'noClassReason': noClassReason,
      'count': schedule == null ? null : courses.length,
      'courses': schedule == null ? null : courses,
    };
    final meta = <String, Object?>{
      if (schedule != null) 'source': schedule.fromCache ? 'cache' : 'network',
      if (schedule != null) 'refreshFailed': schedule.refreshError != null,
      if (schedule != null) 'weekdayOnly': week == null,
      if (schedule?.fetchedAt != null) 'fetchedAt': schedule!.fetchedAt!.toIso8601String(),
      'calendar': calendarEffects == null
          ? 'ignored(--no-effects)'
          : _calendarSource(calendarEffects.isLive),
    };
    if (scheduleError != null) {
      return TodayCardPartialResult(
        data,
        scheduleError,
        meta: meta,
        human: _humanToday(null, week, effect, null, scheduleError: scheduleError),
      );
    }
    return CliCommandResult(
      data,
      meta: meta,
      human: [
        if (schedule != null)
          '课表来源：${scheduleSourceLabel(fromCache: schedule.fromCache, refreshFailed: schedule.refreshError != null)}',
        _humanToday(courses, week, effect, noClassReason),
      ].join('\n'),
    );
  }

  static String _humanToday(
    List<Map<String, Object?>>? courses,
    int? week,
    CalendarDayEffect? effect,
    String? noClassReason, {
    CliException? scheduleError,
  }) {
    final head = <String>[];
    if (effect != null && effect.badge.isNotEmpty) {
      head.add(
        '校历：${effect.badge}${effect.sourceText.isEmpty ? '' : '（${effect.sourceText}）'}',
      );
    }
    if (effect != null) {
      for (final event in effect.events) {
        head.add('校历事件：${event.text}');
      }
    }
    if (courses == null) {
      head.add('课表未取得：${scheduleError?.message ?? "暂无数据"}');
      return head.join('\n');
    }
    if (week == null) {
      head.add('未匹配到教学周，仅按星期列出课表模板，无法确认当天实际安排。');
      if (courses.isEmpty) return [...head, '模板中该星期没有课程。'].join('\n');
    }
    if (courses.isEmpty) {
      final reason = noClassReason == null ? '' : ' · $noClassReason';
      final label = week == 0 ? '开学前' : '第 $week 教学周';
      head.add('当天没有课$reason（$label）');
      return head.join('\n');
    }
    head.addAll(
      courses.map(
        (c) =>
            '第${c['startPeriod']}-${c['endPeriod']}节 '
            '${c['courseName']}（${c['teacher']}）@${c['classroom']}'
            '${_markSuffix(c['mark'] as String?)}',
      ),
    );
    return head.join('\n');
  }
}

/// 当前上课状态；通知权限、调度及系统展示留给 GUI。
class LiveClassCommand extends CliCommand {
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  String get name => 'live-class';

  @override
  String get summary => '查看正在上的课、下一节课与倒计时（认校历和调课）';

  @override
  String get usage => 'sjxufe live-class [--cached | --prefer-cache] [--watch-seconds N]\n'
      '  --watch-seconds 1..3600  在前台用同一份课表每秒向 stderr 显示倒计时，Ctrl+C 提前结束。\n'
      '  stdout 只返回最后一次实况。--timeout 默认 90 秒，需覆盖加载与观察时间。\n'
      '  --prefer-cache  优先读本机课表，没缓存才刷新课表；校历与作息仍可联网。\n'
      '  未匹配到教学周时保留课表来源与作息，返回 status: unknown。';

  @override
  void validateOptions(CliOptions options) {
    liveClassWatchSeconds(options);
  }

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final seconds = liveClassWatchSeconds(ctx.options);
    final elapsed = seconds == null ? null : (Stopwatch()..start());
    final account = await ctx.ensureAccount();
    var now = ctx.now;
    final terms = _terms();
    final term = currentSchoolTerm(now, terms: terms);
    final teachingWeek = resolveTeachingWeek(now, terms: terms, forTerm: term);
    final schedule = await _loadSchedule(ctx, term: term, account: account,
      preferCache: ctx.options.boolOf('prefer-cache'));
    final table = await ctx.kernel.periodTableRepository.getTable(
      xn: term.xn,
      xq: term.xq,
      cachedOnly: ctx.offline,
    );
    final reschedules = await ctx.kernel.reschedulesFor(
      account: account,
      year: '${term.xn}',
      semester: '${term.xq}',
    );
    final calendarEffects = await ctx.kernel.calendarEffects(cachedOnly: ctx.offline);
    final effects = calendarEffects.index;
    final today = teachingWeek == null ? null : sessionsOfDay(
      entries: schedule.entries,
      table: table,
      teachingWeek: teachingWeek.week,
      day: now,
      reschedules: reschedules,
      calendar: ScheduleCalendarContext(
        effects: effects,
        termFirstMonday: teachingWeek.firstMonday,
      ),
    );
    final watch = seconds == null ? null : await watchLiveClass(
      ctx, today, seconds: seconds, elapsed: elapsed!,
    );
    if (watch != null) now = watch.asOf;
    final state = today == null ? null : resolveLiveSessionForDay(today, now: now);
    final (status, current, next, remaining) = switch (state) {
      LiveInClass(:final session, :final next) =>
        ('in_class', session, next, session.remainingAt(now)),
      LiveUpcoming(:final session) =>
        ('upcoming', null, session, session.untilStartAt(now)),
      LiveIdle() => ('idle', null, null, null),
      null => ('unknown', null, null, null),
    };
    final todayEmpty = liveClassTodayEmpty(
      sessions: today,
      day: now,
      effect: effects.effectOf(now),
      beforeTermStart: teachingWeek?.isBeforeTerm ?? false,
    );
    final preview = liveClassPreview(state, now);
    final display = preview.notification;
    final contextDisplay = liveClassContextDisplay(
      teachingWeek: teachingWeek,
      term: term,
      table: table,
      fromCache: schedule.fromCache,
      refreshFailed: schedule.refreshError != null,
    );
    return CliCommandResult(
      {
        'asOf': now.toIso8601String(),
        if (watch != null) 'watch': {
          'requestedSeconds': seconds,
          'stopReason': watch.stopReason,
        },
        'term': {'xn': term.xn, 'xq': term.xq},
        'teachingWeek': teachingWeek?.week,
        'teachingWeekContext': {
          'label': teachingWeek?.label ?? '未知',
          'parity': teachingWeek == null || teachingWeek.isBeforeTerm
              ? null
              : (teachingWeek.isOdd ? 'odd' : 'even'),
          'termCode': teachingWeek?.term.term,
          'firstMonday': teachingWeek == null
              ? null
              : schoolDayText(teachingWeek.firstMonday),
        },
        'contextDisplay': {
          'teachingWeek': contextDisplay.teachingWeek,
          'teachingWeekParity': contextDisplay.teachingWeekParity,
          'teachingWeekStart': contextDisplay.teachingWeekStart,
          'periodTable': contextDisplay.periodTable,
          'term': contextDisplay.term,
          'scheduleSource': contextDisplay.scheduleSource,
        },
        'status': status,
        'current': current == null ? null : _course(current, now),
        'next': next == null ? null : _course(next, now),
        'countdownSeconds': remaining?.inSeconds,
        'countdownTo': display?.countdownTo.toIso8601String(),
        'preview': {
          'title': preview.title,
          'body': preview.body,
          'countdownLabel': preview.countdownLabel,
        },
        'progress': state is LiveInClass && display != null
            ? {
                'elapsedMinutes': display.elapsedMinutes,
                'totalMinutes': display.totalMinutes,
              }
            : null,
        'noClassReason': todayEmpty?.reason,
        'todayEmptyText': todayEmpty?.text,
        'todaySessions': today == null
            ? null
            : [for (final course in today) _course(course, now)],
      },
      meta: {
        'source': schedule.fromCache ? 'cache' : 'network',
        'fetchedAt': schedule.fetchedAt?.toIso8601String(),
        'refreshFailed': schedule.refreshError != null,
        'calendar': _calendarSource(calendarEffects.isLive),
        'periodTable': {
          'source': table.source,
          'termCode': table.termCode,
          'label': table.label,
        },
      },
      human: [
        if (display == null && todayEmpty?.text != preview.body)
          todayEmpty?.text ?? '今天已无后续课程',
        preview.title,
        preview.body,
        [
          '当前教学周：${contextDisplay.teachingWeek}',
          ?contextDisplay.teachingWeekParity,
          contextDisplay.teachingWeekStart,
        ].join(' · '),
        '作息表：${contextDisplay.periodTable}',
        '学年学期：${contextDisplay.term}',
        '课表来源：${contextDisplay.scheduleSource}',
        if (today != null) ...[
          '今日课程（${today.length} 节）',
          for (final course in today) _courseText(course, now),
        ],
      ].join('\n'),
    );
  }

  static String _courseText(ScheduledSession course, DateTime now) {
    final display = course.displayAt(now);
    return [
      '${display.startLabel} ${course.courseName}',
      ?effectiveMarkBadgeText(course.mark),
      ?display.statusLabel,
      display.detailText,
    ].join(' · ');
  }

  static Map<String, Object?> _course(ScheduledSession course, DateTime now) {
    final display = course.displayAt(now);
    return {
      'courseName': course.courseName,
      'courseCode': course.entry.courseCode,
      'teacher': course.teacherName,
      'teacherOverride': course.teacherOverride,
      'classroom': course.classroom,
      'campus': course.campus,
      'startPeriod': course.startPeriod,
      'endPeriod': course.endPeriod,
      'periodLabel': course.periodLabel,
      'clockLabel': course.clockLabel,
      'startAt': course.startAt.toIso8601String(),
      'endAt': course.endAt.toIso8601String(),
      'mark': course.mark.name,
      'markText': effectiveMarkBadgeText(course.mark),
      'status': switch (course.statusAt(now)) {
        ScheduledSessionStatus.inClass => 'in_class',
        final status => status.name,
      },
      'display': {
        'startLabel': display.startLabel,
        'detailText': display.detailText,
        'statusLabel': display.statusLabel,
      },
    };
  }
}
