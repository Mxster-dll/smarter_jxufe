/// Discovers and executes read-only AI functions from the registered CLI commands.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_fallback_context.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

class _DiscoveredTool {
  const _DiscoveredTool(this.command, this.descriptor);

  final CliCommand command;
  final CliAiToolDescriptor descriptor;
}

class AiCliToolSet {
  AiCliToolSet({required this.parent, required this.account});

  final CliRunContext parent;
  final String? account;

  List<_DiscoveredTool> get _tools => [
    for (final command in parent.commandRegistry)
      if (command.cachedMode != CliCachedMode.writes)
        if (!parent.offline || command.cachedMode == CliCachedMode.readOnly)
        for (final descriptor in command.aiToolDescriptors)
          if (!descriptor.requiresAccount || account != null)
            _DiscoveredTool(command, descriptor),
  ];

  List<AiToolSpec> get specs => [for (final tool in _tools) tool.descriptor.spec];

  Future<AiToolResult> execute(AiToolCall call) =>
      _execute(call.name, call.args);

  Future<AiToolResult> _execute(
    String name,
    Map<String, dynamic> arguments, {
    bool prefetch = false,
  }) async {
    _DiscoveredTool? selected;
    for (final candidate in _tools) {
      if (candidate.descriptor.spec.name == name) {
        selected = candidate;
        break;
      }
    }
    if (selected == null) {
      return const AiToolResult.fail('当前账号/CLI 前端没有开放这个只读工具。');
    }

    try {
      final invocation = selected.descriptor.resolveInvocation != null
          ? await selected.descriptor.resolveInvocation!(parent, arguments)
          : selected.descriptor.invocation!(arguments);
      final flags = <String, String>{
        ..._option('account', account),
        ..._option('assets-dir', parent.options.opt('assets-dir')),
        if (selected.descriptor.cachedByDefault || parent.offline)
          'cached': 'true',
        ...invocation.flags,
        if (prefetch) 'cached': 'true',
      };
      final context = CliRunContext(
        kernel: parent.kernel,
        options: CliOptions(
          flags: flags,
          positionals: [selected.command.name, ...invocation.positionals],
        ),
        verbose: parent.verbose,
        diagnostics: parent.diagnostics,
        now: parent.now,
        commandRegistry: parent.commandRegistry,
      );
      final result = await executeCliCommand(
        selected.command,
        context,
        timeout: Duration(seconds: parent.options.intOpt('timeout') ?? 90),
      );
      if (prefetch && name == 'get_my_schedule' && result.data['week'] == null) {
        return const AiToolResult.fail('没有可确认的本周课表。');
      }
      final projected = selected.descriptor.projectResult?.call(
        result,
        arguments,
        parent.now,
      );
      if (projected != null) return projected;
      final safeData = prefetch && name == 'get_zongce'
          ? {
              for (final key in ['yearLabel', 'scores', 'total', 'overallGrade', 'weights'])
                key: result.data[key],
            }
          : _safeProjection(
              selected.command.name,
              result.data,
              arguments,
              selected.descriptor,
            );
      var content = const JsonEncoder.withIndent('  ').convert(safeData);
      if (content.length > 20000) {
        content = '${content.substring(0, 20000)}\n…（结果已截断；请增加筛选条件后再查）';
      }
      return AiToolResult.ok(content);
    } on CliException catch (error) {
      return AiToolResult.fail(_safeError(error.code));
    } catch (error) {
      final classified = classifyCliError(error, verbose: parent.verbose);
      return AiToolResult.fail(_safeError(classified.code));
    }
  }

  Future<String> buildDataPack({
    required bool expanded,
    required bool Function() isCancelled,
  }) async {
    const defaultTools = {'get_student_info', 'get_grades'};
    final sections = <String>[];
    for (final item in aiFallbackContext) {
      if (isCancelled()) break;
      if (!expanded && !defaultTools.contains(item.tool)) continue;
      final arguments = expanded ? <String, dynamic>{
        ...item.args,
        if (item.tool == 'get_deadlines') 'include_notes': false,
      } : const <String, dynamic>{};
      final result = await _execute(item.tool, arguments, prefetch: expanded);
      if (result.ok) {
        sections.add('【${expanded ? item.label : item.tool}】\n${result.content}');
      }
    }
    return sections.join('\n\n');
  }

