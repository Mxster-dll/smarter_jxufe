import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  test(
    'tray commands follow the current native menu after a window operation',
    () async {
      final data = await Directory.systemTemp.createTemp(
        'sjxufe-tray-discovery-',
      );
      addTearDown(() => data.delete(recursive: true));
      final kernel = await AppKernel.open(dataDir: data.path);
      addTearDown(kernel.close);

      final calls = <String?>[];
      var visible = true;
      var minimized = true;
      var active = false;
      var menuAvailable = true;
      Map<String, Object?> menuItem(String id, bool enabled) => {
        'id': id,
        'label': id,
        'enabled': enabled,
        'default': id == 'show',
      };
      final host = await DesktopThemeHost.start(
        kernel,
        controlWindow: (action) async {
          calls.add(action);
          if (action == 'hide') visible = false;
          return {
            'visible': visible,
            'minimized': minimized,
            'maximized': false,
            'active': active,
            if (menuAvailable)
              'trayMenu': [
                menuItem('show', !visible),
                menuItem('hide', visible),
                menuItem('future-command', true),
                menuItem('quit', true),
              ],
          };
        },
      );
      addTearDown(host!.close);

      Future<CliCommandResult> run(List<String> argv) => SettingsCommand().run(
        CliRunContext(
          kernel: kernel,
          options: parseCliArgs(argv),
          verbose: false,
          diagnostics: StringBuffer(),
        ),
      );

      const statusArgv = ['settings', 'window', 'status'];
      const hideArgv = ['settings', 'window', 'hide'];
      const showArgv = ['settings', 'window', 'show'];
      const quitArgv = ['settings', 'window', 'quit', '--force'];
      final initial = await run(statusArgv);
      expect(initial.data['minimized'], isTrue);
      expect(initial.human, contains('窗口活动：否'));
      expect(initial.data['trayArgv'], [hideArgv, quitArgv]);
      expect(initial.human, contains('sjxufe settings window hide'));
      expect(initial.human, contains('sjxufe settings window quit --force'));
      expect(initial.human, isNot(contains('sjxufe settings window show')));

      final hidden = await run(
        (initial.data['trayArgv'] as List<List<String>>).first,
      );
      expect(hidden.data['visible'], isFalse);
      expect(hidden.data['trayArgv'], [showArgv, quitArgv]);

      minimized = false;
      final refreshed = await run(statusArgv);
      expect(refreshed.data['visible'], isFalse);
      expect(refreshed.data['minimized'], isFalse);
      expect(refreshed.data['trayArgv'], [showArgv, quitArgv]);
      expect(refreshed.data.containsKey('executionConfirmed'), isFalse);

      active = true;
      expect((await run(statusArgv)).human, contains('窗口活动：是'));

      menuAvailable = false;
      expect((await run(statusArgv)).data.containsKey('trayArgv'), isFalse);
      expect(calls, [null, 'hide', null, null, null]);
    },
    skip: !Platform.isWindows,
  );
}
