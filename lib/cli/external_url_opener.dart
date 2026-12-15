import 'dart:io';

import 'package:smarter_jxufe/cli/cli_error.dart';

typedef ExternalUrlProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  required ProcessStartMode mode,
});

/// Hands a caller-validated URL to the operating system's default browser.
///
/// The receipt covers the launcher handoff. URLs are passed as a single
/// process argument without invoking a shell.
Future<void> openExternalUrl(
  Uri uri, {
  String? operatingSystem,
  ExternalUrlProcessStarter? startProcess,
}) async {
  if ((uri.scheme != 'https' && uri.scheme != 'http') || !uri.hasAuthority) {
    throw CliUsageException('只允许打开有效的 HTTP(S) 网站地址。');
  }

  final os = operatingSystem ?? Platform.operatingSystem;
  final (executable, arguments) = switch (os) {
    'windows' => ('explorer.exe', <String>[uri.toString()]),
    'macos' => ('open', <String>[uri.toString()]),
    'linux' => ('xdg-open', <String>[uri.toString()]),
    _ => throw CliException(
      CliErrorCode.unavailable,
      '当前操作系统不支持从 CLI 打开外部网站。',
    ),
  };

  try {
    // Explorer can delegate to an existing instance. Its process status
    // isn't a documented receipt for URL dispatch.
    final windows = os == 'windows';
    final process = await (startProcess ?? Process.start)(
      executable,
      arguments,
      mode: windows ? ProcessStartMode.detached : ProcessStartMode.normal,
    );
    if (windows) return;

    final stdout = process.stdout.listen(null);
    final stderr = process.stderr.listen(null);
    try {
      // Some desktop handlers keep the launcher alive with the browser.
      // Observe immediate rejection without waiting for browser shutdown.
      final code = await process.exitCode.then<int?>((code) => code).timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
      if (code != null && code != 0) {
        throw CliException(
          CliErrorCode.unavailable,
          '系统启动器未能打开网站，请手动打开。',
        );
      }
    } finally {
      await Future.wait([stdout.cancel(), stderr.cancel()]);
    }
  } on ProcessException {
    throw CliException(
      CliErrorCode.unavailable,
      '无法启动系统浏览器，请手动打开网站。',
    );
  }
}

/// Hands a caller-validated, absolute local PDF path to the system viewer.
Future<void> openLocalPdf(String path) async {
  final executable = switch (Platform.operatingSystem) {
    'windows' => 'explorer.exe',
    'macos' => 'open',
    'linux' => 'xdg-open',
    _ => throw CliException(CliErrorCode.unavailable, '当前系统不支持从 CLI 打开 PDF。'),
  };
  try {
    await _startDetached(executable, [path]);
  } on ProcessException {
    throw CliException(CliErrorCode.unavailable, '无法启动系统 PDF 查看器。');
  }
}

Future<void> _startDetached(String executable, List<String> arguments) async {
  await Process.start(executable, arguments, mode: ProcessStartMode.detached);
}
