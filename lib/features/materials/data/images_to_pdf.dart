import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

/// Create a print-friendly PDF with one selected image per page.
///
/// Every image is normalized to JPEG (including transparent formats, which get a
/// white background) because pdfrx's image-page constructor accepts JPEG data.
/// Pages are fitted inside A4 portrait or landscape without cropping.
Future<Uint8List> imagesToPdf(
  List<Uint8List> imageBytes, {
  String sourceName = 'images-to-pdf',
}) async {
  if (imageBytes.isEmpty) {
    throw ArgumentError.value(imageBytes, 'imageBytes', '至少选择一张图片');
  }
  if (imageBytes.any((bytes) => bytes.isEmpty)) {
    throw ArgumentError('图片内容为空，请重新选择');
  }

  // Validate all pages before initializing PDFium. Besides failing sooner,
  // this keeps malformed input from requiring platform storage plugins.
  final decodedImages = <img.Image>[];
  for (var i = 0; i < imageBytes.length; i++) {
    final decoded = img.decodeImage(imageBytes[i]);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw FormatException('第 [1m${i + 1}[0m 张图片无法识别');
    }
    decodedImages.add(decoded);
  }

  await pdfrxFlutterInitialize();
  final documents = <PdfDocument>[];
  try {
    for (var i = 0; i < decodedImages.length; i++) {
      final decoded = decodedImages[i];
      // JPEG has no alpha channel. Composite onto white before encoding so
      // transparent PNG/WebP areas do not turn black in the exported document.
      final flattened = img.Image(width: decoded.width, height: decoded.height);
      img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(flattened, decoded);
      final jpeg = Uint8List.fromList(img.encodeJpg(flattened, quality: 92));
      final isLandscape = decoded.width > decoded.height;
      final pageWidth = isLandscape ? 841.89 : 595.28;
      final pageHeight = isLandscape ? 595.28 : 841.89;
      final scale =
          (pageWidth / decoded.width).clamp(0.0, pageHeight / decoded.height);
      documents.add(
        await PdfDocument.createFromJpegData(
          jpeg,
          width: (decoded.width * scale).toDouble(),
          height: (decoded.height * scale).toDouble(),
          sourceName: '$sourceName:$i',
        ),
      );
    }

    // PdfDocument.pages may reference pages from other live documents. Keep all
    // source handles alive through assemble/encode, then release them together.
    final output = documents.first;
    output.pages = documents.expand((document) => document.pages).toList();
    await output.assemble();
    final pdf = await output.encodePdf();
    if (pdf.isEmpty || !_hasPdfSignature(pdf)) {
      throw StateError('PDF 生成失败');
    }
    return pdf;
  } finally {
    for (final document in documents) {
      await document.dispose();
    }
  }
}

bool _hasPdfSignature(Uint8List bytes) =>
    bytes.length >= 5 &&
    bytes[0] == 0x25 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x44 &&
    bytes[3] == 0x46 &&
    bytes[4] == 0x2D;
