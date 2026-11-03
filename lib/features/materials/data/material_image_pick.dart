/// 材料库「上传证书 → AI 识别」的取图与压缩。
///
/// 取图三源与仓库其它模块同构（`image_picker` 相册 / 拍照 + `file_picker` 选文件）：
/// - **桌面端没有相机**（image_picker 的 `ImageSource.camera` 在 Windows 抛 StateError）→ 不出「拍照」；
/// - 相册也只在移动端可用，桌面端走文件对话框。
///
/// 压缩口径（**这一份只管识图上传**，别和另外两套混用）：
/// - 备忘录导入（`ge_memo_importer.dart`）保 PNG/alpha、字节合规就原样不动；
/// - 请假证明（`leave_material_compressor.dart`）按「最终不超过 N 字节」迭代降质。
/// - 这里的目标是**给视觉模型看**：长边 ≤ [materialScanMaxEdge]、JPEG q[quality]，
///   400 KB 上下就足够认字，再大只是让请求变慢 / 触发 413。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// 取图来源。
enum MaterialScanSource { camera, gallery, files }

/// 是否可用相机（桌面端没有）。
bool get materialScanCameraSupported {
  final platform = defaultTargetPlatform.name;
  return platform == 'android' || platform == 'ios';
}

/// 可选的取图来源（桌面端只给文件）。
List<MaterialScanSource> materialScanSources() => materialScanCameraSupported
    ? const [MaterialScanSource.camera, MaterialScanSource.gallery, MaterialScanSource.files]
    : const [MaterialScanSource.files];

/// 来源文案。
String materialScanSourceLabel(MaterialScanSource source) => switch (source) {
  MaterialScanSource.camera => '拍照',
  MaterialScanSource.gallery => '从相册选择',
  MaterialScanSource.files => '选择图片文件',
};

/// 来源说明。
String materialScanSourceHint(MaterialScanSource source) => switch (source) {
  MaterialScanSource.camera => '对着证书拍一张',
  MaterialScanSource.gallery => '证书照片 / 截图',
  MaterialScanSource.files => '桌面上选 png / jpg / webp',
};

/// 一张待识别的图片。
@immutable
class PickedMaterialImage {
  const PickedMaterialImage({
    required this.bytes,
    required this.mime,
    this.name = '',
  });

  final Uint8List bytes;

  /// `image/jpeg` / `image/png` / `image/webp`…
  final String mime;

  final String name;
}

/// 识图上传的图片压缩上限（长边像素）。
const int materialScanMaxEdge = 1600;

/// JPEG 质量。
const int materialScanJpegQuality = 82;

/// 取图；用户取消 / 平台不支持 → null。
Future<PickedMaterialImage?> pickMaterialScanImage(
  MaterialScanSource source,
) async {
  switch (source) {
    case MaterialScanSource.camera:
      if (!materialScanCameraSupported) return null;
      final shot = await ImagePicker().pickImage(source: ImageSource.camera);
      if (shot == null) return null;
      return _fromXFile(shot);
    case MaterialScanSource.gallery:
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) return null;
      return _fromXFile(picked);
    case MaterialScanSource.files:
      final result = await FilePicker.pickFiles(
        allowMultiple: false,
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      final files = result?.files ?? const <PlatformFile>[];
      if (files.isEmpty) return null;
      final file = files.first;
      var bytes = file.bytes;
      final path = file.path;
      if (bytes == null && path != null) {
        bytes = await File(path).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return null;
      return PickedMaterialImage(
        bytes: bytes,
        mime: materialScanMimeOf(file.name),
        name: file.name,
      );
  }
}

Future<PickedMaterialImage> _fromXFile(XFile file) async {
  final bytes = await file.readAsBytes();
  return PickedMaterialImage(
    bytes: bytes,
    mime: file.mimeType ?? materialScanMimeOf(file.name),
    name: file.name,
  );
}

/// 扩展名 → MIME。
String materialScanMimeOf(String fileName) {
  final name = fileName.toLowerCase();
  if (name.endsWith('.png')) return 'image/png';
  if (name.endsWith('.webp')) return 'image/webp';
  if (name.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}

/// 压缩（纯函数，可单测 / 可跑 isolate）。
///
/// 解不开 / 已足够小 → 原样返回（不因为压缩失败就把用户挡在门外）。
Uint8List compressMaterialScanImage(
  Uint8List bytes, {
  int maxEdge = materialScanMaxEdge,
  int quality = materialScanJpegQuality,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return bytes;
  }
  if (decoded == null) return bytes;
  final longest = decoded.width > decoded.height
      ? decoded.width
      : decoded.height;
  var working = decoded;
  if (longest > maxEdge) {
    working = decoded.width >= decoded.height
        ? img.copyResize(
            decoded,
            width: maxEdge,
            interpolation: img.Interpolation.linear,
          )
        : img.copyResize(
            decoded,
            height: maxEdge,
            interpolation: img.Interpolation.linear,
          );
  }
  try {
    final out = Uint8List.fromList(img.encodeJpg(working, quality: quality));
    return out.isEmpty ? bytes : out;
  } catch (_) {
    return bytes;
  }
}

/// 喂给 `compute` 的位置参数版本。
Uint8List _compressDefault(Uint8List bytes) => compressMaterialScanImage(bytes);

/// 在 isolate 里压缩（大图解码不卡界面）。
Future<Uint8List> compressMaterialScanImageAsync(Uint8List bytes) =>
    compute(_compressDefault, bytes);
