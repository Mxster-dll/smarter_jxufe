/// 分数估计 · 备忘录图片的本地文件存储。
///
/// 目录结构：`<应用私有目录>/ge_memos/<账号>/<课程 id>/<uuid>.<扩展名>`，
/// 课程 JSON 里只存文件名（见 `domain/ge_memo.dart`）。
/// 目录由调用方注入 → 可单测（同 `AccountAvatarStore`）。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../domain/ge_memo.dart';

const geMemoPreviewMaxBytes = 4 * 1024 * 1024;

class GeMemoStore {
  GeMemoStore(this.directory);

  /// 根目录（通常是应用私有目录下的 `ge_memos/`）。
  final Directory directory;

  static bool _isFileName(String name) =>
      RegExp(r'^[A-Za-z0-9_-]+[.][A-Za-z0-9]+$').hasMatch(name);

  /// 某账号某课程的图片目录（不保证存在）。
  Directory courseDir(String account, String courseId) => Directory(
    p.join(
      directory.path,
      geMemoSafeSegment(account),
      geMemoSafeSegment(courseId),
    ),
  );

  /// 文件名 → 绝对路径（不校验存在性）。
  String pathOf(String account, String courseId, String fileName) =>
      p.join(courseDir(account, courseId).path, fileName);

  /// 文件存在时返回绝对路径，否则 null（→ 界面回退占位图）。
  String? resolve(String account, String courseId, String fileName) {
    if (!_isFileName(fileName)) return null;
    final file = File(pathOf(account, courseId, fileName));
    try {
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      // Permit a configured data-root alias, but reject links inside the store.
      final expected = p.join(
        directory.absolute.parent.resolveSymbolicLinksSync(),
        p.basename(directory.absolute.path),
        geMemoSafeSegment(account),
        geMemoSafeSegment(courseId),
        fileName,
      );
      if (!p.equals(file.resolveSymbolicLinksSync(), expected)) return null;
    } on FileSystemException {
      return null;
    }
    return file.absolute.path;
  }

  /// Reads a registered image for a bounded CLI preview.
  ///
  /// Account, course, and file entries must be real filesystem entries. The
  /// data root itself may be a configured directory alias.
  Future<({String mimeType, Uint8List bytes})?> readImagePreview(
    String account,
    String courseId,
    String fileName,
  ) async {
    if (!_isFileName(fileName)) return null;

    final String rootPath;
    try {
      rootPath = await directory.resolveSymbolicLinks();
    } on FileSystemException {
      return null;
    }
    final accountDir = Directory(p.join(rootPath, geMemoSafeSegment(account)));
    final courseDir = Directory(p.join(
      accountDir.path,
      geMemoSafeSegment(courseId),
    ));
    final imageFile = File(p.join(courseDir.path, fileName));
    if (await FileSystemEntity.type(
          accountDir.path,
          followLinks: false,
        ) !=
        FileSystemEntityType.directory ||
        await FileSystemEntity.type(
          courseDir.path,
          followLinks: false,
        ) !=
        FileSystemEntityType.directory ||
        await FileSystemEntity.type(
          imageFile.path,
          followLinks: false,
        ) !=
        FileSystemEntityType.file) {
      return null;
    }

    final Uint8List bytes;
    try {
      final file = await imageFile.open();
      try {
        final size = await file.length();
        if (size <= 0 || size > geMemoPreviewMaxBytes) {
          if (size > geMemoPreviewMaxBytes) {
            throw const FormatException('图片超过 4 MiB 预览上限。');
          }
          return null;
        }
        bytes = await file.read(geMemoPreviewMaxBytes + 1);
        if (bytes.length != size) return null;
      } finally {
        await file.close();
      }
    } on FileSystemException {
      return null;
    }

    final String? mimeType;
    try {
      mimeType = switch (img.findFormatForData(bytes).name) {
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        'gif' => 'image/gif',
        'bmp' => 'image/bmp',
        'webp' => 'image/webp',
        _ => null,
      };
    } catch (_) {
      throw const FormatException('本地备忘录图片格式无法识别。');
    }
    if (mimeType == null) {
      throw const FormatException('本地备忘录图片格式无法识别。');
    }
    return (mimeType: mimeType, bytes: bytes);
  }

