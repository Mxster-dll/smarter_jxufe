import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_cli_tools.dart';
import 'package:smarter_jxufe/cli/commands/calendar_commands.dart';
import 'package:smarter_jxufe/cli/commands/schedule_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/period_table_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_display_prefs_storage.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart' show CachedSchedule;
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/reschedule.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_effect.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';

void main() {
  late _Kernel kernel;
  setUp(() => kernel = _Kernel());
  AiCliToolSet tools({String? account = _account, DateTime? now}) => AiCliToolSet(
    parent: CliRunContext(kernel: kernel, now: now ?? DateTime(2026, 11, 8),
      options: CliOptions(flags: {'cached': 'true'}, positionals: ['ai']),
      verbose: false, diagnostics: StringBuffer(),
      commandRegistry: [ScheduleCommand(), CalendarCommand()]),
    account: account,
  );
  AiToolCall call(String name, Map<String, Object?> args) =>
      AiToolCall(id: 'sample', name: name, arguments: jsonEncode(args));
  Future<Map> query(String name, Map<String, Object?> args) async {
    final result = await tools().execute(call(name, args));
    expect(result.ok, isTrue, reason: result.content);
    expect(result.content.length, lessThanOrEqualTo(20000));
    return jsonDecode(result.content) as Map;
  }
  Future<Map> schedule(Map<String, Object?> args) => query('get_my_schedule', args);
  Future<Map> calendar(Map<String, Object?> args) => query('get_school_calendar', args);
  List<String> names(Map data) => [
    for (final row in data['courses']) row['courseName'] as String,
  ];

  test('无参数仍返回本周；预取同一周，缺教学周时不把模板当成本周', () async {
    final data = await schedule({});
    expect(data['week'], 9);
    expect(names(data), ['合成课程甲', '合成课程乙']);
    final pack = await tools().buildDataPack(expanded: true, isCancelled: () => false);
    expect(pack, contains('【本周课表】'));
    expect(pack, contains('合成课程甲'));
    expect(pack, isNot(contains('合成双周课')));
    final unknown = await tools(now: DateTime(2035, 11, 8))
        .buildDataPack(expanded: true, isCancelled: () => false);
    expect(unknown, isNot(contains('【本周课表】')));
  });

  test('单日跨周：先取目标日的单双周，再在课程内筛实际星期', () async {
    for (final date in ['明天', 'tomorrow', '11-09', '2026-11-09']) {
      final data = await schedule({'scope': 'today', 'date': date, 'course': ' 乙 '});
      expect(data['week'], 10);
      expect(names(data), ['合成课程乙']);
      final slot = (data['courses'][0]['classTimes'] as List).single;
      expect(slot['date'], '2026-11-09');
      expect(slot['dayOfWeek'], 'monday');
      expect(slot['classroom'], '示例甲室');
    }
    expect(names(await schedule({'date': '明天'})), contains('合成双周课'));
    expect(names(await schedule({'scope': 'today'})), ['合成课程乙']);
    expect((await schedule({'date': '昨天'}))['count'], 0);
  });

  test('星期、课名、显式周和历史学期模板可独立组合', () async {
    final data = await schedule({'weekday': 7, 'course': '课程', 'week': 10});
    expect(data['count'], 1);
    final slots = data['courses'][0]['classTimes'] as List;
    expect(slots.single['dayOfWeek'], 'sunday');
    final all = await schedule({'scope': 'all', 'weekday': 1});
    expect(all['week'], isNull);
    expect(names(all), contains('合成双周课'));
    final past = await schedule({'xn': 2025, 'xq': 1});
    expect(past['term']['xq'], 1);
    expect(past['week'], isNull);
    expect(names(past), contains('合成双周课'));
    expect((await schedule({'xn': 2025, 'scope': 'week', 'week': 2}))['week'], 2);
    expect((await schedule({'scope': 'all', 'week': 9, 'course': '双周'}))['count'], 0);
  });

  test('直接 schedule --date 仍选择整周，单日投影仅用于 AI', () async {
    final result = await executeCliCommand(ScheduleCommand(), CliRunContext(
      kernel: kernel, now: DateTime(2026, 11, 8), verbose: false,
      diagnostics: StringBuffer(), options: CliOptions(
        positionals: ['schedule'],
        flags: {'account': _account, 'date': '11-09', 'cached': 'true'},
      ),
    ));
    expect(result.data['week'], 10);
    expect(names(result.data), contains('合成课程甲'));
    expect(names(await schedule({'date': '11-09'})), isNot(contains('合成课程甲')));
  });

  test('公开校历取快照并按事件区间与月份的交集筛选', () async {
    // 顶层命令仍先校验显式 CLI 选项。内嵌工具继承的账号不用于公共快照。
    expect(() => CalendarCommand().validateOptions(CliOptions(
      positionals: ['calendar'], flags: {'account': _account, 'cached': 'true'},
    )), throwsA(isA<CliUsageException>()));
    final result = await tools(account: null).execute(call('get_school_calendar', {'month': 1}));
    expect(result.ok, isTrue);
    final data = jsonDecode(result.content);
    expect(data['coverage'], 'snapshot_events');
    expect(data['arrangement']['events'].single['text'], '跨年安排');
    expect(result.content, isNot(contains('十一月安排')));
    expect(result.content, isNot(contains('整学期原文')));
    expect((await calendar({'month': 12}))['count'], 1);
    expect((await calendar({'month': 3}))['count'], 0);
    final full = await calendar({});
    expect(full['arrangement']['events'], hasLength(2));
    expect(full['arrangement']['notes'], ['整学期原文']);
    final past = await calendar({'xn': 2025, 'xq': 0, 'month': 12});
    expect(past['coverage'], 'no_dated_events');
    expect(past['arrangement']['events'], isEmpty);
    expect(jsonEncode(past), isNot(contains('整学期原文')));
    expect((await tools(account: null).execute(call('get_my_schedule', {}))).ok, isFalse);
  });

  test('无效条件在读取内核前报错', () async {
    for (final args in [{'scope': 'term'}, {'weekday': 0}, {'weekday': 8},
      {'course': 1}, {'date': '02-30'}]) {
      expect((await tools().execute(call('get_my_schedule', args))).ok, isFalse);
    }
    for (final month in [0, 13, '1']) {
      expect((await tools().execute(call('get_school_calendar', {'month': month}))).ok, isFalse);
    }
    expect(kernel.scheduleReads, 0);
    expect(kernel.calendarReads, 0);
  });

  test('大结果限制作用在筛选之后，保留总数和可解析的完整条目', () async {
    kernel.extraRows = 160;
    final all = await schedule({'scope': 'all'});
    expect(all['truncated'], isTrue);
    expect(all['count'], 163);
    expect(all['courses'].length, lessThan(163));
    expect(names(await schedule({'course': '附加159'})), ['合成附加159']);
    final month = await calendar({'month': 1});
    expect(month['truncated'], isTrue);
    expect(month['count'], 161);
    expect(month['arrangement']['events'].length, lessThan(161));
    expect((await calendar({'month': 11}))['count'], 1);
  });
}

