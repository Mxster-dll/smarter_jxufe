import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  test('window status keeps unknown visibility distinct from visible or hidden', () async {
    final data = await Directory.systemTemp.createTemp('sjxufe-window-visibility-');
    addTearDown(() => data.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: data.path);
    addTearDown(kernel.close);
    var window = <String, Object?>{};
    final host = await DesktopThemeHost.start(kernel, controlWindow: (action) async {
      expect(action, isNull);
      return window;
    });
    expect(host, isNotNull);
    addTearDown(host!.close);

    for (final (visible, minimized, maximized, label) in [
      (null, false, false, '可见性未知'),
      (null, true, false, '最小化（可见性未知）'),
      (null, false, true, '最大化（可见性未知）'),
      (true, false, false, '普通窗口'),
      (false, false, false, '隐藏'),
    ]) {
      window = {
        'active': false,
        'minimized': minimized,
        'maximized': maximized,
        if (visible != null) 'visible': visible,
      };
      final result = await SettingsCommand().run(CliRunContext(
        kernel: kernel,
        options: parseCliArgs(['settings', 'window', 'status']),
        verbose: false,
        diagnostics: StringBuffer(),
      ));
      expect(result.human, contains(label));
      expect(result.data.containsKey('visible'), visible != null);
      expect(result.data['visible'], visible);
    }
  }, skip: !Platform.isWindows);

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
