import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/settings_commands.dart';
import 'package:smarter_jxufe/core/window/window_chrome.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

void main() {
  final platform =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  group('Windows desktop window geometry', () {
    late AppKernel kernel;
    late List<MethodCall> calls;
    late bool legacy, confirmResize, dropReply;
    late String? rejection;
    late Map<String, num> clientSize;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final data = await Directory.systemTemp.createTemp(
        'sjxufe-window-geometry-',
      );
      addTearDown(() => data.delete(recursive: true));
      kernel = await AppKernel.open(dataDir: data.path);
      addTearDown(kernel.close);
      calls = [];
      legacy = false;
      confirmResize = true;
      dropReply = false;
      rejection = null;
      clientSize = {'width': 720.8, 'height': 480};
      platform.setMockMethodCallHandler(kWindowChromeChannel, (call) async {
        calls.add(call);
        expect(call.method, 'controlWindow');
        final args = call.arguments as Map?;
        final resizing = args?['action'] == 'resize';
        if (resizing && dropReply) return null;
        if (resizing && rejection == null && confirmResize) {
          clientSize = {
            'width': args!['width'] + 0.2,
            'height': args['height'],
          };
        }
        return {
          'accepted': !resizing || rejection == null,
          if (resizing)
            'executionConfirmed': rejection == null && confirmResize,
          if (resizing && rejection != null) 'reason': rejection,
          'state': {
            'visible': rejection != 'hidden',
            'minimized': rejection == 'minimized',
            'maximized': rejection == 'maximized',
            'active': false,
            if (!legacy) 'resizeSupported': true,
            if (!legacy) 'clientSize': clientSize,
          },
        };
      });
      addTearDown(
        () => platform.setMockMethodCallHandler(kWindowChromeChannel, null),
      );
      final host = await DesktopThemeHost.start(
        kernel,
        controlWindow: controlDesktopWindow,
        resizeWindow: resizeDesktopWindow,
      );
      expect(host, isNotNull);
      addTearDown(host!.close);
    });

    Future<CliCommandResult> run(List<String> args) => SettingsCommand().run(
      CliRunContext(
        kernel: kernel,
        options: parseCliArgs(['settings', 'window', ...args]),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    test(
      'reads fresh logical dimensions and returns the measured resize',
      () async {
        final initial = await run(['status']);
        expect(initial.data['clientSize'], clientSize);
        expect(initial.human, contains('720.80 × 480 逻辑像素'));

        final resized = await run(['resize', '801', '500']);
        expect(calls.last.arguments, {
          'action': 'resize',
          'width': 801,
          'height': 500,
        });
        expect(resized.data['requestedClientSize'], {
          'width': 801,
          'height': 500,
        });
        expect(resized.data['clientSize'], {'width': 801.2, 'height': 500});
        expect(resized.data['accepted'], isTrue);
        expect(resized.data['executionConfirmed'], isTrue);

        clientSize = {'width': 910, 'height': 640};
        final latest = await run(['status']);
        expect(latest.data['clientSize'], clientSize);
        expect(latest.data.containsKey('executionConfirmed'), isFalse);
      },
    );

    test('keeps legacy status and rejects resize before dispatch', () async {
      legacy = true;
      final status = await run(['status']);
      expect(status.data.containsKey('clientSize'), isFalse);
      expect(status.data['visible'], isTrue);
      await expectLater(
        run(['resize', '800', '600']),
        throwsA(
          isA<CliException>()
              .having((error) => error.code, 'code', CliErrorCode.unavailable)
              .having(
                (error) => error.details?['reason'],
                'reason',
                'resize_unsupported',
              ),
        ),
      );
      expect(calls.map((call) => call.arguments), [null, null]);
    });

    test('rejects invalid sizes before contacting the host', () async {
      final aboveNativeLimit = (DesktopThemeHost.maxWindowDimension + 1)
          .toString();
      for (final size in [
        ['199', '500'],
        ['800', '139'],
        [aboveNativeLimit, '600'],
        ['800', aboveNativeLimit],
        ['800.5', '600'],
        ['800', '0x258'],
        ['800'],
      ]) {
        await expectLater(
          run(['resize', ...size]),
          throwsA(isA<CliUsageException>()),
        );
      }
      expect(calls, isEmpty);
    });

    test(
      'reports explicit native rejections and unconfirmed changes',
      () async {
        for (final reason in [
          'hidden',
          'minimized',
          'maximized',
          'resize_failed',
          'invalid_size',
        ]) {
          rejection = reason;
          await expectLater(
            run(['resize', '800', '600']),
            throwsA(
              isA<CliException>()
                  .having(
                    (error) => error.code,
                    'code',
                    CliErrorCode.unavailable,
                  )
                  .having(
                    (error) => error.details?['reason'],
                    'reason',
                    reason,
                  ),
            ),
          );
        }
        rejection = null;
        confirmResize = false;
        final resized = await run(['resize', '7680', '140']);
        expect(calls.last.arguments, {
          'action': 'resize',
          'width': 7680,
          'height': 140,
        });
        expect(resized.data['accepted'], isTrue);
        expect(resized.data['executionConfirmed'], isFalse);
        expect(resized.data['clientSize'], clientSize);
      },
    );

    test('a missing resize receipt leaves the outcome unknown', () async {
      dropReply = true;
      await expectLater(
        run(['resize', '800', '600']),
        throwsA(
          isA<CliException>().having(
            (error) => error.code,
            'code',
            CliErrorCode.outcomeUnknown,
          ),
        ),
      );
      expect(calls.last.arguments, {
        'action': 'resize',
        'width': 800,
        'height': 600,
      });
    });
  }, skip: !Platform.isWindows);
}
