import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:smarter_jxufe/features/materials/data/images_to_pdf.dart';

Uint8List _png(int width, int height, img.Color color) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: color);
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
  );

  test('turns each image into a separate readable PDF page', () async {
    final pdf = await imagesToPdf(<Uint8List>[
      _png(120, 180, img.ColorRgb8(230, 30, 30)),
      _png(200, 100, img.ColorRgb8(30, 210, 40)),
      _png(90, 160, img.ColorRgb8(30, 40, 230)),
    ]);

    expect(pdf.length, greaterThan(100));
    expect(pdf.sublist(0, 5), <int>[0x25, 0x50, 0x44, 0x46, 0x2D]);
    final document = await PdfDocument.openData(
      pdf,
      sourceName: 'synthetic-images-to-pdf-test',
    );
    try {
      expect(document.pages, hasLength(3));
      expect(document.pages[0].width, closeTo(561.93, 1));
      expect(document.pages[1].width, closeTo(841.89, 1));
      expect(document.pages[2].width, closeTo(473.56, 1));
      for (final page in document.pages) {
        final rendered = await page.render(width: 64, height: 64);
        expect(rendered, isNotNull);
        rendered!.dispose();
      }
    } finally {
      await document.dispose();
    }
  });

  test('rejects empty or undecodable selections', () async {
    await expectLater(imagesToPdf(<Uint8List>[]), throwsArgumentError);
    await expectLater(
      imagesToPdf(<Uint8List>[Uint8List.fromList(<int>[1, 2, 3])]),
      throwsFormatException,
    );
  });
}
