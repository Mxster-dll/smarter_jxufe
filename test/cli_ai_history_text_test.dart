import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('offline AI history renders visible messages and keeps tool data private', () async {
    final time = DateTime.utc(2026, 1, 1);
    AiChatMessage message(AiRole role, String content, {bool isError = false}) =>
        AiChatMessage(id: role.wire, role: role, content: content,
          createdAt: time, isError: isError);

    final result = await _history([
      message(AiRole.user, '示例问题'),
      message(AiRole.tool, '合成内部工具结果'),
      message(AiRole.assistant, '示例回复\n第二行'),
      message(AiRole.assistant, '本机提示', isError: true),
    ]);
    expect(result.human, '本机 AI 对话 · 游客\n\n你\n示例问题\n\n助手\n'
        '示例回复\n第二行\n\n提示\n本机提示');
    expect(result.data['messages'], [
      for (final (role, content, isError) in [
        ('user', '示例问题', false),
        ('assistant', '示例回复\n第二行', false),
        ('assistant', '本机提示', true),
      ])
        {'role': role, 'content': content, 'createdAt': time.toIso8601String(),
          'isError': isError},
    ]);
  });

  test('offline AI history describes an empty guest transcript', () async {
    final result = await _history([]);
    expect(result.human, '本机 AI 对话 · 游客\n暂无对话记录。');
    expect(result.data, {'scope': 'guest', 'messages': []});
  });
}

Future<CliCommandResult> _history(List<AiChatMessage> messages) =>
    AiCommand().run(CliRunContext(
      kernel: _HistoryKernel(messages),
      options: CliOptions(
        positionals: ['ai', 'history'],
        flags: {'guest': 'true', 'cached': 'true', 'human': 'true'},
      ),
      verbose: false,
      diagnostics: StringBuffer(),
    ));

class _HistoryKernel extends Fake implements AppKernel {
  _HistoryKernel(this.messages);

  final List<AiChatMessage> messages;

  @override
  Future<List<AiChatMessage>> aiChatHistory(String account) async {
    expect(account, isEmpty);
    return messages;
  }
}
