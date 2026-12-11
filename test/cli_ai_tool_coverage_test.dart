import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/ai/tools/tool_registry.dart';

void main() {
  test('shared AI tools accept the named GUI query arguments', () {
    final guiSpecs = {for (final tool in kAllAiTools) tool.spec.name: tool.spec};
    for (final command in defaultCliCommands()) {
      for (final descriptor in command.aiToolDescriptors) {
        final cli = descriptor.spec;
        final gui = guiSpecs[cli.name];
        if (gui == null) continue;
        final guiArgs = gui.parameters['properties'] as Map? ?? const {};
        final cliArgs = cli.parameters['properties'] as Map? ?? const {};
        for (final key in guiArgs.keys) {
          expect(cliArgs, contains(key), reason: '${cli.name}.$key');
          expect(cliArgs[key]['type'], guiArgs[key]['type'],
              reason: '${cli.name}.$key type');
        }
      }
    }
  });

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
