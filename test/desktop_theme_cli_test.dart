import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/design/theme_accent.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  test(
    'CLI theme writes are observed by the still-running desktop GUI',
    () async {
      final config = File('.dart_tool/package_config.json').absolute;
      final packages =
          (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
      final flutterTest = packages.cast<Map>().singleWhere(
        (package) => package['name'] == 'flutter_test',
      );
      final flutter = Directory.fromUri(
        config.uri.resolve(flutterTest['rootUri'] as String),
      ).parent.parent.path;
      final dart = p.join(
        flutter,
        'bin',
        'cache',
        'dart-sdk',
        'bin',
        'dart.exe',
      );

      final sandbox = await Directory.systemTemp.createTemp(
        'sjxufe-theme-test-',
      );
      addTearDown(() => sandbox.delete(recursive: true));
      final kernel = await AppKernel.open(
        dataDir: p.join(sandbox.path, 'data'),
      );
      addTearDown(kernel.close);
      await kernel.updateAppSetting('theme_mode', 'light');
      final store = ThemeModeStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.mode, ThemeMode.light);

      final host = await DesktopThemeHost.start(
        kernel,
        localAppData: sandbox.path,
      );
      expect(host, isNotNull);
      addTearDown(host!.close);

      final sawDark = Completer<void>();
      store.addListener(() {
        if (store.mode == ThemeMode.dark && !sawDark.isCompleted) {
          sawDark.complete();
        }
      });
      Future<Map> cli(
        List<String> args, {
        int code = 0,
        String? dataDir,
      }) async {
        final result = await Process.run(
          dart,
          [
            'bin/sjxufe.dart',
            'settings',
            ...args,
            '--data-dir',
            dataDir ?? kernel.dataDir,
            '--json',
          ],
          environment: {'LOCALAPPDATA': sandbox.path},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(
          result.exitCode,
          code,
          reason: [result.stdout, result.stderr].join('\n'),
        );
        expect(result.stderr, isEmpty);
        return jsonDecode(result.stdout as String) as Map;
      }

      final envelope = await cli(['set', 'theme_mode', 'dark']);
      expect(envelope['ok'], isTrue);
      expect((envelope['data'] as Map)['themeMode'], 'dark');
      expect((envelope['meta'] as Map)['desktopHost'], isTrue);
      await sawDark.future.timeout(const Duration(seconds: 2));

      final accent = await cli(['set', 'theme_accent', 'purple']);
      expect((accent['data'] as Map)['themeAccent'], 'purple');
      expect(store.accent, ThemeAccent.purple);

      final live = await cli(['show', '--cached']);
      expect((live['meta'] as Map)['desktopHost'], isTrue);
      expect(live['data'], await kernel.appSettingsSnapshot());

      final invalid = await cli(['set', 'theme_mode', 'unknown'], code: 2);
      expect((invalid['error'] as Map)['code'], 'usage');
      expect(store.mode, ThemeMode.dark);

      final isolated = await cli([
        'set',
        'theme_mode',
        'light',
      ], dataDir: p.join(sandbox.path, 'isolated'));
      expect((isolated['data'] as Map)['themeMode'], 'light');
      expect((isolated['meta'] as Map)['desktopHost'], isNull);
      expect(store.mode, ThemeMode.dark);

      await host.close();
      await kernel.close();
      final persisted = await cli(['show', '--cached']);
      expect((persisted['meta'] as Map)['desktopHost'], isNull);
      expect((persisted['data'] as Map)['themeMode'], 'dark');
      expect((persisted['data'] as Map)['themeAccent'], 'purple');
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
