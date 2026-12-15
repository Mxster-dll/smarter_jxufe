import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/cli/commands/grades_commands.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _config = AiConfig(
  id: 'demo',
  name: '示例',
  presetId: 'custom',
  model: 'demo',
  baseUrl: 'https://example.invalid/v1',
  apiKey: 'synthetic-probe-key',
  useTools: true,
  includeSnapshot: false,
);

void main() {
  final ai = AiCommand();
  late _Client client;
  setUp(() => client = _Client());

  Future<CliCommandResult> run(List<String> args) => ai.run(
    CliRunContext(
      kernel: _Kernel(client),
      options: CliOptions(positionals: ['ai', ...args], flags: const {}),
      verbose: false,
      diagnostics: StringBuffer(),
      commandRegistry: [ai, _Grades()],
    ),
  );

  test(
    'matched chat page gives a usable desktop target in human mode',
    () async {
      client.call = const AiToolCall(
        id: 'page',
        name: 'open_page',
        arguments: '{"page":"成绩"}',
      );
      final result = await run(['chat', '打开成绩']);
      expect(result.data['pageHints'], [containsPair('serviceId', 'grade')]);
      expect(
        result.human,
        contains('settings window history open-service grade'),
      );
    },
  );

  test(
    'weighted grade average uses only matching numeric positive-credit rows',
    () async {
      client.call = const AiToolCall(
        id: 'grades',
        name: 'get_grades',
        arguments: '{"course":"数学","semester":"251"}',
      );
      await run(['chat', '查成绩']);
      final projected = jsonDecode(client.toolResult!);
      expect(projected['count'], 4);
      expect(projected['summary'], {'courses': 4, 'weightedAverage': 85});
    },
  );

  test('no matched grades produce a null weighted average', () async {
    client.call = const AiToolCall(
      id: 'grades',
      name: 'get_grades',
      arguments: '{"course":"未开设"}',
    );
    await run(['chat', '查成绩']);
    final projected = jsonDecode(client.toolResult!);
    expect(projected['count'], 0);
    expect(projected['summary'], {'courses': 0, 'weightedAverage': null});
  });

  for (final (message, reason) in [
    ('API Key 无效或已过期：${_config.apiKey}', 'credentials'),
    ('接口地址不对（多数端点需要带 /v1，或模型名不存在）：${_config.baseUrl}', 'endpoint'),
    ('触发限流或额度用尽，稍后再试：${_config.baseUrl}', 'quota'),
    ('服务端错误（503），稍后再试：${_config.apiKey}', 'provider'),
    ('等待响应超时：模型长时间没有返回。', 'timeout'),
    ('连不上服务器：${_config.baseUrl}', 'unreachable'),
    ('证书校验失败。', 'certificate'),
    ('请求失败：${_config.apiKey}', 'unknown'),
  ]) {
    test('probe identifies $reason without exposing raw diagnostics', () async {
      client.probe = AiConnectionTest(false, message);
      await expectLater(
        run(['test']),
        throwsA(
          isA<CliException>()
              .having((error) => error.code, 'code', CliErrorCode.network)
              .having((error) => error.details, 'details', {
                'probeFailure': reason,
              })
              .having(
                (error) => '${error.message} ${error.hint} ${error.details}',
                'safe output',
                allOf(
                  isNot(contains(_config.apiKey)),
                  isNot(contains(_config.baseUrl)),
                ),
              ),
        ),
      );
    });
  }
}

class _Kernel extends Fake implements AppKernel {
  _Kernel(this.aiClient);

  @override
  final AiClient aiClient;

  @override
  Future<AiSettings> aiSettings() async =>
      AiSettings(profiles: const [_config], activeId: _config.id);

  @override
  Future<String> resolveAccount({String? explicit}) async =>
      'synthetic-account';

  @override
  Future<Account?> savedAccount(String account) async => Account(
    cardNumber: account,
    password: 'synthetic-password',
    displayName: '示例',
  );
}

class _Client extends Fake implements AiClient {
  late AiToolCall call;
  late AiConnectionTest probe;
  String? toolResult;

  @override
  Future<AiConnectionTest> testConnection(AiConfig config) async => probe;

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
    final results = messages.where((message) => message.role == AiRole.tool);
    if (results.isEmpty) {
      yield AiDoneEvent(AiCompletion(toolCalls: [call]));
    } else {
      toolResult = results.last.content;
      yield const AiDoneEvent(AiCompletion(content: '已查询'));
    }
  }
}

class _Grades extends GradesCommand {
  @override
  Future<CliCommandResult> run(CliRunContext context) async {
    expect(context.offline, isTrue);
    return CliCommandResult({
      'summary': {'weightedAverage': 93, 'courses': 6},
      'courses': [
        {'courseName': '数学甲', 'semester': '251', 'score': '100', 'credit': '1'},
        {'courseName': '数学乙', 'semester': '251', 'score': '80', 'credit': '3'},
        {'courseName': '数学丙', 'semester': '251', 'score': '通过', 'credit': '2'},
        {'courseName': '数学丁', 'semester': '251', 'score': '50', 'credit': '0'},
        {'courseName': '英语', 'semester': '251', 'score': '98', 'credit': '8'},
        {'courseName': '数学戊', 'semester': '252', 'score': '99', 'credit': '8'},
      ],
    });
  }
}
