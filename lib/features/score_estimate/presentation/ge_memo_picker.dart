/// GUI 适配：将文件选择器、相册和相机的结果转换为导入源文件。
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../data/ge_memo_importer.dart';
import '../domain/ge_memo.dart';

/// Tests can inject a picker without opening the OS dialog.
final geMemoPickerProvider = Provider<GeMemoPicker>(
  (ref) => const PlatformGeMemoPicker(),
);

/// 取图来源。
enum GeMemoPickSource {
  /// 相册（移动端；桌面端没有相册概念，只有文件对话框）。
  gallery,

  /// 拍照（**仅移动端**）。
  camera,

  /// 文件多选（桌面 / 移动都可用）。
  files,
}

/// 本平台可用的取图来源（桌面端只给文件多选）。
List<GeMemoPickSource> geMemoPickSources({required bool mobile}) => mobile
    ? const [
        GeMemoPickSource.gallery,
        GeMemoPickSource.camera,
        GeMemoPickSource.files,
      ]
    : const [GeMemoPickSource.files];

/// 取图项主标题。
String geMemoPickLabel(GeMemoPickSource source, {required bool mobile}) =>
    switch (source) {
      GeMemoPickSource.gallery => '从相册选择',
      GeMemoPickSource.camera => '拍照',
      GeMemoPickSource.files => '选择图片文件',
    };

/// 取图项副标题。
String geMemoPickHint(GeMemoPickSource source, {required bool mobile}) =>
    switch (source) {
      GeMemoPickSource.gallery => '可一次选择多张',
      GeMemoPickSource.camera => '拍完自动加入备忘录',
      GeMemoPickSource.files => mobile ? '从文件管理器中多选' : '可一次多选图片文件',
    };

/// 选图接口（测试注入假实现，见 `geMemoPickerProvider`）。
abstract interface class GeMemoPicker {
  /// 返回用户选中的文件；取消 → 空列表。
  Future<List<GeMemoSourceFile>> pick(GeMemoPickSource source);
}

/// 真实实现：相册 / 拍照走 image_picker，文件多选走 file_picker。
class PlatformGeMemoPicker implements GeMemoPicker {
  const PlatformGeMemoPicker();

  @override
  Future<List<GeMemoSourceFile>> pick(GeMemoPickSource source) async {
    switch (source) {
      case GeMemoPickSource.camera:
        // 桌面端 image_picker 无相机实现（ImageSource.camera 抛 StateError）。
        if (!geMemoMobilePlatformOn(defaultTargetPlatform.name)) {
          return const [];
        }
        final shot = await ImagePicker().pickImage(source: ImageSource.camera);
        if (shot == null || shot.path.isEmpty) return const [];
        return [GeMemoSourceFile(name: p.basename(shot.path), path: shot.path)];
      case GeMemoPickSource.gallery:
        final picked = await ImagePicker().pickMultiImage();
        return [
          for (final file in picked)
            if (file.path.isNotEmpty)
              GeMemoSourceFile(name: p.basename(file.path), path: file.path),
        ];
      case GeMemoPickSource.files:
        final result = await FilePicker.pickFiles(
          allowMultiple: true,
          type: FileType.custom,
          allowedExtensions: geMemoImageExtensions.toList(),
        );
        final files = result?.files ?? const <PlatformFile>[];
        return [
          for (final file in files)
            if ((file.path ?? '').isNotEmpty)
              GeMemoSourceFile(name: file.name, path: file.path!),
        ];
    }
  }
}
