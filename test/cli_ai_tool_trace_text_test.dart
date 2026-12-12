import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/cli/commands/rules_commands.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _Kernel implements AppKernel {
  @override
  final aiClient = _SyntheticClient();

  @override
  Future<AiSettings> aiSettings() async => const AiSettings(
    activeId: 'synthetic',
    profiles: [
      AiConfig(
        id: 'synthetic',
        name: 'Synthetic',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid/v1',
        apiKey: 'synthetic-key',
        model: 'synthetic-model',
        includeSnapshot: false,
      ),
    ],
  );

  @override
  Future<RulesCatalog> rulesCatalog({
    String? assetsDirOverride,
    Future<String> Function(String)? assetReader,
  }) async => const RulesCatalog(groups: [], docs: []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SyntheticClient extends AiClient {
  _SyntheticClient() : super(Dio());

  @override
  Stream<AiChatEvent> chat({
    required AiConfig config,
    required List<AiChatMessage> messages,
    List<AiToolSpec> tools = const [],
    bool? stream,
    bool includeStreamOptions = true,
    String? modelOverride,
    CancelToken? cancelToken,
  }) async* {
    if (messages.any((message) => message.role == AiRole.tool)) {
      yield const AiDoneEvent(AiCompletion(content: '合成回复'));
    } else {
      yield const AiDoneEvent(
        AiCompletion(
          toolCalls: [
            AiToolCall(
              id: 'success',
              name: 'search_rules',
              arguments: '{"query":"示例"}',
            ),
            AiToolCall(id: 'failure', name: 'search_rules', arguments: '{}'),
          ],
        ),
      );
    }
  }
}

void main() {
  test(
    'human chat shows both tool results without changing the JSON reply',
    () async {
      final command = AiCommand();
      final result = await command.run(
        CliRunContext(
          kernel: _Kernel(),
          commandRegistry: [command, RulesCommand()],
          options: CliOptions(
            flags: const {'guest': 'true'},
            positionals: const ['ai', 'chat', '合成提问'],
          ),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      );
      final traces = result.data['toolTraces'] as List<Map<String, Object?>>;
      expect(traces.map((trace) => trace['ok']), [true, false]);
      expect(result.data['reply'], '合成回复');
      expect(result.human, contains('工具执行成功：检索规章制度\n工具执行失败：检索规章制度'));
    },
  );
}
