/// 分数估计 · 备忘录图片压缩与落盘（GUI / CLI 共用）。
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../core/logging/app_log.dart';
import '../domain/ge_memo.dart';
import 'ge_memo_store.dart';

/// 待导入的一张源图（**只带路径**：导入时先查体积，超限的不会被读进内存）。
class GeMemoSourceFile {
  /// 展示用文件名。
  final String name;

  /// 本地绝对路径。
  final String path;

  const GeMemoSourceFile({required this.name, required this.path});
}

/// 压缩结果。
class GeMemoCompressed {
  final Uint8List bytes;
  final int width;
  final int height;
  final String ext;

  /// 是否真的重编码过（false = 原图已合规，字节原样保留）。
  final bool reencoded;

  const GeMemoCompressed({
    required this.bytes,
    required this.width,
    required this.height,
    required this.ext,
    this.reencoded = true,
  });
}

/// 图片格式 → 扩展名。
String geMemoExtOfFormat(img.ImageFormat? format) =>
    switch (format?.name) {
      'png' => 'png',
      'gif' => 'gif',
      'bmp' => 'bmp',
      'webp' => 'webp',
      _ => 'jpg',
    };

/// 最长边压到 [maxEdge]（等比），并给出最终尺寸与扩展名。
///
/// - 已经在限制内**且**体积不超过 [keepMaxBytes] → 原样返回（不二次编码）；
/// - 重编码：带 alpha 通道（`numChannels == 4`）保 PNG，否则 JPEG q[quality]；
/// - 重编码反而更大且原图尺寸合规 → 回退原图；
/// - 不是图片 / 解不开 → 抛 [FormatException]（调用方记为「无法识别」）。
///
/// GIF/动图只保留首帧（备忘录是静态截图，不做动图播放）。
GeMemoCompressed geMemoCompressImage(
  Uint8List bytes, {
  int maxEdge = geMemoMaxEdge,
  int quality = geMemoJpegQuality,
  int keepMaxBytes = geMemoKeepMaxBytes,
}) {
  // 只读文件头拿尺寸/格式（不做整图解码）。
  var width = 0;
  var height = 0;
  img.ImageFormat? format;
  try {
    format = img.findFormatForData(bytes);
    final info = img.findDecoderForData(bytes)?.startDecode(bytes);
    width = info?.width ?? 0;
    height = info?.height ?? 0;
  } catch (_) {
    // 头部解析失败 → 走完整解码，由它抛 FormatException
  }

  final longest = width > height ? width : height;
  final withinEdge = width > 0 && height > 0 && longest <= maxEdge;
  if (withinEdge && bytes.length <= keepMaxBytes) {
    return GeMemoCompressed(
      bytes: bytes,
      width: width,
      height: height,
      ext: geMemoExtOfFormat(format),
      reencoded: false,
    );
  }

  // 不是图片 / 头部就坏了 → 统一成 FormatException（调用方记为「无法识别」）。
  // 注意 `decodeImage` 对垃圾字节能抛出各种底层异常（曾见 PSD 解码器
  // 抛 `RangeError (length)`），所以这里必须连异常一起收。
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    throw const FormatException('无法解码图片');
  }
  if (decoded == null) throw const FormatException('无法解码图片');

  final scaled = longest > maxEdge
      ? (decoded.width >= decoded.height
            ? img.copyResize(
                decoded,
                width: maxEdge,
                interpolation: img.Interpolation.linear,
              )
            : img.copyResize(
                decoded,
                height: maxEdge,
                interpolation: img.Interpolation.linear,
              ))
      : decoded;

  final hasAlpha = scaled.numChannels == 4;
  final encoded = hasAlpha
      ? img.encodePng(scaled)
      : img.encodeJpg(scaled, quality: quality);
  final out = Uint8List.fromList(encoded);

  // 越压越大且原图尺寸本来就合规 → 保留原图（避免"压缩"把图变大）。
  if (withinEdge && out.length >= bytes.length) {
    return GeMemoCompressed(
      bytes: bytes,
      width: width,
      height: height,
      ext: geMemoExtOfFormat(format),
      reencoded: false,
    );
  }

  return GeMemoCompressed(
    bytes: out,
    width: scaled.width,
    height: scaled.height,
    ext: hasAlpha ? 'png' : 'jpg',
  );
}

