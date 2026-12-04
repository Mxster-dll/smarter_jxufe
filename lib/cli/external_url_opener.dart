import 'dart:io';

import 'package:smarter_jxufe/cli/cli_error.dart';

typedef ExternalUrlProcessStarter = Future<void> Function(
  String executable,
  List<String> arguments,
);

/// Hands a caller-validated URL to the operating system's default browser.
///
/// URLs are passed as a single process argument; no shell command is composed.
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
    await (startProcess ?? _startDetached)(executable, arguments);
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
