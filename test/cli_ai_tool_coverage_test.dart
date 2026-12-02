import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/ai/tools/tool_registry.dart';

void main() {
  test(
    'every GUI AI domain tool has a CLI counterpart or an explicit UI-only reason',
    () {
      final guiTools = {for (final tool in kAllAiTools) tool.spec.name};
      final cliTools = {
        for (final command in defaultCliCommands())
          for (final descriptor in command.aiToolDescriptors)
            descriptor.spec.name,
      };

      expect(
        guiTools.difference(cliTools),
        {'update_app_setting', 'open_page'},
        reason:
            'Setting mutations require the GUI confirmation flow; page navigation is presentation-only.',
      );
      expect(
        cliTools.difference(guiTools),
        isEmpty,
        reason: 'CLI must not advertise AI tools that the GUI does not define.',
      );
    },
  );
}
