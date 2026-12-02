import 'dart:ffi';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfrx_engine/pdfrx_engine.dart';

import 'cli_error.dart';

/// Configures the standalone runtime before any school request. In contrast
/// to pdfrxInitialize, this never tries to download native code.
Future<void> configureCliPdfium() async {
  final configured = Platform.environment['PDFIUM_PATH']?.trim();
  final executableDir = File(Platform.resolvedExecutable).parent.path;
  final candidate = configured != null && configured.isNotEmpty
      ? File(configured).absolute.path
      : Platform.isWindows
      ? p.join(executableDir, 'pdfium.dll')
      : Platform.isLinux
      ? p.join(executableDir, 'lib', 'libpdfium.so')
      : null;
  if (candidate == null || !await File(candidate).exists() ||
      !_canLoadPdfium(candidate)) {
    throw CliException(
      CliErrorCode.unavailable,
      '本机没有可加载的 PDFium，无法导出 PNG。',
      hint: '将 PDFIUM_PATH 指向可信、与当前程序架构相符的 PDFium 动态库，或改用 PDF 原件。',
    );
  }
  Pdfrx.pdfiumModulePath = candidate;
  Pdfrx.getCacheDirectory ??= () => Directory.systemTemp.path;
  // The native worker's startup path propagation is asynchronous. Ensure its
  // own config is set before any document open can try to load the library.
  await PdfrxEntryFunctions.instance.compute(
    (path) => Pdfrx.pdfiumModulePath = path,
    candidate,
  );
}

bool _canLoadPdfium(String path) {
  try {
    final library = DynamicLibrary.open(path);
    try {
      return library.providesSymbol('FPDF_InitLibraryWithConfig') &&
          library.providesSymbol('FPDF_LoadMemDocument64') &&
          library.providesSymbol('FPDF_RenderPageBitmap');
    } finally {
      library.close();
    }
  } on ArgumentError {
    // Do not emit a machine-specific native loader error in the result.
    return false;
  }
}
