import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/schedule_commands.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart'
    show CachedSchedule;
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_effect.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = 'schedule-empty-fixture';

void main() {
  Future<CliCommandResult> run(DateTime now, [List<String> flags = const []]) {
    return ScheduleCommand().run(CliRunContext(
      kernel: _ScheduleKernel(),
      options: parseCliArgs([
        'schedule', '--account', _account, '--year', '2026', '--term', '0',
        ...flags,
      ]),
      now: now,
      verbose: false,
      diagnostics: StringBuffer(),
    ));
  }

  test('empty upcoming term explains publication in human output', () async {
    final result = await run(DateTime(2026, 9, 6, 10));
    expect(result.data['week'], isNull);
    expect(result.data['count'], 0);
    expect(result.data['emptyMessage'], '课表还没出来');
    expect(result.human, contains('课表还没出来'));
    expect(result.human, contains('2026-0 学期课表尚未发布，可稍后重新查询。'));
  });

  test('empty current term after teaching starts uses the ordinary message', () async {
    final result = await run(DateTime(2026, 11, 4, 10));
    expect(result.data['week'], isNotNull);
    expect(result.data['count'], 0);
    expect(result.data['emptyMessage'], '暂无课表数据');
    expect(result.human, contains('暂无课表数据'));
    expect(result.human, isNot(contains('尚未发布')));
  });

  test('a cached term with no class in the selected week has no term empty message', () async {
    final result = await run(DateTime(2026, 11, 4, 10), ['--cached', '--week', '1']);
    expect(result.meta['source'], 'cache');
    expect(result.data['week'], 1);
    expect(result.data['count'], 0);
    expect(result.data['courses'], isEmpty);
    expect(result.data.containsKey('emptyMessage'), isFalse);
    expect(result.human, isNot(contains('暂无课表数据')));
    expect(result.human, isNot(contains('课表还没出来')));
  });
}

class _ScheduleKernel extends Fake implements AppKernel {
  @override
  Future<String> resolveAccount({String? explicit}) async {
    expect(explicit, _account);
    return _account;
  }

  @override
  Future<CachedSchedule> refreshAccountSchedule({
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    expect(account, _account);
    expect(term, (xn: 2026, xq: 0));
    return CachedSchedule(entries: const []);
  }

  @override
  Future<CachedSchedule?> readAccountScheduleCache({
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    expect(account, _account);
    expect(term, (xn: 2026, xq: 0));
    return CachedSchedule(fromCache: true, entries: [
      ScheduleEntry.fromJson({
        'courseCode': 'SYNTHETIC-WEEK',
        'courseName': '示例课程',
        'classTimes': [{
          'dayOfWeek': 'wednesday',
          'startWeek': 2,
          'endWeek': 2,
          'startPeriod': 1,
          'endPeriod': 2,
        }],
      })!,
    ]);
  }

  @override
  Future<SchoolCalendar> fetchSchoolCalendar({required int xn, required int xq}) async =>
      SchoolCalendar(title: '', xn: xn, xq: xq, months: const [], notes: const []);

  @override
  Future<List<Reschedule>> reschedulesFor({
    String? account,
    required String year,
    required String semester,
  }) async => const [];

  @override
  Future<ScheduleDisplayPrefs> scheduleDisplayPrefs() async => const ScheduleDisplayPrefs();

  @override
  final PeriodTableRepository periodTableRepository = _Periods();

  @override
  Future<({CalendarDayEffectIndex index, bool isLive})> calendarEffects({
    bool cachedOnly = false,
  }) async => (index: CalendarDayEffectIndex.empty(), isLive: false);
}

class _Periods extends Fake implements PeriodTableRepository {
  @override
  Future<PeriodTable> getCurrentTable({
    required DateTime now,
    required List<WxSemesterArrangement> terms,
    bool cachedOnly = false,
  }) async => PeriodTable.builtin;
}
