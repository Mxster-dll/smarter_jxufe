import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/data/ai_conversation_runner.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';

class _SequenceAdapter implements HttpClientAdapter {
  _SequenceAdapter(this.responses);

  final List<Map<String, Object?>> responses;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = responses.removeAt(0);
    return ResponseBody.fromString(jsonEncode(response), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('shared runner pairs tool calls and results before asking for final answer', () async {
    final adapter = _SequenceAdapter([
      {
        'choices': [
          {
            'message': {
              'role': 'assistant',
              'content': null,
              'tool_calls': [
                {
                  'id': 'call-1',
                  'type': 'function',
                  'function': {'name': 'sample_tool', 'arguments': '{"value":7}'},
                },
              ],
            },
            'finish_reason': 'tool_calls',
          },
        ],
      },
      {
        'choices': [
          {
            'message': {'role': 'assistant', 'content': '最终答案'},
            'finish_reason': 'stop',
          },
        ],
      },
    ]);
    final dio = Dio()..httpClientAdapter = adapter;
    final runner = AiConversationRunner(AiClient(dio));
    final history = <AiChatMessage>[
      AiChatMessage(
        id: 'user-1', role: AiRole.user, content: '请查询后回答',
        createdAt: DateTime.utc(2026),
      ),
    ];
    var executions = 0;
    var starts = 0;
    var finishes = 0;
    var sequence = 0;

    final outcome = await runner.runTurn(
      config: const AiConfig(
        id: 'test', name: 'test', presetId: 'custom',
        baseUrl: 'https://example.invalid/v1', model: 'test',
        apiKey: 'synthetic', stream: false,
      ),
      history: history,
      maxToolRounds: 1,
      cancellation: AiTurnCancellation(),
      availableTools: () => const [AiToolSpec(name: 'sample_tool', description: 'test tool')],
      buildDataPack: () async => '',
      buildSystemMessage: ({required toolsEnabled, required dataPack}) async =>
          AiChatMessage(
            id: 'system', role: AiRole.system,
            content: 'tools=$toolsEnabled $dataPack',
            createdAt: DateTime.utc(2026),
          ),
      executeTool: (call) async {
        executions++;
        expect(call.name, 'sample_tool');
        expect(call.args['value'], 7);
        return const AiToolResult.ok('工具结果');
      },
      onText: (_) {},
      onReasoning: (_) {},
      onToolStarted: (_) => starts++,
      onToolFinished: (_, result) {
        finishes++;
        expect(result.content, '工具结果');
      },
      onAssistantMessage: history.add,
      onToolMessage: history.add,
      onNotice: (_) {},
      newId: () => 'generated-${sequence++}',
    );

    expect(outcome.error, isNull);
    expect(outcome.toolRoundLimitReached, isFalse);
    expect(executions, 1);
    expect(starts, 1);
    expect(finishes, 1);
    expect(adapter.requests, hasLength(2));
    final secondBody = adapter.requests.last.data as Map;
    final wireMessages = secondBody['messages'] as List;
    expect(wireMessages.map((message) => message['role']),
        ['system', 'user', 'assistant', 'tool']);
    expect(wireMessages.last['tool_call_id'], 'call-1');
    expect(history.last.role, AiRole.assistant);
    expect(history.last.content, '最终答案');
  });
}