/// Isolate 使用的默认压缩参数。
GeMemoCompressed geMemoCompressDefault(Uint8List bytes) =>
    geMemoCompressImage(bytes);

/// 单张图片被跳过的原因。
enum GeMemoSkipReason {
  /// 超过单张导入上限（[geMemoImportMaxBytes]）。
  tooLarge,

  /// 不是能识别的图片。
  undecodable,

  /// 已达 [geMemoMaxImages] 张上限。
  overLimit,

  /// 读文件 / 落盘失败。
  failed,
}

/// 一张被跳过的图片。
class GeMemoImportSkip {
  final String name;
  final GeMemoSkipReason reason;

  const GeMemoImportSkip(this.name, this.reason);
}

/// 跳过原因的中文提示（SnackBar 里逐条显示）。
String geMemoSkipText(GeMemoImportSkip skip) {
  final size = geMemoSizeText(geMemoImportMaxBytes);
  return switch (skip.reason) {
    GeMemoSkipReason.tooLarge => '${skip.name}：超过 $size，已跳过',
    GeMemoSkipReason.undecodable => '${skip.name}：不是可识别的图片，已跳过',
    GeMemoSkipReason.overLimit => '${skip.name}：已达 $geMemoMaxImages 张上限，已跳过',
    GeMemoSkipReason.failed => '${skip.name}：读取或保存失败，已跳过',
  };
}

/// 一次导入的结果。
class GeMemoImportResult {
  /// 已落盘、可直接追加进备忘录的图片。
  final List<GeMemoImage> added;

  /// 被跳过的图片（含原因）。
  final List<GeMemoImportSkip> skipped;

  const GeMemoImportResult({this.added = const [], this.skipped = const []});

  bool get isEmpty => added.isEmpty && skipped.isEmpty;

  int get addedCount => added.length;

  /// 一句话结果（SnackBar 用）。
  String get summary {
    final parts = <String>[
      if (added.isNotEmpty) '已添加 ${added.length} 张',
      if (skipped.isNotEmpty) '跳过 ${skipped.length} 张',
    ];
    return parts.isEmpty ? '没有可导入的图片' : parts.join(' · ');
  }
}

/// 选中的文件 → 压缩 → 落盘，返回可追加的 [GeMemoImage] 列表。
///
/// [remainingSlots] = 这门课还能放几张（超出部分记 `overLimit`）。
/// [compress] 只在测试里注入（默认跑在 isolate 上，避免大图解码卡界面）。
Future<GeMemoImportResult> importGeMemoImages({
  required GeMemoStore store,
  required String account,
  required String courseId,
  required List<GeMemoSourceFile> sources,
  required int remainingSlots,
  int maxBytes = geMemoImportMaxBytes,
  GeMemoCompressed Function(Uint8List bytes)? compress,
}) async {
  final added = <GeMemoImage>[];
  final skipped = <GeMemoImportSkip>[];
  final slots = remainingSlots.clamp(0, geMemoMaxImages);

  for (final source in sources) {
    if (added.length >= slots) {
      skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.overLimit));
      continue;
    }
    try {
      final file = File(source.path);
      if (!await file.exists()) {
        skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.failed));
        continue;
      }
      // 先看体积再读内容：几十 MB 的文件不会被整个读进内存。
      final size = await file.length();
      if (size <= 0) {
        skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.failed));
        continue;
      }
      if (size > maxBytes) {
        skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.tooLarge));
        continue;
      }

      final raw = await file.readAsBytes();
      final compressed = compress != null
          ? compress(raw)
          : await Isolate.run(() => geMemoCompressDefault(raw));

      final fileName = await store.save(
        account: account,
        courseId: courseId,
        bytes: compressed.bytes,
        ext: compressed.ext,
      );
      added.add(
        GeMemoImage(
          fileName: fileName,
          addedAt: DateTime.now().millisecondsSinceEpoch,
          bytes: compressed.bytes.length,
          width: compressed.width,
          height: compressed.height,
        ),
      );
    } on FormatException {
      skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.undecodable));
    } catch (error) {
      appLog('[score_estimate] 备忘录导入失败（${source.name}）：$error');
      skipped.add(GeMemoImportSkip(source.name, GeMemoSkipReason.failed));
    }
  }

  return GeMemoImportResult(added: added, skipped: skipped);
}
