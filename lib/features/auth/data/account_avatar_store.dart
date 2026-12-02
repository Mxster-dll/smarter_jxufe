import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';

/// 账号头像的本地文件存储（目录由调用方注入 → 可单测）。
///
/// 目录 = 应用私有目录下的 `avatars/`；**账户记录里只存文件名**。
/// 选图时把原图**拷进来**：原图随后被删/移动/换机都不影响头像，
/// 更新时先写新文件，账户记录提交成功后才清理旧文件。
class AccountAvatarStore {
  AccountAvatarStore(this.directory);

  final Directory directory;

  static const maxImageBytes = 16 * 1024 * 1024;

  bool ownsName(String cardNumber, String fileName) {
    final base = RegExp.escape(avatarBaseName(cardNumber));
    final extensions = kAvatarExtensions.join('|');
    return RegExp('^$base(?:-[a-f0-9-]{36})?\\.(?:$extensions)\$')
        .hasMatch(fileName);
  }

  /// 文件名 → 绝对路径（不校验存在性）。
  String pathOf(String fileName) => p.join(directory.path, fileName);

  /// 文件存在时返回绝对路径，否则 null（→ 界面回退首字/图标）。
  String? resolve(String fileName) {
    if (!RegExp(r'^[A-Za-z0-9_-]+\.[a-z]+$').hasMatch(fileName)) return null;
    final file = File(pathOf(fileName));
    return FileSystemEntity.typeSync(file.path, followLinks: false) ==
            FileSystemEntityType.file
        ? file.absolute.path
        : null;
  }

  /// 写新文件，不触碰仍被账户记录引用的头像。扩展名取自图片内容。
  Future<String> save(String cardNumber, String sourcePath) async {
    final source = File(sourcePath);
    if (await FileSystemEntity.type(source.path) != FileSystemEntityType.file) {
      throw const FormatException('请选择可读取的本地图片文件。');
    }
    final handle = await source.open();
    final List<int> bytes;
    String? extension;
    try {
      final size = await handle.length();
      if (size <= 0 || size > maxImageBytes) {
        throw const FormatException('头像图片必须非空且不超过 16 MiB。');
      }
      final data = await handle.read(size);
      bytes = data;
      try {
        final decoder = img.findDecoderForData(data);
        final format = decoder?.format.name;
        final info = format != null && kAvatarExtensions.contains(format)
            ? decoder?.startDecode(data)
            : null;
        if (info != null && info.width > 0 && info.height > 0 &&
            info.width * info.height <= 24000000 &&
            decoder?.decodeFrame(0) != null) {
          extension = format;
        }
      } catch (_) {
        // 编解码器可能抛底层异常；不泄露源路径或内容。
      }
    } finally {
      await handle.close();
    }
    if (extension == null) {
      throw const FormatException('头像必须是受支持的图片，且不超过 2400 万像素。');
    }
    final fileName = '${avatarBaseName(cardNumber)}-${const Uuid().v4()}.$extension';
    await directory.create(recursive: true);
    final target = File(pathOf(fileName));
    await target.create(exclusive: true);
    try {
      await target.writeAsBytes(bytes, flush: true);
    } catch (_) {
      await _deleteQuietly(target);
      rethrow;
    }
    return fileName;
  }

  /// 仅复制仍被账号引用的旧图片；不覆盖共享目录，也不移动旧文件。
  Future<void> copyLegacy(Directory legacy, String fileName) async {
    final source = AccountAvatarStore(legacy).resolve(fileName);
    if (source == null || resolve(fileName) != null) return;
    final target = File(pathOf(fileName));
    await directory.create(recursive: true);
    await target.create(exclusive: true);
    try {
      await File(source).openRead().pipe(target.openWrite());
    } catch (_) {
      await _deleteQuietly(target);
      rethrow;
    }
  }

  /// 删除指定头像文件（「移除头像」）。
  Future<void> remove(String fileName) async {
    final path = resolve(fileName);
    if (path != null) await _deleteQuietly(File(path));
  }

  /// 删除失败（被占用 / 权限）不抛：头像字段已清空，界面照样回退。
  Future<void> _deleteQuietly(File file) async {
    try {
      await file.delete();
    } catch (_) {
      // 落盘尽力而为
    }
  }
}
