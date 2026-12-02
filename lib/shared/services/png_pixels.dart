import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 把 pdfrx 渲染出的 **BGRA8888** 像素编码成 PNG。
///
/// 抽成纯函数是为了能被单测盯住：**通道顺序写错不会报错，只会让红色和蓝色对调**
/// （签章通常偏红），肉眼在缩略图上很容易漏过去。守卫在 `leave_application_test.dart`
/// 里用「纯红像素编码后再解码，仍是纯红」把这件事钉死。
Uint8List encodeBgraToPng(
  Uint8List bgra, {
  required int width,
  required int height,
}) {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('图片尺寸非法：$width×$height');
  }
  final expected = width * height * 4;
  if (bgra.length < expected) {
    throw ArgumentError('像素数据不足：期望 $expected 字节，实际 ${bgra.length}');
  }
  // `Image.fromBytes` 直接读 ByteBuffer，所以必须保证缓冲区起点就是像素起点：
  // pdfrx 的 `pixels` 可能是带偏移的视图，先规整成独立缓冲。
  final flat =
      bgra.offsetInBytes == 0 && bgra.lengthInBytes == bgra.buffer.lengthInBytes
      ? bgra
      : Uint8List.fromList(bgra.sublist(0, expected));
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: flat.buffer,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return Uint8List.fromList(img.encodePng(image));
}
