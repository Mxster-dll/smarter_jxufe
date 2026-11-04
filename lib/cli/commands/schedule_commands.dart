/// 课表类命令：`schedule`（整学期）与 `today`（今天该上什么）。
///
/// 口径与 GUI **同源**：
/// - 「当下学期」= `currentSchoolTerm`（校历区间优先，假期取下一学期）；
/// - 「第几教学周」= `resolveTeachingWeek`（锚点 = 学期起始周，见 `teaching_week.dart` 的长注释）；
/// - 课表参数 = `year: '<xn>'`、`semester: '<xq>'`、`studentId: 学号`（与
///   `my_schedule_data.dart` / `dashboard_providers.dart` 逐字一致）。
///
/// ⚠ v1 的已知差异：`today` **没有**叠加「校历效应」（补课日换课 / 假期不排课）
/// 与本地调课记录 —— 那两件要走 `schedule_board.dart`（GUI 课表页的实现）。
/// 课表条目本身（周次 + 星期 + 节次）是准的，作为 agent 的「今天有哪些课」够用；
/// 接上那层已登记为下一步（见 `docs/agents/55-CLI入口与内核.md` 的路线图）。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

/// 离线学期快照（同步、内置；见 `wxcal_offline_data.dart`）。
List<WxSemesterArrangement> _terms() => wxcalOfflineToDomain();

/// 解析「本次要查哪个学期」：`--year/--term` 优先，否则按当下学期。
({int xn, int xq}) _resolveTerm(CliRunContext ctx) {
  final year = ctx.options.intOpt('year');
  final term = ctx.options.intOpt('term');
  if (year != null && term != null) return (xn: year, xq: term);
  if (year != null) return (xn: year, xq: term ?? 0);
  if (term != null) {
    final cur = currentSchoolTerm(ctx.now, terms: _terms());
    return (xn: cur.xn, xq: term);
  }
  return currentSchoolTerm(ctx.now, terms: _terms());
}

/// 取课表：`--cached` 只读缓存，否则 cache-first + 联网刷新（失败降级缓存）。
Future<CachedSchedule> _loadSchedule(
  CliRunContext ctx, {
  required ({int xn, int xq}) term,
  required String account,
}) async {
  final repo = await ctx.kernel.scheduleRepository(account: account);
  if (ctx.offline) {
    final cached = await repo.readCache(
      year: '${term.xn}',
      semester: '${term.xq}',
      studentId: account,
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
    return await repo.load(
      year: '${term.xn}',
      semester: '${term.xq}',
      studentId: account,
      refresh: true,
    );
  } catch (e) {
    throw CliException(
      CliErrorCode.network,
      '取课表失败：$e',
      hint: '教务会话过期时可先 `sjxufe login`；只想看缓存加 `--cached`。',
    );
  }
}

/// 当前教学周（拿不到就 null —— 老学期 / 快照覆盖不到时会出现）。
int? _currentWeek(CliRunContext ctx) {
  final week = resolveTeachingWeek(ctx.now, terms: _terms());
  if (week == null || week.isBeforeTerm) return null;
  return week.week;
}

/// `sjxufe schedule` —— 整学期课表（可按周过滤）。
class ScheduleCommand extends CliCommand {
  @override
  String get name => 'schedule';

  @override
  String get summary => '本学期课表（默认整学期，可按周过滤）';

  @override
  String get usage =>
      'sjxufe schedule [--year 2026] [--term 0|1] [--week N] [--cached]\n'
      '  --year / --term  指定学期（默认「当下学期」，含假期取下一学期）\n'
      '  --week N         只保留第 N 教学周有课的时段\n'
      '  --cached         只读本地缓存';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final term = _resolveTerm(ctx);
    final schedule = await _loadSchedule(ctx, term: term, account: account);
    final week = ctx.options.intOpt('week') ?? _currentWeek(ctx);

    final entries = <Map<String, Object?>>[];
    for (final e in schedule.entries) {
      final times = week == null
          ? e.classTimes
          : e.classTimes.where((t) => t.appliesInWeek(week)).toList();
      if (times.isEmpty) continue;
      entries.add({...e.toJson(), 'classTimes': [for (final t in times) t.toJson()]});
    }

    final data = <String, Object?>{
      'term': {
        'xn': term.xn,
        'xq': term.xq,
        'label': schoolTermLabel(term.xn, term.xq),
        'code': schoolTermCode(term.xn, term.xq),
      },
      'week': week,
      'count': entries.length,
      'courses': entries,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': schedule.fromCache ? 'cache' : 'network',
        'fetchedAt': schedule.fetchedAt?.toIso8601String(),
        if (schedule.refreshError != null) 'refreshError': schedule.refreshError,
      },
      human: _human(schedule.entries, term, week),
    );
  }

  static String _human(
    List<ScheduleEntry> entries,
    ({int xn, int xq}) term,
    int? week,
  ) {
    final lines = <String>[
      '${schoolTermLabel(term.xn, term.xq)}${week == null ? '' : '｜第 $week 教学周'}'
          '｜${entries.length} 门课',
      '',
    ];
    for (final e in entries) {
      final times = week == null
          ? e.classTimes
          : e.classTimes.where((t) => t.appliesInWeek(week)).toList();
      for (final t in times) {
        lines.add(
          '${t.dayOfWeek.displayName} ${_periodText(t)} ${e.courseName}'
          '（${e.teacherName}）@${t.classroom} ${t.fullWeekText}',
        );
      }
    }
    return lines.join('\n');
  }

  static String _periodText(ClassTime t) =>
      t.startPeriod == t.endPeriod ? '第${t.startPeriod}节' : '第${t.startPeriod}-${t.endPeriod}节';
}

