import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/schedule_entry.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  final registry = defaultCliCommands();
  final command = registry.singleWhere((c) => c.name == 'free-time');
  final tool = command.aiToolDescriptors.singleWhere((t) => t.spec.name == 'find_free_time');
  final weekNine = DateTime(2026, 11, 4);

  CliRunContext context({DateTime? now, Map<String, String> flags = const {}}) =>
      CliRunContext(
        kernel: _ScheduleKernel(),
        options: CliOptions(flags: {'cached': 'true', ...flags}, positionals: [command.name]),
        verbose: false,
        diagnostics: StringBuffer(),
        commandRegistry: registry,
        now: now ?? weekNine,
      );

  test('当下学期默认第 9 周，包括只指定学年或学段', () async {
    for (final args in <Map<String, dynamic>>[
      {}, {'xn': 2026}, {'xq': 0}, {'xn': 2026, 'xq': 0},
    ]) {
      final call = await tool.resolveInvocation!(context(), args);
      expect(call.flags['term'], '2026,0', reason: '$args');
      expect(call.flags['week'], '9', reason: '$args');
    }
  });

  test('历史学期默认第 1 周，显式 week 优先', () async {
    final historical = await tool.resolveInvocation!(context(), {'xn': 2025});
    expect(historical.flags['term'], '2025,0');
    expect(historical.flags['week'], '1');
    final explicit = await tool.resolveInvocation!(context(), {'xn': 2025, 'week': 7});
    expect(explicit.flags['week'], '7');
  });

  test('学期间的假期以及没有校历的学期都默认第 1 周', () async {
    for (final (day, term) in [
      (DateTime(2026, 9, 6), '2026,0'),
      (DateTime(2035, 11, 4), '2035,0'),
    ]) {
      final call = await tool.resolveInvocation!(context(now: day), {});
      expect(call.flags['term'], term);
      expect(call.flags['week'], '1');
    }
  });

  test('显式第 30 周按本人合成课表计算空闲节次', () async {
    final weekSchema = tool.spec.parameters['properties']['week'];
    expect(weekSchema['maximum'], 30);
    final call = await tool.resolveInvocation!(context(), {'week': 30});
    final result = await executeCliCommand(command, context(flags: call.flags));
    expect(result.meta['source'], 'cache');
    expect(result.data['week'], 30);
    final windows = (result.data['free'] as List).cast<Map>();
    expect(
      windows.map((w) => (w['weekday'], w['startPeriod'], w['endPeriod'])),
      unorderedEquals([(3, 3, 5), (3, 6, 9), (3, 10, 12)]),
    );
  });

  test('AI 解析和直接命令均拒绝第 31 周', () async {
    await expectLater(tool.resolveInvocation!(context(), {'week': 31}),
        throwsA(isA<CliUsageException>()));
    await expectLater(
      executeCliCommand(command, context(flags: {'self': 'true', 'week': '31'})),
      throwsA(isA<CliUsageException>()),
    );
  });
}

class _ScheduleKernel extends Fake implements AppKernel {
  @override
  Future<String> resolveAccount({String? explicit}) async => '2202500001';

  @override
  Future<CachedSchedule?> readAccountScheduleCache({
    required String account,
    required ({int xn, int xq}) term,
  }) async {
    expect(account, '2202500001');
    expect(term, (xn: 2026, xq: 0));
    return CachedSchedule(fromCache: true, entries: [
      ScheduleEntry.fromJson({
        'courseName': '合成课程',
        'classTimes': [
          {
            'startWeek': 30, 'endWeek': 30, 'dayOfWeek': 'wednesday',
            'startPeriod': 1, 'endPeriod': 2, 'classroom': '示例教室',
          },
        ],
      })!,
    ]);
  }
}
