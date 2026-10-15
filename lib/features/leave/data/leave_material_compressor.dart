import 'package:flutter/foundation.dart';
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
}) =>
    compute(_compress, <String, Object>{'bytes': bytes, 'maxBytes': maxBytes});

LeaveCompressedMaterial _compress(Map<String, Object> input) {
  final bytes = input['bytes']! as Uint8List;
  final maxBytes = input['maxBytes']! as int;
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const FormatException('无法解码图片');
  }
  if (decoded == null) throw const FormatException('无法解码图片');

  var working = decoded;
  var quality = 88;
  Uint8List encoded = Uint8List.fromList(
    img.encodeJpg(working, quality: quality),
  );
  while (encoded.length > maxBytes &&
      (working.width > 240 || working.height > 240)) {
    final nextWidth = (working.width * 0.82).round().clamp(240, working.width);
    final nextHeight = (working.height * 0.82).round().clamp(
      240,
      working.height,
    );
    if (nextWidth == working.width && nextHeight == working.height) break;
    working = img.copyResize(
      working,
      width: nextWidth,
      height: nextHeight,
      interpolation: img.Interpolation.linear,
    );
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
