/// Shared multi-round AI conversation loop used by GUI and CLI frontends.
///
/// Frontends provide their available tool set, tool executor, prompt context,
/// and UI/progress callbacks. This module owns request retries, history pairing,
/// tool-call rounds, cancellation checkpoints, and completion assembly.
library;

import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

typedef AiSystemMessageBuilder = Future<AiChatMessage> Function({
  required bool toolsEnabled,
  required String dataPack,
});
typedef AiToolExecutor = Future<AiToolResult> Function(AiToolCall call);

class AiConversationOutcome {
  const AiConversationOutcome({
    this.error,
    this.cancelled = false,
    this.toolRoundLimitReached = false,
    this.unavailableToolRequested = false,
    this.usage = AiUsage.none,
  });

  final String? error;
  final bool cancelled;
  final bool toolRoundLimitReached;
  final bool unavailableToolRequested;
  final AiUsage usage;
}

class AiConversationRunner {
  AiConversationRunner(this.client, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AiClient client;
  final DateTime Function() _clock;
  bool _toolsDisabled = false;
  bool _streamDisabled = false;

  bool get toolsDisabled => _toolsDisabled;

  Future<AiConversationOutcome> runTurn({
    required AiConfig config,
    required List<AiChatMessage> history,
    required int maxToolRounds,
    required bool Function() isCancelled,
    required List<AiToolSpec> Function() availableTools,
    required AiSystemMessageBuilder buildSystemMessage,
    required Future<String> Function() buildDataPack,
    required AiToolExecutor executeTool,
    required void Function(String text) onText,
    required void Function(String text) onReasoning,
    required void Function(AiToolCall call) onToolStarted,
    required void Function(AiToolCall call, AiToolResult result) onToolFinished,
    required void Function(AiChatMessage message) onAssistantMessage,
    required void Function(AiChatMessage message) onToolMessage,
    required void Function(String text) onNotice,
    required String Function() newId,
    void Function(AiUsage usage)? onUsage,
  }) async {
    var dataPack = '';
    var usage = AiUsage.none;

    for (var round = 0; round <= maxToolRounds; round++) {
      if (isCancelled()) {
        onNotice('（已停止）');
        return AiConversationOutcome(cancelled: true, usage: usage);
      }

      final degraded = !config.useTools || _toolsDisabled;
      if (degraded && dataPack.isEmpty) {
        dataPack = await buildDataPack();
        if (dataPack.isEmpty) dataPack = '（没有取到任何本地数据）';
      }
      final toolsEnabled = !degraded && round < maxToolRounds;
      final system = await buildSystemMessage(
        toolsEnabled: toolsEnabled,
        dataPack: dataPack,
      );
      final tools = toolsEnabled ? availableTools() : const <AiToolSpec>[];
      final result = await _request(
        config: config,
        history: history,
        system: system,
        tools: tools,
        isCancelled: isCancelled,
        onText: onText,
        onReasoning: onReasoning,
      );
      if (result.cancelled) {
        onNotice('（已停止）');
        return AiConversationOutcome(cancelled: true, usage: usage);
      }
      if (result.error != null) {
        return AiConversationOutcome(error: result.error, usage: usage);
      }
      final completion = result.completion!;
      usage = completion.usage;
      onUsage?.call(usage);
      if (isCancelled()) {
        onNotice('（已停止）');
        return AiConversationOutcome(cancelled: true, usage: usage);
      }

      if (!completion.hasToolCalls) {
        onAssistantMessage(
          AiChatMessage(
            id: newId(),
            role: AiRole.assistant,
            content: completion.content.trim().isEmpty
                ? '（模型没有返回内容）'
                : completion.content,
            createdAt: _clock(),
          ),
        );
        return AiConversationOutcome(usage: usage);
      }

      onAssistantMessage(
        AiChatMessage(
          id: newId(),
          role: AiRole.assistant,
          content: completion.content,
          toolCalls: completion.toolCalls,
          createdAt: _clock(),
        ),
      );
      onText('');
      onReasoning('');

      final toolNames = {for (final spec in tools) spec.name};
      var unavailableToolRequested = false;
      for (final call in completion.toolCalls) {
        onToolStarted(call);
        late final AiToolResult toolResult;
        if (!toolNames.contains(call.name)) {
          unavailableToolRequested = true;
          toolResult = AiToolResult.fail(
            '这个入口没有开放 ${call.name} 工具；请改用当前前端提供的 CLI 命令。',
          );
        } else {
          try {
            toolResult = await executeTool(call);
          } catch (_) {
            toolResult = const AiToolResult.fail('工具执行失败。');
          }
        }
        onToolFinished(call, toolResult);
        onToolMessage(
          AiChatMessage(
            id: newId(),
            role: AiRole.tool,
            content: toolResult.content,
            toolCallId: call.id,
            toolName: call.name,
            createdAt: _clock(),
          ),
        );
        if (isCancelled()) {
          onNotice('（已停止）');
          return AiConversationOutcome(cancelled: true, usage: usage);
        }
      }

      if (round == maxToolRounds) {
        onNotice('（已达工具调用轮次上限，先给你目前查到的结果）');
        return AiConversationOutcome(
          usage: usage,
          toolRoundLimitReached: true,
          unavailableToolRequested: unavailableToolRequested,
        );
      }
    }
    return AiConversationOutcome(usage: usage);
  }

  Future<({AiCompletion? completion, String? error, bool cancelled})> _request({
    required AiConfig config,
    required List<AiChatMessage> history,
    required AiChatMessage system,
    required List<AiToolSpec> tools,
    required bool Function() isCancelled,
    required void Function(String text) onText,
    required void Function(String text) onReasoning,
  }) async {
    var includeStreamOptions = true;
    var stream = config.stream && !_streamDisabled;
    var droppedTools = false;

    for (var attempt = 0; attempt < 4; attempt++) {
      onText('');
      onReasoning('');
      AiCompletion? done;
      AiErrorEvent? failure;
      final requestMessages = _trimHistory(system, history);
      await for (final event in client.chat(
        config: config,
        messages: requestMessages,
        tools: droppedTools ? const <AiToolSpec>[] : tools,
        stream: stream,
        includeStreamOptions: includeStreamOptions,
      )) {
        switch (event) {
          case AiTextEvent(:final text):
            onText(text);
          case AiReasoningEvent(:final text):
            onReasoning(text);
          case AiDoneEvent(:final completion):
            done = completion;
          case AiErrorEvent():
            failure = event;
        }
        if (isCancelled()) break;
      }
      if (done != null) return (completion: done, error: null, cancelled: false);
      if (isCancelled()) return (completion: null, error: null, cancelled: true);
      if (failure == null) {
        return (completion: null, error: '请求中断了，请重试。', cancelled: false);
      }
      if (failure.streamOptionsRejected && includeStreamOptions) {
        includeStreamOptions = false;
        continue;
      }
      if (failure.streamUnsupported && stream) {
        stream = false;
        _streamDisabled = true;
        continue;
      }
      if (failure.toolsUnsupported && !droppedTools) {
        droppedTools = true;
        _toolsDisabled = true;
        continue;
      }
      return (completion: null, error: failure.message, cancelled: false);
    }
    return (
      completion: null,
      error: '多次重试仍未成功，请检查配置或稍后再试。',
      cancelled: false,
    );
  }

  List<AiChatMessage> _trimHistory(
    AiChatMessage system,
    List<AiChatMessage> messages,
  ) {
    const maxTail = 40;
    final wire = AiChatMessage.wireFiltered(messages);
    if (wire.length <= maxTail) return [system, ...wire];
    var start = wire.length - maxTail;
    while (start > 0 && wire[start].role != AiRole.user) {
      start--;
    }
    while (start > 0 && wire[start].role == AiRole.tool) {
      start--;
    }
    return [system, ...wire.sublist(start)];
  }
}
