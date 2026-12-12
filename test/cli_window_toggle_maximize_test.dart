import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  test('window toggle dispatches once and confirms the observed target', () async {
    final data = await Directory.systemTemp.createTemp('sjxufe-window-toggle-');
    addTearDown(() => data.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
    final actions = <String?>[];
    var maximized = false;
    var apply = true;
    String? blocked;
    final host = await DesktopThemeHost.start(
      kernel,
      controlWindow: (action) async {
        actions.add(action);
        final target = !maximized;
        if (apply && blocked == null) maximized = target;
        return {
          if (blocked == null) 'targetMaximized': target,
          if (blocked != null) 'toggleUnavailable': blocked,
          'maximized': maximized,
          'minimized': blocked == 'minimized',
          'active': false,
          'visible': blocked != 'hidden',
        };
      },
    );
    expect(host, isNotNull);
    addTearDown(host!.close);

    Future<CliCommandResult> toggle() => SettingsCommand().run(
      CliRunContext(
        kernel: kernel,
        options: CliOptions(
          flags: const {},
          positionals: const ['settings', 'window', 'toggle-maximize'],
        ),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    for (final target in [true, false]) {
      final result = await toggle();
      expect(result.data['targetMaximized'], target);
      expect(result.data['maximized'], target);
      expect(result.data['executionConfirmed'], isTrue);
    }
    apply = false;
    final result = await toggle();
    expect(result.data['targetMaximized'], isTrue);
    expect(result.data['maximized'], isFalse);
    expect(result.data['executionConfirmed'], isFalse);
    apply = true;
    for (final (reason, startingMaximized) in [
      ('minimized', false),
      ('hidden', true),
    ]) {
      blocked = reason;
      maximized = startingMaximized;
      await expectLater(
        toggle(),
        throwsA(isA<CliException>()
            .having((error) => error.code, 'code', CliErrorCode.unavailable)
            .having((error) => error.details, 'details', {'reason': reason})),
      );
      expect(maximized, startingMaximized);
    }
    expect(actions, List.filled(5, 'toggle-maximize'));
  }, skip: !Platform.isWindows);
}
