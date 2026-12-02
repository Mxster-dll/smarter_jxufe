/// 材料库「上传证书 → AI 识别」的 GUI 取图。
///
/// 取图三源与仓库其它模块同构（`image_picker` 相册 / 拍照 + `file_picker` 选文件）：
/// - **桌面端没有相机**（image_picker 的 `ImageSource.camera` 在 Windows 抛 StateError）→ 不出「拍照」；
/// - 相册也只在移动端可用，桌面端走文件对话框。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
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

/// 取图；用户取消 / 平台不支持 → null。
Future<Uint8List?> pickMaterialScanImage(
  MaterialScanSource source,
) async {
  switch (source) {
    case MaterialScanSource.camera:
      if (!materialScanCameraSupported) return null;
      final shot = await ImagePicker().pickImage(source: ImageSource.camera);
      if (shot == null) return null;
      return shot.readAsBytes();
    case MaterialScanSource.gallery:
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) return null;
      return picked.readAsBytes();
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
      return bytes;
  }
}
