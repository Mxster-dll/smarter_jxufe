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
    final transparent = img.Image(width: 90, height: 160, numChannels: 4);
    img.fillRect(
      transparent, x1: 0, y1: 80, x2: 89, y2: 159,
      color: img.ColorRgba8(30, 40, 230, 255),
    );
    final pdf = await imagesToPdf(<Uint8List>[
      _png(120, 180, img.ColorRgb8(230, 30, 30)),
      _png(200, 100, img.ColorRgb8(30, 210, 40)),
      img.encodePng(transparent),
    ]);

    expect(pdf.length, greaterThan(100));
    expect(pdf.sublist(0, 5), <int>[0x25, 0x50, 0x44, 0x46, 0x2D]);
    await pdfrxFlutterInitialize();
    final document = await PdfDocument.openData(
      pdf,
      sourceName: 'synthetic-images-to-pdf-test',
    );
    try {
      expect(document.pages, hasLength(3));
      expect(document.pages[0].width, closeTo(561.93, 1));
      expect(document.pages[1].width, closeTo(841.89, 1));
      expect(document.pages[2].width, closeTo(473.56, 1));
      for (var i = 0; i < document.pages.length; i++) {
        final rendered = (await document.pages[i].render(
          width: 64, height: 64, fullWidth: 64, fullHeight: 64,
        ))!;
        try {
          List<int> pixel(int y) {
            final offset = (y * rendered.width + 32) * 4;
            return rendered.pixels.sublist(offset, offset + 3);
          }

          final bgra = pixel(48);
          expect(bgra[2 - i], greaterThan(180));
          expect(bgra[(3 - i) % 3], lessThan(80));
          if (i == 2) expect(pixel(16), everyElement(greaterThan(240)));
        } finally {
          rendered.dispose();
        }
      }
    } finally {
      await document.dispose();
    }
  });

  test('rejects empty or undecodable selections', () async {
    await expectLater(imagesToPdf(<Uint8List>[]), throwsArgumentError);
    await expectLater(
      imagesToPdf([_png(20, 20, img.ColorRgb8(10, 20, 30)), Uint8List(0)]),
      throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('第 2 张'))),
    );
  });
}
