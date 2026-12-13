import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/core/window/window_chrome.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

// Standalone test entry point: no startup auth, background tasks or real data.
Future<void> main() async {
  const dataDir = String.fromEnvironment('DATA_DIR');
  final marker = Platform.environment['SJXUFE_WEBVIEW_EXIT_MARKER'];
  if (!Platform.isWindows || dataDir.isEmpty || marker == null || marker.isEmpty) {
    throw StateError('Run this entry point via windows_webview_exit_smoke.ps1.');
  }

  WidgetsFlutterBinding.ensureInitialized();
  final kernel = await AppKernel.open(dataDir: dataDir);
  final host = await DesktopThemeHost.start(
    kernel,
    controlWindow: controlDesktopWindow,
    applyCloseToTray: (enabled) => DesktopTrayBridge.setCloseToTray(enabled: enabled),
    requestWindowClose: (action, response) async {
      final queued = await DesktopTrayBridge.requestWindowClose(
        responsePath: response,
        quit: action == DesktopWindowCloseAction.quit,
      );
      // Exercise native publication even when close only hides the window:
      // don't let the Dart fallback turn a broken native receipt into a pass.
      return queued == true ? null : queued;
    },
  );
  if (host == null) throw StateError('Desktop mailbox did not start.');

  runApp(MaterialApp(
    home: Scaffold(
      body: InAppWebView(
        initialData: InAppWebViewInitialData(
          data: '<html><body><input id="target" value="initial"></body></html>',
        ),
        onLoadStop: (controller, _) async {
          await controller.evaluateJavascript(
            source: "document.getElementById('target').value = 'webview-dom-value'",
          );
          final observed = await controller.evaluateJavascript(
            source: "document.getElementById('target').value",
          );
          if (observed == 'webview-dom-value') {
            await File(marker).writeAsString(observed as String);
          }
        },
      ),
    ),
  ));
}
