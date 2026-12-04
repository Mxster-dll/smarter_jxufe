/// 系统提示词与「轻量常驻快照」。
///
/// 三层上下文，代价从低到高：
/// 1. **系统提示词**（[aiSystemPrompt]）—— 恒定，定义行为准则；
/// 2. **轻量快照**（[buildAiSnapshot]）—— 每次提问都带，**纯离线**（学籍缓存 +
///    教学周推算），让模型一开始就知道「现在几点、我是谁、第几周」，
///    省掉一轮工具调用；这就是用户拍板的「轻量常驻快照」；
/// 3. **工具调用** —— 具体数据按需取，只有真用到才花 token。
///
/// 另有一条降级路径 [buildAiDataPack]：模型不支持 function calling 时，
/// 预取一批常用数据直接塞进提示词（用户拍板的「自动降级为预取数据塞提示词」）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ai/tools/ai_tool.dart';
import 'package:smarter_jxufe/features/ai/tools/tool_registry.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_fallback_context.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart' as shared_prompt;
export 'package:smarter_jxufe/features/ai/domain/ai_prompt.dart' show aiSystemPrompt;
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 轻量常驻快照（**不联网**；任何一步失败就跳过那一行，绝不抛）。
Future<String> buildAiSnapshot(Ref ref, {required DateTime now}) async {
  final lines = <String>[AppKernel.offlineAiCalendarSnapshot(now)];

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

  return lines.join('\n');
}

/// 降级数据包：模型不支持函数调用时，预取一批常用数据塞进提示词。
///
/// 直接复用工具本身（而不是另写一套取数），保证两条路径的数据口径**完全一致**。
Future<String> buildAiDataPack(AiToolContext ctx) async {
  final parts = <String>[];
  for (final item in aiFallbackContext) {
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
