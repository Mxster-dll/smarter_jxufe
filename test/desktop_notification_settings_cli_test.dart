import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  test(
    'notification settings use the running Windows host',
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
        'sjxufe-notification-ipc-',
      );
      addTearDown(() => sandbox.delete(recursive: true));
      final localAppData = p.join(sandbox.path, 'local');
      final snapshot = p.join(sandbox.path, 'sjxufe.dill');
      final build = await Process.run(
        dart,
        ['compile', 'kernel', '-o', snapshot, 'bin/sjxufe.dart'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(build.exitCode, 0, reason: '${build.stdout}\n${build.stderr}');

      final kernel = await AppKernel.open(
        dataDir: p.join(sandbox.path, 'data'),
      );
      addTearDown(kernel.close);
      // Keep the preference boxes open in the host process.
      await kernel.alertPreferences();
      await kernel.chaoxingNoticePushConfig();
      final calls = <Object>[];
      final host = await DesktopThemeHost.start(
        kernel,
        localAppData: localAppData,
        syncNotificationSettings: (kernel, {required alerts}) async {
          calls.add(
            alerts
                ? (await kernel.alertPreferences()).gradeEnabled
                : (await kernel.chaoxingNoticePushConfig()).enabled
                ? 'on'
                : 'off',
          );
          return alerts;
        },
        checkAlerts: () async {
          calls.add('alerts check');
          return null;
        },
        checkNoticePush: () async {
          calls.add('notice check');
          return null;
        },
      );
      expect(host, isNotNull);
      addTearDown(host!.close);

      Future<Map> run(List<String> args, {int exitCode = 0}) async {
        final result = await Process.run(
          dart,
          [snapshot, ...args, '--data-dir', kernel.dataDir],
          environment: {'LOCALAPPDATA': localAppData},
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(
          result.exitCode,
          exitCode,
          reason: '${args.join(' ')}\n${result.stdout}\n${result.stderr}',
        );
        return jsonDecode(result.stdout as String) as Map;
      }

      final alerts = await run([
        'settings',
        'set',
        'alerts_grade_enabled',
        'true',
      ]);
      expect(alerts['meta'], containsPair('notificationReady', true));
      final notice = await run([
        'settings',
        'set',
        'chaoxing_notice_push_enabled',
        'true',
      ]);
      expect(notice['meta'], containsPair('notificationReady', false));
      await run([
        'settings',
        'set',
        'alerts_grade_enabled',
        'invalid',
      ], exitCode: 2);
      await run([
        'settings',
        'set',
        'chaoxing_notice_push_enabled',
        'false',
        '--cached',
      ], exitCode: 2);
      for (final command in ['alerts-status', 'notice-push-status']) {
        final status = await run(['settings', command, '--cached']);
        expect(status['meta'], containsPair('desktopHost', true));
        expect(status['data'], containsPair('enabled', true));
      }
      await run(['settings', 'set', 'chaoxing_notice_push_enabled', 'false']);
      expect(calls, [true, 'on', 'off']);
      await host.close();

      final unconfiguredHost = await DesktopThemeHost.start(
        kernel,
        localAppData: localAppData,
      );
      expect(unconfiguredHost, isNotNull);
      addTearDown(unconfiguredHost!.close);
      final rejected = await run([
        'settings',
        'set',
        'alerts_grade_enabled',
        'false',
      ], exitCode: 6);
      expect(rejected['error']['message'], contains('未接入通知排程'));
      expect((await kernel.alertPreferences()).gradeEnabled, isTrue);
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
