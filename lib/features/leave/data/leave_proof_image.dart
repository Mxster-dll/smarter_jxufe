import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx_engine/pdfrx_engine.dart';

import '../domain/leave_models.dart';

/// Export the official PDF unchanged, or rasterize that same original to PNG.
Future<LeaveProofExport> exportLeaveProof(
  LeaveOfficialProof proof,
  LeaveProofFormat format,
) async {
  final bytes = Uint8List.fromList(proof.bytes);
  if (format == LeaveProofFormat.pdf) {
    return (bytes: bytes, fileName: proof.fileName, mimeType: format.mimeType);
  }
  final dot = proof.fileName.lastIndexOf('.');
  final stem = dot > 0 ? proof.fileName.substring(0, dot) : proof.fileName;
  return (
    bytes: await renderProofPdfToPng(bytes, sourceName: proof.sourceUrl),
    fileName: '$stem.${format.name}',
    mimeType: format.mimeType,
  );
}

/// 图片导出的默认分辨率。
///
/// **300 DPI**：证明上有电子签章与正文，200 DPI 在放大看签章细节时偏软；A4 单页
/// 300 DPI ≈ 2479×3508，PDF 的正文是矢量、留白大，PNG 压完通常只有几百 KB，
/// 这个代价换「能直接打印」是划算的。
const double kProofImageDpi = 300;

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

/// 官方证明 PDF → PNG 图片字节。
///
/// 校方证明实测 8/8 都是**单页 A4**（595×842 pt）；多页分支只是防御校方改版，
/// 一旦出现多页就把各页**纵向拼接成一张长图**，保证「导出」永远只产出**一个文件**
/// （多文件在桌面端要反复弹保存框，在手机端要反复选应用，体验更差）。
Future<Uint8List> renderProofPdfToPng(
  Uint8List pdfBytes, {
  double dpi = kProofImageDpi,
  String sourceName = 'leave-proof',
}) async {
  final document = await PdfDocument.openData(pdfBytes, sourceName: sourceName);
  try {
    final pages = document.pages;
    if (pages.isEmpty) {
      throw StateError('证明 PDF 没有可导出的页面');
    }
    final scale = dpi / 72.0;
    final layers = <_RasterPage>[];
    for (final page in pages) {
      final width = (page.width * scale).round().clamp(1, 20000);
      final height = (page.height * scale).round().clamp(1, 20000);
      final rendered = await page.render(
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
      );
      if (rendered == null) throw StateError('证明页面渲染失败');
      // 立刻拷成独立缓冲：`PdfImage` 用完要 dispose，不能把它的视图留到后面。
      layers.add(
        _RasterPage(
          bytes: Uint8List.fromList(rendered.pixels),
          width: rendered.width,
          height: rendered.height,
        ),
      );
      rendered.dispose();
    }

    // 单页（实测 8/8 都是单页 A4）走快路径：**不建拼接画布**。
    // A4/300DPI 一页就有 2479×3508×4 ≈ 34.8 MB，再复制一份全尺寸画布在低端安卓上
    // 是实打实的峰值风险；单页时那份画布除了搬家没有任何作用。
    if (layers.length == 1) {
      return _encodeInBackground(layers.single);
    }

    final canvasWidth = layers
        .map((layer) => layer.width)
        .reduce((a, b) => a > b ? a : b);
    final canvasHeight = layers.fold<int>(
      0,
      (sum, layer) => sum + layer.height,
    );
    final canvas = img.Image(width: canvasWidth, height: canvasHeight, numChannels: 4);
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));
    var offsetY = 0;
    for (final layer in layers) {
      img.compositeImage(
        canvas,
        img.Image.fromBytes(
          width: layer.width,
          height: layer.height,
          bytes: layer.bytes.buffer,
          numChannels: 4,
          order: img.ChannelOrder.bgra,
        ),
        dstX: 0,
        dstY: offsetY,
      );
      offsetY += layer.height;
    }

    // PNG 编码是这里唯一的重活（A4/300DPI 约 870 万像素）：放到后台 isolate，
    return _encodeInBackground(_RasterPage(
      bytes: canvas.getBytes(order: img.ChannelOrder.bgra),
      width: canvasWidth,
      height: canvasHeight,
    ));
  } finally {
    await document.dispose();
  }
}

Future<Uint8List> _encodeInBackground(_RasterPage page) => Isolate.run(
  () => encodeBgraToPng(page.bytes, width: page.width, height: page.height),
);

class _RasterPage {
  const _RasterPage({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;
}