class _Kernel extends Fake implements AppKernel {
  int scheduleReads = 0;
  int calendarReads = 0;
  int extraRows = 0;

  @override
  Future<String> resolveAccount({String? explicit}) async {
    expect(explicit, _account);
    return _account;
  }

  @override
  Future<CachedSchedule?> readAccountScheduleCache({
    required String account, required ({int xn, int xq}) term,
  }) async {
    expect(account, _account);
    scheduleReads++;
    Map<String, Object> slot(String day, {String parity = 'every'}) => {
      'startWeek': 1, 'endWeek': 20, 'weekParity': parity, 'dayOfWeek': day,
      'startPeriod': 1, 'endPeriod': 2, 'classroom': '示例甲室',
    };
    ScheduleEntry entry(String name, List<Map<String, Object>> slots) =>
        ScheduleEntry.fromJson({'courseCode': name, 'courseName': name, 'classTimes': slots})!;
    return CachedSchedule(fromCache: true, entries: [
      entry('合成课程甲', [slot('wednesday')]),
      entry('合成课程乙', [slot('monday'), slot('sunday')]),
      entry('合成双周课', [slot('monday', parity: 'even')]),
      for (var i = 0; i < extraRows; i++)
        entry('合成附加$i', [slot('tuesday')]),
    ]);
  }

  @override
  Future<List<Reschedule>> reschedulesFor({String? account, required String year,
      required String semester}) async {
    expect(account, _account);
    return [];
  }

  @override
  Future<ScheduleDisplayPrefs> scheduleDisplayPrefs() async => const ScheduleDisplayPrefs();

  @override
  final PeriodTableRepository periodTableRepository = _Periods();

  @override
  Future<({CalendarDayEffectIndex index, bool isLive})> calendarEffects({
    bool cachedOnly = false,
  }) async {
    expect(cachedOnly, isTrue);
    return (index: CalendarDayEffectIndex.empty(), isLive: false);
  }

  @override
  Future<WxArrangementSnapshot> wxcalArrangements({bool cachedOnly = false}) async {
    expect(cachedOnly, isTrue);
    calendarReads++;
    return WxcalRepository(
      guid: 'synthetic-calendar', secret: 'synthetic-test-secret',
      live: _CalendarFixture(extraRows),
    ).fetchWithSource();
  }
}

class _CalendarFixture extends Fake implements WxcalRemoteDataSource {
  _CalendarFixture(this.extraRows);
  final int extraRows;

  @override
  Future<List<WxSemesterArrangement>> fetchAll({required String guid, String? secret}) async =>
    [
      WxSemesterArrangement(id: 1, term: '261', start: DateTime(2026, 9, 7),
        end: DateTime(2027, 2, 5), style: WxArrangementStyle.lines,
        notes: ['整学期原文'], events: [
          WxCalEvent(from: DateTime(2026, 12, 28), to: DateTime(2027, 2, 1), text: '跨年安排'),
          WxCalEvent(from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 1), text: '十一月安排'),
          for (var i = 0; i < extraRows; i++)
            WxCalEvent(from: DateTime(2027, 1, 1), to: DateTime(2027, 1, 1),
                text: '合成安排$i${'甲' * 100}'),
        ]),
      WxSemesterArrangement(id: 2, term: '251', start: DateTime(2025, 9),
        end: DateTime(2026, 1), style: WxArrangementStyle.paragraph, notes: ['整学期原文']),
    ];
}

class _Periods extends Fake implements PeriodTableRepository {
  @override
  Future<PeriodTable> getCurrentTable({required DateTime now,
      required List<WxSemesterArrangement> terms, bool cachedOnly = false}) async {
    expect(cachedOnly, isTrue);
    return PeriodTable.builtin;
  }
}
