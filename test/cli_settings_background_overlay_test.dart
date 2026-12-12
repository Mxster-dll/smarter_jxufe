import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('settings show reports the theme-specific background overlay', () async {
    final data = await Directory.systemTemp.createTemp('sjxufe-overlay-');
    addTearDown(() => data.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
    final cmd = SettingsCommand();

    Future<CliCommandResult> show() => cmd.run(
      CliRunContext(
        kernel: kernel,
        options: CliOptions(
          flags: const {'cached': 'true'},
          positionals: const ['settings', 'show'],
        ),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    for (final (mode, expected) in [
      ('light', '85%（默认）'),
      ('dark', '88%（默认）'),
      ('system', '浅色 85%，深色 88%（默认）'),
    ]) {
      await kernel.updateAppSetting('theme_mode', mode);
      final result = await show();
      expect(result.human, contains('遮罩 $expected，'));
      expect(result.data['background'], containsPair('overlayAlpha', null));
    }

    await kernel.updateAppSetting('background_overlay_alpha', '0.85');
    expect((await show()).human, contains('遮罩 85%，'));
  });
}
