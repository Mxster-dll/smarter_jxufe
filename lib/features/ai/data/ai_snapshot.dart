/// 系统提示词与「轻量常驻快照」。
///
/// 三层上下文，代价从低到高：
/// 1. **系统提示词**（[aiSystemPrompt]）—— 恒定，定义行为准则；
/// 2. **轻量快照**（[buildAiSnapshot]）—— 每次提问都带，**纯离线**（学籍缓存 +
///    教学周推算 + 设置摘要），让模型一开始就知道「现在几点、我是谁、第几周」，
///    省掉一轮工具调用；这就是用户拍板的「轻量常驻快照」；
/// 3. **工具调用** —— 具体数据按需取，只有真用到才花 token。
///
/// 另有一条降级路径 [buildAiDataPack]：模型不支持 function calling 时，
/// 预取一批常用数据直接塞进提示词（用户拍板的「自动降级为预取数据塞提示词」）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ai/tools/ai_tool.dart';
import 'package:smarter_jxufe/features/ai/tools/my_schedule_data.dart';
import 'package:smarter_jxufe/features/ai/tools/tool_registry.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart' as shared_prompt;
export 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart' show aiSystemPrompt;
import 'package:smarter_jxufe/features/ims/schedule/data/providers/live_class_providers.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';

const List<String> _cnWeekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// 现在时刻的紧凑描述（`2026-10-15 周四 14:30`）。
String aiNowLabel(DateTime now) {
  final w = now.weekday >= 1 && now.weekday <= 7 ? _cnWeekdays[now.weekday - 1] : '?';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${now.year}-${two(now.month)}-${two(now.day)} 周$w '
      '${two(now.hour)}:${two(now.minute)}';
}

/// 轻量常驻快照（**不联网**；任何一步失败就跳过那一行，绝不抛）。
Future<String> buildAiSnapshot(Ref ref, {required DateTime now}) async {
  final lines = <String>['现在：${aiNowLabel(now)}'];

  // 学期 + 教学周（离线：校历快照 + 日期推算）
  try {
    final terms = ref.read(offlineSemesterTermsProvider);
    final term = currentSchoolTerm(now, terms: terms);
    final week = await ref.read(teachingWeekProvider.future);
    final termName = '${term.xn}-${term.xn + 1}学年'
        '${term.xq == 0 ? '第一学期' : (term.xq == 1 ? '第二学期' : '第 ${term.xq} 学段')}';
    // 学期参数（xn/xq）写进快照：模型问起别的学期时能直接填，不必先试错一遍
    lines.add(
      '学期：$termName（xn=${term.xn}，xq=${term.xq}）'
      '${week == null ? '' : '，${week.week >= 1 ? '第 ${week.week} 教学周' : '尚未开学（第 0 周）'}'}',
    );
    // 可选学期（离线，最多 4 个）——「上学期」「去年」这类说法要落到具体 xn/xq
    final choices = availableSchoolTermsFrom(terms, current: term, limit: 4);
    if (choices.length > 1) {
      lines.add(
        '可选学期：${availableTermsHintFrom(choices, current: term)}'
        '（问别的学期时把这组 xn/xq 传给课表类工具）',
      );
    }
  } catch (_) {
    // 校历不可用：不写这一行
  }

  // 学籍（离线缓存；`getCachedStudentInfo` 是同步的 Either，失败给 null）
  try {
    final repo = await ref.read(studentInfoRepositoryProvider.future);
    final info = repo.getCachedStudentInfo().fold((_) => null, (v) => v);
    if (info != null) {
      final bits = <String>[
        if (info.name.trim().isNotEmpty) info.name.trim(),
        if (info.college.trim().isNotEmpty) info.college.trim(),
        if (info.major.trim().isNotEmpty) info.major.trim(),
        if (info.enrollYear.trim().isNotEmpty) '${info.enrollYear.trim()} 级',
        if (info.className.trim().isNotEmpty) info.className.trim(),
      ];
      if (bits.isNotEmpty) lines.add('用户：${bits.join(' · ')}');
    }
  } catch (_) {
    // 学籍缓存读不到：不写这一行
  }

  if (lines.length == 1) return lines.first;
  return lines.join('\n');
}

/// 降级数据包：模型不支持函数调用时，预取一批常用数据塞进提示词。
///
/// 直接复用工具本身（而不是另写一套取数），保证两条路径的数据口径**完全一致**。
Future<String> buildAiDataPack(AiToolContext ctx) async {
  const wanted = <({String tool, Map<String, dynamic> args, String label})>[
    (tool: 'get_student_info', args: {}, label: '学籍'),
    (tool: 'get_my_schedule', args: {'scope': 'week'}, label: '本周课表'),
    (tool: 'get_deadlines', args: {'days': 30}, label: '近期截止日期'),
    (tool: 'get_grades', args: {'sort': 'score_desc'}, label: '成绩'),
    // 用户 2026-09-27：「给这个模块（综测）接入 ai 助手的数据源」—— 降级态
    // （模型不支持函数调用 / 被自动降级）也要有综测，否则 AI 会答不出综测问题。
    (tool: 'get_zongce', args: {}, label: '综测'),
  ];
  final parts = <String>[];
  for (final item in wanted) {
    final tool = aiToolByName(item.tool);
    if (tool == null || !tool.available(ctx)) continue;
    try {
      final result = await tool.run(ctx, item.args);
      if (!result.ok) continue;
      parts.add('【${item.label}】\n${result.content}');
    } catch (_) {
      // 单项失败不影响其它项
    }
  }
  return parts.join('\n\n');
}

/// 系统提示词。
///
/// 写法上的取舍：**规则要具体到可执行**（「问无课时间一律用 find_free_time」），
/// 而不是「请准确回答问题」这种没法照做的空话 —— 前者能显著减少乱答与乱调工具。
String aiSystemPrompt({
  String snapshot = '',
  String dataPack = '',
  bool toolsEnabled = true,
  String extra = '',
  bool cliMode = false,
  List<String> availableTools = const [],
}) => shared_prompt.aiSystemPrompt(
  snapshot: snapshot,
  dataPack: dataPack,
  toolsEnabled: toolsEnabled,
  extra: extra,
  cliMode: cliMode,
  availableTools: availableTools,
);
