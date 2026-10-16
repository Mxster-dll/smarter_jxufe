/// 背景图的**选图**接口（桌面走文件对话框、移动端走相册）。
///
/// 不新增依赖：两个包本仓都已在用（`file_picker` / `image_picker`），
/// 判据与「分数估计 · 选图」同一条（`features/score_estimate/data/ge_memo_importer.dart`）。
///
/// ⚠ **只返回用户选中文件的原始路径**：背景图存本机、**绝不复制进仓库 / 资源目录**
/// （隐私守卫 + 体量）。落盘只存这个字符串（见
/// `features/settings/data/app_background_prefs.dart`）。
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// 本平台是不是"移动端"（相册可用；桌面端 image_picker 只有文件对话框）。
///
/// ⚠ 判据只有这一处：`image_picker` 在 Windows / macOS / Linux **没有相册实现**，
/// 直接调会抛 `StateError`（本仓 `ge_memo.dart` / `account_avatar.dart` 都记着这条）。
bool appBackgroundMobilePlatform(String platform) =>
    platform == 'android' || platform == 'ios';

/// 选一张背景图。取消 / 失败 → `null`（调用方保持原值，不写盘）。
abstract interface class AppBackgroundPicker {
  /// 返回用户选中的**本机绝对路径**；取消 → `null`。
  Future<String?> pick();
}

/// 真实实现：移动端相册（`image_picker`）/ 桌面端文件对话框（`file_picker`）。
class PlatformAppBackgroundPicker implements AppBackgroundPicker {
  const PlatformAppBackgroundPicker();

  @override
  Future<String?> pick() async {
    final String? path;
    if (appBackgroundMobilePlatform(defaultTargetPlatform.name)) {
      path = (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;
    } else {
      final result = await FilePicker.pickFiles(
        // `FileType.image` = 系统对话框里只列图片（省得用户选到别的东西）。
        type: FileType.image,
        allowMultiple: false,
      );
      path = (result == null || result.files.isEmpty)
          ? null
          : result.files.first.path;
    }
    final trimmed = path?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// 选图器（测试注入假实现 —— 真实现会开系统对话框，widget 测试里不能真的调）。
final appBackgroundPickerProvider = Provider<AppBackgroundPicker>(
  (ref) => const PlatformAppBackgroundPicker(),
);
