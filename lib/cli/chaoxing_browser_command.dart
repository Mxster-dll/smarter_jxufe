/// Long-lived JSONL command for the authenticated learning-space browser.
library;

import 'dart:convert';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';
import 'package:smarter_jxufe/core/web/cdp_page_navigation.dart';
import 'package:smarter_jxufe/core/web/visible_text_click.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

Future<int> runChaoxingBrowserCli(
  List<String> args, {
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
  Future<AppKernel> Function({String? dataDir, String? account}) openKernel =
      AppKernel.open,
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
    kernel = await openKernel(dataDir: dataDir, account: account);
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
      home: opened.session.goHome,
      source: opened.session.source,
      dom: opened.session.dom,
      snapshot: (limit, includeValues) => opened.session.snapshot(
        limit: limit,
        includeValues: includeValues,
      ),
      screenshot: opened.session.screenshot,
      historyState: opened.session.historyState,
      back: opened.session.back,
      forward: opened.session.forward,
      reload: opened.session.reload,
      evaluate: opened.session.evaluate,
      click: opened.session.click,
      clickText: (label) => opened.session.evaluate(visibleTextClickScript(label)),
      fillText: (label, value) => opened.session.evaluate(visibleTextFillScript(label, value)),
      selectOption: (label, option) => opened.session.evaluate(
        visibleTextSelectOptionScript(label, option),
      ),
      selectOptions: (label, options) => opened.session.evaluate(
        visibleTextSelectOptionsScript(label, options),
      ),
      setCheckbox: (label, checked) => opened.session.evaluate(
        visibleTextSetCheckboxScript(label, checked),
      ),
      selectRadio: (label) => opened.session.evaluate(
        visibleTextSelectRadioScript(label),
      ),
      pressKey: opened.session.pressKey,
      setFileInputFiles: opened.session.setFileInputFiles,
      close: opened.session.close,
      allowActions: allowActions,
    ).run(input.transform(utf8.decoder).transform(const LineSplitter()), out);
    return 0;
  } on CdpPageLoadError {
    return writeBrowserPageLoadFailure(out);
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
