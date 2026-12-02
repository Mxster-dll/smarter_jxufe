import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdfrx_engine/pdfrx_engine.dart';
import 'package:smarter_jxufe/shared/services/png_pixels.dart';

import '../domain/cxstar_reader.dart';

/// Opens a page already fetched through the normal reading session. The caller
/// initializes its PDF engine and owns the returned document.
Future<PdfDocument> openCxstarPage(
  Uint8List bytes, {
  required String bookId,
  required int pageNo,
}) {
  String? password = cxstarPdfPassword(bookId, pageNo);
  return PdfDocument.openData(
    bytes,
    sourceName: 'cxstar-$bookId-$pageNo',
    firstAttemptByEmptyPassword: false,
    passwordProvider: () async {
      final attempt = password;
      password = null;
      return attempt;
    },
  );
}

/// Renders the same page the GUI displays, with a bounded raster size and
/// a white background. This performs no network or reading-progress operation.
Future<Uint8List> renderCxstarPagePng(
  Uint8List bytes, {
  required String bookId,
  required int pageNo,
}) async {
  final document = await openCxstarPage(bytes, bookId: bookId, pageNo: pageNo);
  try {
    if (document.pages.isEmpty) throw const FormatException('Empty page PDF');
    final page = document.pages.first;
    if (!page.width.isFinite || !page.height.isFinite ||
        page.width <= 0 || page.height <= 0) {
      throw const FormatException('Invalid PDF page dimensions');
    }
    const maxEdge = 2400;
    final longest = math.max(page.width, page.height);
    final width = (page.width / longest * maxEdge).round().clamp(1, maxEdge);
    final height = (page.height / longest * maxEdge).round().clamp(1, maxEdge);
    final rendered = await page.render(
      fullWidth: width.toDouble(),
      fullHeight: height.toDouble(),
      backgroundColor: 0xffffffff,
    );
    if (rendered == null) throw const FormatException('PDF page rendering failed');
    final Uint8List pixels;
    final renderedWidth = rendered.width;
    final renderedHeight = rendered.height;
    try {
      pixels = Uint8List.fromList(rendered.pixels);
    } finally {
      rendered.dispose();
    }
    return Isolate.run(() => encodeBgraToPng(
      pixels, width: renderedWidth, height: renderedHeight,
    ));
  } finally {
    await document.dispose();
  }
}