  /// 落盘一张图片，返回文件名。
  ///
  /// [fileName] 可指定（测试用）；缺省生成 `<uuid>.<ext>`，因此
  /// **同名图片可以共存**（备忘录是多图网格，允许重复添加同一张图）。
  Future<String> save({
    required String account,
    required String courseId,
    required Uint8List bytes,
    required String ext,
    String? fileName,
  }) async {
    final dir = courseDir(account, courseId);
    if (!dir.existsSync()) await dir.create(recursive: true);
    final name = (fileName == null || fileName.isEmpty)
        ? '${const Uuid().v4()}.${geMemoNormalizeExt('x.$ext')}'
        : fileName;
    if (!_isFileName(name)) throw ArgumentError.value(name, 'fileName');
    await File(p.join(dir.path, name)).writeAsBytes(bytes, flush: true);
    return name;
  }

  /// 删除一张图片（不存在 / 被占用都不抛：记录已摘掉，界面照常）。
  Future<void> remove({
    required String account,
    required String courseId,
    required String fileName,
  }) async {
    if (!_isFileName(fileName)) return;
    await _deleteQuietly(File(pathOf(account, courseId, fileName)));
  }

  /// 删除该课程的全部图片文件（清空备忘录 / 删除课程时调用）。
  Future<void> removeAllOfCourse(String account, String courseId) async {
    final dir = courseDir(account, courseId);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is File) await _deleteQuietly(entity);
    }
  }

  /// Preserve old GUI images while moving both frontends to the data directory.
  /// Only the old store's account/course/file layout is copied; originals stay put.
  Future<void> copyLegacyFrom(Directory legacy) async {
    if (p.equals(p.absolute(legacy.path), p.absolute(directory.path)) ||
        !await legacy.exists()) {
      return;
    }
    final marker = File(p.join(directory.path, '.legacy-copied'));
    if (await marker.exists()) return;
    await for (final account in legacy.list(followLinks: false)) {
      final accountName = p.basename(account.path);
      if (account is! Directory || accountName != geMemoSafeSegment(accountName)) continue;
      await for (final course in account.list(followLinks: false)) {
        final courseId = p.basename(course.path);
        if (course is! Directory || courseId != geMemoSafeSegment(courseId)) continue;
        await for (final image in course.list(followLinks: false)) {
          final name = p.basename(image.path);
          if (image is! File || !_isFileName(name)) continue;
          final target = File(pathOf(accountName, courseId, name));
          if (await FileSystemEntity.type(target.path, followLinks: false) !=
              FileSystemEntityType.notFound) {
            continue;
          }
          await target.parent.create(recursive: true);
          await image.copy(target.path);
        }
      }
    }
    await marker.create(recursive: true);
  }

  /// 删除该账号的全部备忘录图片（删除账号时调用）。
  Future<void> removeAllOfAccount(String account) async {
    final dir = Directory(p.join(directory.path, geMemoSafeSegment(account)));
    if (!dir.existsSync()) return;
    await _deleteQuietly(dir);
  }

  /// 该课程已占用的字节数（0 = 目录不存在）。
  int bytesOf(String account, String courseId) {
    final dir = courseDir(account, courseId);
    if (!dir.existsSync()) return 0;
    var total = 0;
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      try {
        total += entity.lengthSync();
      } catch (_) {
        // 统计失败不影响主流程
      }
    }
    return total;
  }

  /// 删除失败（被占用 / 权限）不抛：记录已摘掉，界面照常。
  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      await entity.delete(recursive: entity is Directory);
    } catch (_) {
      // 落盘尽力而为
    }
  }
}
