import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  final time = DateTime.utc(2026, 1, 1);
  final kernel = _HistoryKernel([
    AiChatMessage(id: 'q', role: AiRole.user, content: '提问', createdAt: time),
    AiChatMessage(
      id: 'tool',
      role: AiRole.tool,
      content: '内部工具结果',
      createdAt: time,
    ),
    AiChatMessage(
      id: 'a',
      role: AiRole.assistant,
      content: '**回答**\n第二行',
      createdAt: time,
    ),
  ]);

  Future<CliCommandResult> run(String index) => AiCommand().run(
    CliRunContext(
      kernel: kernel,
      options: CliOptions(
        positionals: ['ai', 'history', index],
        flags: const {'guest': 'true', 'cached': 'true', 'human': 'true'},
      ),
      verbose: false,
      diagnostics: StringBuffer(),
    ),
  );

  test('history selects one visible message and preserves its Markdown', () async {
    expect((await run('1')).human, '提问');
    final answer = await run('2');
    expect(answer.human, '**回答**\n第二行');
    expect(answer.data, {
      'scope': 'guest',
      'messages': [
        {
          'role': 'assistant',
          'content': '**回答**\n第二行',
          'createdAt': time.toIso8601String(),
          'isError': false,
        },
      ],
    });
  });

  test('history rejects invalid and out-of-range message numbers', () async {
    for (final index in ['0', '-1', 'abc']) {
      await expectLater(run(index), throwsA(isA<CliUsageException>()));
    }
    await expectLater(
      run('3'),
      throwsA(
        isA<CliException>().having(
          (error) => error.code,
          'code',
          CliErrorCode.unavailable,
        ),
      ),
    );
  });
}

class _HistoryKernel extends Fake implements AppKernel {
  _HistoryKernel(this.messages);

  final List<AiChatMessage> messages;

  @override
  Future<List<AiChatMessage>> aiChatHistory(String account) async {
    expect(account, isEmpty);
    return messages;
  }
}
