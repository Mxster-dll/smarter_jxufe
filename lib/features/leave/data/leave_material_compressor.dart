import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class LeaveCompressedMaterial {
  const LeaveCompressedMaterial({
    required this.bytes,
    required this.width,
    required this.height,
    required this.extension,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final String extension;
}

Future<LeaveCompressedMaterial> compressLeaveMaterial(
  Uint8List bytes, {
  required int maxBytes,
}) {
  if (maxBytes < 1) throw const FormatException('大小上限须为正整数');
  return Isolate.run(() => _compress(bytes, maxBytes));
}

LeaveCompressedMaterial _compress(Uint8List bytes, int maxBytes) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const FormatException('无法解码图片');
  }
  if (decoded == null) throw const FormatException('无法解码图片');

  final original = img.bakeOrientation(decoded);
  final originalLongSide = math.max(original.width, original.height);
  var longSide = originalLongSide;
  var working = original;
  var quality = 88;
  Uint8List encoded = Uint8List.fromList(
    img.encodeJpg(working, quality: quality),
  );
  while (encoded.length > maxBytes && (longSide > 240 || quality > 45)) {
    if (longSide > 240) {
      longSide = math.max(240, (longSide * 0.82).round());
      final scale = longSide / originalLongSide;
      working = img.copyResize(
        original,
        width: math.max(1, (original.width * scale).round()),
        height: math.max(1, (original.height * scale).round()),
        interpolation: img.Interpolation.linear,
      );
    }
    quality = (quality - 5).clamp(45, 88);
    encoded = Uint8List.fromList(img.encodeJpg(working, quality: quality));
  }
  if (encoded.length > maxBytes) {
    throw const FormatException('自动压缩后仍超过上传限制，请改选更小的图片');
  }
  return LeaveCompressedMaterial(
    bytes: encoded,
    width: working.width,
    height: working.height,
    extension: 'jpg',
  );
}