  Object? _safeProjection(
    String command,
    Map<String, Object?> data,
    Map<String, dynamic> arguments,
    CliAiToolDescriptor descriptor,
  ) {
    final specName = descriptor.spec.name;
    if (specName == 'read_rule') {
      return {
        for (final key in ['id', 'title', 'group', 'year', 'wenhao', 'date',
          'template', 'kind', 'parentId', 'markdown'])
          if (data.containsKey(key)) key: data[key],
      };
    }
    if (command == 'student') {
      final field = arguments['field'] is String
          ? (arguments['field'] as String).trim()
          : 'basic';
      final fields = switch (field) {
        'contact' => const ['contact'],
        'origin' => const ['origin'],
        'dorm' => const ['dorm'],
        _ => const [
        'name', 'studentId', 'gender', 'college', 'major', 'majorDirection',
        'className', 'enrollYear', 'trainLevel', 'studyYears', 'advisor', 'dorm',
        ],
      };
      return {for (final key in fields) if (data.containsKey(key)) key: data[key]};
    }
    if (specName == 'get_energy') {
      final records = data['records'];
      return {
        'electricity': data['electricity'],
        'networkFee': {
          for (final key in ['balance', 'unit', 'source', 'hasGuid', 'cached', 'fetchedAt', 'refreshError'])
            if (data.containsKey(key)) key: data[key],
          if (records is List)
            'records': [
              for (final row in records)
                if (row is Map)
                  {
                    for (final key in ['businessType', 'feeType', 'amountYuan', 'paidAt'])
                      if (row.containsKey(key)) key: row[key],
                  },
            ],
        },
      };
    }
    if (command == 'grades') {
      final courses = data['courses'];
      final sort = arguments['sort'];
      final rows = [
        if (courses is List)
          for (final row in courses)
            if (row is Map)
              {
                for (final key in [
                  'courseCode', 'courseName', 'score', 'credit', 'earnedCredit',
                  'gradePoint', 'examType', 'nature', 'category', 'semester',
                ])
                  if (row.containsKey(key)) key: row[key],
              },
      ];
      if (sort == 'name') {
        rows.sort((a, b) => '${a['courseName'] ?? ''}'.compareTo('${b['courseName'] ?? ''}'));
      } else if (sort == 'score_asc' || sort == 'score_desc') {
        rows.sort((a, b) {
          final left = double.tryParse('${a['score'] ?? ''}') ?? -1;
          final right = double.tryParse('${b['score'] ?? ''}') ?? -1;
          final comparison = left.compareTo(right);
          return sort == 'score_asc' ? comparison : -comparison;
        });
      }
      final course = arguments['course'];
      final semester = arguments['semester'];
      final filtered = rows.where((row) {
        return (course is! String || '${row['courseName'] ?? ''}'.contains(course) ||
                '${row['courseCode'] ?? ''}'.contains(course)) &&
            (semester is! String || row['semester'] == semester);
      }).toList();
      return {
        'count': filtered.length,
        'summary': data['summary'],
        'courses': filtered,
      };
    }
    if (command == 'calendar') {
      final calendar = data['calendar'];
      if (calendar is! Map) return data;
      final month = arguments['month'];
      final months = calendar['months'];
      final selectedMonths = month is int && months is List
          ? months.where((entry) => entry is Map && entry['month'] == month).toList()
          : months;
      return {...data, 'calendar': {...calendar, 'months': selectedMonths}};
    }
    if (command == 'curriculum') {
      final browse = data['browse'];
      if (browse is! Map) return data;
      return {
        'plan': data['plan'],
        'summary': data['summary'],
        'browse': {
          for (final key in ['filtered', 'totalCount', 'matchedCount', 'matchedCredits', 'groups'])
            if (browse.containsKey(key)) key: browse[key],
        },
      };
    }
    if (command == 'score-estimate') {
      final courses = data['courses'];
      return {
        'weighted': data['weighted'],
        'hasCurriculumCredits': data['hasCurriculumCredits'],
        'courses': [
          if (courses is List)
            for (final row in courses)
              if (row is Map)
                {
                  for (final key in ['name', 'courseCode', 'dailyPercent', 'recordedCredits', 'finalScore', 'parts', 'deadlines', 'score'])
                    if (row.containsKey(key)) key: row[key],
                  if (row['memo'] is Map)
                    'memo': {'imageCount': (row['memo'] as Map)['imageCount']},
                },
        ],
      };
    }
    if (specName == 'get_school_calendar') {
      return {
        for (final key in ['now', 'currentTerm', 'teachingWeek', 'queriedTerm', 'arrangement', 'calendar'])
          if (data.containsKey(key)) key: data[key],
      };
    }
    if (specName == 'get_my_schedule') {
      final courses = data['courses'];
      return {
        'term': data['term'],
        'week': data['week'],
        'count': data['count'],
        'courses': [
          if (courses is List)
            for (final row in courses)
              if (row is Map)
                {
                  for (final key in ['courseCode', 'courseName', 'teacherName', 'classroom', 'classTimes'])
                    if (row.containsKey(key)) key: row[key],
                },
        ],
      };
    }
    if (specName == 'find_free_time') {
      final occupancy = data['occupancy'];
      return {
        ...data,
        if (occupancy is List)
          'occupancy': [
            for (final day in occupancy)
              if (day is Map) {'weekday': day['weekday'], 'periods': day['periods']},
          ],
      };
    }
    return data;
  }

  String _safeError(CliErrorCode code) => switch (code) {
    CliErrorCode.usage => '提供给本地只读命令的参数无效。',
    CliErrorCode.notLoggedIn => '本地没有可确认的本人账号；该个人数据工具未能读取。',
    CliErrorCode.auth => '校园登录态无效；请先在 GUI 或 CLI 重新登录。',
    CliErrorCode.network => '数据源请求失败；没有把远端错误细节传入对话。',
    CliErrorCode.cacheMiss => '本地缓存没有该项数据；此工具不会自动扩大为联网请求。',
    CliErrorCode.unavailable => '该项数据当前不可用。',
    CliErrorCode.outcomeUnknown => '写入结果未知；请先核对，不要重复执行。',
    CliErrorCode.cancelled => '本地只读工具已停止。',
    CliErrorCode.internal => '本地只读工具执行失败。',
  };

  static Map<String, String> _option(String key, String? value) =>
      value == null ? const {} : {key: value};
}
