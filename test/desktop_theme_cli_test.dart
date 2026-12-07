import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/design/theme_accent.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'CLI settings update the running GUI and require native tray confirmation',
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

      bool? nativeCloseToTray;
      var acknowledgeTray = true;
      var acceptNotification = true;
      final notifications = <Map>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        DesktopTrayBridge.channel,
        (call) async {
          if (call.method == 'notify') {
            notifications.add(call.arguments as Map);
            return acceptNotification;
          }
          expect(call.method, 'setCloseToTray');
          if (!acknowledgeTray) return null;
          return nativeCloseToTray = (call.arguments as Map)['enabled'] as bool;
        },
      );
      addTearDown(() =>
          messenger.setMockMethodCallHandler(DesktopTrayBridge.channel, null));
      final window = WindowBarPrefsStore(
        applyCloseToTray: (enabled) =>
            DesktopTrayBridge.setCloseToTray(enabled: enabled),
      );
      addTearDown(window.dispose);
      await window.ensureLoaded();
      expect(await window.syncCloseToTray(window.closeToTray), isTrue);
      expect(nativeCloseToTray, isTrue);

      final host = await DesktopThemeHost.start(
        kernel,
        localAppData: sandbox.path,
        applyCloseToTray: window.syncCloseToTray,
        testPresenters: {
          DesktopTestNotification.alerts: AlertsDesktopRuntime.presentTestOnWindows,
          DesktopTestNotification.noticePush:
              ChaoxingNoticePushDesktopRuntime.presentTestOnWindows,
        },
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

      final style = await cli(['set', 'window_buttons_style', 'mac']);
      expect((style['meta'] as Map)['desktopHost'], isTrue);
      expect(window.style, WindowButtonsStyle.mac);
      expect(window.buttonsOnLeft, isTrue);
      await cli(['set', 'window_swap_sides', 'true']);
      expect(window.buttonsOnLeft, isFalse);

      final tray = await cli(['set', 'window_close_to_tray', 'false']);
      expect((tray['meta'] as Map)['desktopHost'], isTrue);
      expect(((tray['data'] as Map)['windowBar'] as Map)['closeToTray'], isFalse);
      expect(window.closeToTray, isFalse);
      expect(nativeCloseToTray, isFalse);

      acknowledgeTray = false;
      final failedTray = await cli(
        ['set', 'window_close_to_tray', 'true'], code: 6,
      );
      expect((failedTray['error'] as Map)['code'], 'unavailable');
      expect(nativeCloseToTray, isFalse);
      acknowledgeTray = true;
      await cli(['set', 'window_close_to_tray', 'true']);
      expect(nativeCloseToTray, isTrue);

      // The switch in the GUI uses the same live native synchronization.
      await window.saveCloseToTray(false);
      expect(nativeCloseToTray, isFalse);

      final live = await cli(['show', '--cached']);
      expect((live['meta'] as Map)['desktopHost'], isTrue);
      expect(live['data'], await kernel.appSettingsSnapshot());

      final preview = await cli(['alerts-test-preview']);
      expect(notifications, isEmpty);
      final cachedSend = await cli(['alerts-test-send', '--cached'], code: 2);
      expect((cachedSend['error'] as Map)['code'], 'usage');
      expect(notifications, isEmpty);
      final sent = await cli(['alerts-test-send']);
      expect(sent['data'], {'accepted': true, 'deliveryConfirmed': false});
      expect(notifications.single, {
        'title': (preview['data'] as Map)['title'],
        'body': (preview['data'] as Map)['body'],
      });
      acceptNotification = false;
      final rejected = await cli(['alerts-test-send'], code: 6);
      expect((rejected['error'] as Map)['code'], 'unavailable');
      expect(notifications, hasLength(2));
      expect(await kernel.appSettingsSnapshot(), live['data']);

      final noticePreview = await cli(['notice-push-test-preview', '--cached']);
      final cachedNotice = await cli(
        ['notice-push-test-send', '--cached'], code: 2,
      );
      expect((cachedNotice['error'] as Map)['code'], 'usage');
      expect(notifications, hasLength(2));
      acceptNotification = true;
      final notice = await cli(['notice-push-test-send']);
      expect(notice['data'], {'accepted': true, 'deliveryConfirmed': false});
      expect(notifications, hasLength(3));
      final previews = (noticePreview['data'] as Map)['notifications'] as Map;
      expect(notifications.last, previews['windows']);
      expect(await kernel.appSettingsSnapshot(), live['data']);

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
      expect(((persisted['data'] as Map)['windowBar'] as Map)['closeToTray'], isFalse);

      final noHost = await cli(['alerts-test-send'], code: 6);
      expect((noHost['error'] as Map)['code'], 'unavailable');
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