/// `sjxufe today` —— 今天有哪些课（按当下教学周 + 今天的星期过滤）。
class TodayCommand extends CliCommand {
  @override
  String get name => 'today';

  @override
  String get summary => '今天有哪些课（按当下教学周筛选）';

  @override
  String get usage =>
      'sjxufe today [--date 2026-11-04] [--cached]\n'
      '  --date YYYY-MM-DD  按指定日期算（默认今天）\n'
      '  --cached           只读本地缓存';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final date = _parseDate(ctx.options.opt('date')) ?? ctx.now;
    final term = _resolveTerm(ctx);
    final schedule = await _loadSchedule(ctx, term: term, account: account);

    final weekInfo = resolveTeachingWeek(date, terms: _terms());
    final week = (weekInfo == null || weekInfo.isBeforeTerm) ? null : weekInfo.week;
    final weekdayIndex = date.weekday;

    final courses = <Map<String, Object?>>[];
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
        });
      }
    }
    courses.sort(
      (a, b) => (a['startPeriod'] as int).compareTo(b['startPeriod'] as int),
    );

    final data = <String, Object?>{
      'date': '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}',
      'weekday': weekdayIndex,
      'teachingWeek': week,
      'term': {
        'xn': term.xn,
        'xq': term.xq,
        'label': schoolTermLabel(term.xn, term.xq),
      },
      'count': courses.length,
      'courses': courses,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': schedule.fromCache ? 'cache' : 'network',
        'note': 'v1 未叠加校历补课/调课效应',
      },
      human: courses.isEmpty
          ? '今天没有课（第 ${week ?? '-'} 教学周）'
          : courses
                .map(
                  (c) =>
                      '第${c['startPeriod']}-${c['endPeriod']}节 '
                      '${c['courseName']}（${c['teacher']}）@${c['classroom']}',
                )
                .join('\n'),
    );
  }

  static DateTime? _parseDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) {
      throw CliUsageException('--date 要写成 YYYY-MM-DD（收到 "$raw"）');
    }
    return parsed;
  }
}
