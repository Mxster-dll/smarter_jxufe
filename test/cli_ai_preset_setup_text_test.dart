import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _UnusedKernel extends Fake implements AppKernel {}

void main() {
  test(
    'offline AI preset text shows the editor defaults and setup notes',
    () async {
      final result = await AiCommand().run(
        CliRunContext(
          kernel: _UnusedKernel(),
          options: CliOptions(
            flags: const {'cached': 'true', 'human': 'true'},
            positionals: const ['ai', 'presets'],
          ),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      );

      final deepseek = aiPresetOf('deepseek');
      final custom = aiPresetOf('custom');
      final lines = result.human!.split('\n');
      expect(
        lines,
        containsAllInOrder([
          '${deepseek.id}  ${deepseek.name}',
          '  接口地址：${deepseek.baseUrl}',
          '  默认模型：${deepseek.defaultModel}',
          '  ${deepseek.note}',
        ]),
      );
      expect(lines.sublist(lines.indexOf('${custom.id}  ${custom.name}')), [
        '${custom.id}  ${custom.name}',
        '  ${custom.note}',
      ]);
    },
  );
}
