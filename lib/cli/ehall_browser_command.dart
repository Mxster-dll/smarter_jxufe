/// Long-lived JSONL command for the headless ehall browser.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

Future<int> runEhallBrowserCli(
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
                'Usage: sjxufe ehall-browser [--account ID] [--data-dir PATH] [--allow-actions]',
          },
        }),
      );
      return 2;
    }
  }

  AppKernel? kernel;
  EhallBrowserSession? session;
  try {
    kernel = await AppKernel.open(dataDir: dataDir, account: account);
    final browserSession = await kernel.openEhallBrowserSession(
      account: account,
      allowActions: allowActions,
    );
    session = browserSession;
    out.writeln(
      jsonEncode({
        'ok': true,
        'event': 'ready',
        'data': {'browser': 'headless', 'allowActions': allowActions},
      }),
    );
    await EhallBrowserJsonlProtocol(
      navigate: browserSession.navigate,
      source: browserSession.source,
      dom: browserSession.dom,
      screenshot: browserSession.screenshot,
      back: browserSession.back,
      forward: browserSession.forward,
      reload: browserSession.reload,
      evaluate: browserSession.evaluate,
      click: browserSession.click,
      close: browserSession.close,
      allowActions: allowActions,
    ).run(input.transform(utf8.decoder).transform(const LineSplitter()), out);
    return 0;
  } on KernelAuthError catch (error) {
    out.writeln(
      jsonEncode({
        'ok': false,
        'op': null,
        'error': {'code': 'auth_failed', 'message': error.message},
      }),
    );
    return 3;
  } on KernelNetworkError catch (error) {
    out.writeln(
      jsonEncode({
        'ok': false,
        'op': null,
        'error': {'code': 'network_failed', 'message': error.message},
      }),
    );
    return 4;
  } catch (_) {
    // Keep browser startup diagnostics away from JSONL stdout.
    err.writeln('headless ehall browser startup failed');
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
      await session?.close();
    } catch (_) {
      // Preserve kernel shutdown even if the browser driver failed to close.
    } finally {
      await kernel?.close();
    }
  }
}
