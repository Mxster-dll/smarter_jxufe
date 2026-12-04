/// Long-lived JSONL command for the authenticated learning-space browser.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

Future<int> runChaoxingBrowserCli(
  List<String> args, {
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
}) async {
  String? account;
  String? dataDir;
  var allowActions = false;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--allow-actions') {
      allowActions = true;
    } else if (arg == '--account' && i + 1 < args.length) {
      account = args[++i];
    } else if (arg == '--data-dir' && i + 1 < args.length) {
      dataDir = args[++i];
    } else {
      out.writeln(
        jsonEncode({
          'ok': false,
          'op': null,
          'error': {
            'code': 'invalid_startup_options',
            'message':
                'Usage: sjxufe chaoxing-browser [--account ID] [--data-dir PATH] [--allow-actions]',
          },
        }),
      );
      return 2;
    }
  }

  AppKernel? kernel;
  Future<void> Function()? closeSession;
  try {
    kernel = await AppKernel.open(dataDir: dataDir, account: account);
    final opened = await kernel.openChaoxingBrowserSession(
      account: account,
      allowActions: allowActions,
    );
    closeSession = opened.session.close;
    out.writeln(
      jsonEncode({
        'ok': true,
        'event': 'ready',
        'data': {
          'browser': 'headless',
          'allowActions': allowActions,
          'url': opened.url,
        },
      }),
    );
    await BrowserJsonlProtocol(
      navigate: opened.session.navigate,
      source: opened.session.source,
      dom: opened.session.dom,
      screenshot: opened.session.screenshot,
      back: opened.session.back,
      forward: opened.session.forward,
      reload: opened.session.reload,
      evaluate: opened.session.evaluate,
      click: opened.session.click,
      close: opened.session.close,
      allowActions: allowActions,
    ).run(input.transform(utf8.decoder).transform(const LineSplitter()), out);
    return 0;
  } catch (error) {
    if (error is KernelAuthError ||
        error is KernelNetworkError ||
        error is KernelChallengeError) {
      final mapped = classifyCliError(error);
      out.writeln(jsonEncode({
        'ok': false,
        'op': null,
        'error': {
          'code': mapped.code.wire,
          'message': mapped.message,
          if (mapped.details != null) ...{
            'hint': mapped.hint,
            'details': mapped.details,
          },
        },
      }));
      return mapped.code == CliErrorCode.auth ? 3 : mapped.code.exitCode;
    }
    err.writeln('headless Chaoxing browser startup failed');
    out.writeln(
      jsonEncode({
        'ok': false,
        'op': null,
        'error': {
          'code': 'browser_start_failed',
          'message': 'Browser session could not be started.',
        },
      }),
    );
    return 6;
  } finally {
    try {
      await closeSession?.call();
    } catch (_) {
      // Preserve kernel shutdown even if the browser driver failed to close.
    } finally {
      await kernel?.close();
    }
  }
}
