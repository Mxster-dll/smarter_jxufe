import 'dart:typed_data';

import '../domain/ge_memo.dart';
import '../domain/ge_models.dart';
import 'ge_memo_importer.dart';
import 'ge_memo_store.dart';
import 'ge_store.dart';

/// Account-scoped memo changes shared by the GUI and CLI.
class GeMemoApplication {
  GeMemoApplication({
    required this.account,
    required this.loadStore,
    required this.loadImages,
  });

  final String account;
  final Future<GeStore> Function() loadStore;
  final Future<GeMemoStore> Function() loadImages;

  Future<GeMemo> read(String courseId) async {
    final courses = await (await loadStore()).loadCourses();
    return courses[_courseIndex(courses, courseId)].memo;
  }

  Future<GeMemo> setText(String courseId, String text) =>
      _change(courseId, (memo) => memo.copyWith(text: text));

  Future<({GeMemo memo, GeMemoImportResult result})> addImages(
    String courseId, List<GeMemoSourceFile> sources,
  ) async {
    final before = await read(courseId);
    final images = await loadImages();
    final result = await importGeMemoImages(
      store: images, account: account, courseId: courseId,
      sources: sources, remainingSlots: before.remainingSlots,
    );
    if (result.added.isEmpty) return (memo: await read(courseId), result: result);
    var kept = <GeMemoImage>[];
    try {
      final memo = await _change(courseId, (latest) {
        kept = result.added.take(latest.remainingSlots).toList();
        return latest.copyWith(images: [...latest.images, ...kept]);
      });
      await _removeFiles(images, courseId, result.added.skip(kept.length));
      return (memo: memo, result: GeMemoImportResult(
        added: kept,
        skipped: [
          ...result.skipped,
          for (final image in result.added.skip(kept.length))
            GeMemoImportSkip(image.fileName, GeMemoSkipReason.overLimit),
        ],
      ));
    } catch (_) {
      await _removeFiles(images, courseId, result.added);
      rethrow;
    }
  }

  Future<String?> imagePath(String courseId, String name) async {
    _requireImage(await read(courseId), name);
    return (await loadImages()).resolve(account, courseId, name);
  }

  Future<({String mimeType, Uint8List bytes})?> imagePreview(
    String courseId,
    String name,
  ) async {
    _requireImage(await read(courseId), name);
    return (await loadImages()).readImagePreview(account, courseId, name);
  }

  Future<GeMemo> removeImage(String courseId, String name) async {
    final images = await loadImages();
    final memo = await _change(courseId, (latest) {
      _requireImage(latest, name);
      return latest.copyWith(images: [
        for (final image in latest.images)
          if (image.fileName != name) image,
      ]);
    });
    await images.remove(account: account, courseId: courseId, fileName: name);
    return memo;
  }

  Future<void> _removeFiles(GeMemoStore store, String id, Iterable<GeMemoImage> images) async {
    for (final image in images) {
      await store.remove(account: account, courseId: id, fileName: image.fileName);
    }
  }

  Future<GeMemo> _change(String courseId, GeMemo Function(GeMemo) change) async {
    final store = await loadStore();
    return store.editCourses((courses) {
      final index = _courseIndex(courses, courseId);
      final course = courses[index];
      final memo = change(course.memo);
      if (memo != course.memo) courses[index] = course.copyWith(memo: memo);
      return memo;
    });
  }

  static int _courseIndex(List<GeCourse> courses, String id) {
    final index = courses.indexWhere((course) => course.id == id);
    if (index < 0) throw StateError('课程不存在：$id');
    return index;
  }

  static void _requireImage(GeMemo memo, String name) {
    if (!memo.images.any((image) => image.fileName == name)) {
      throw StateError('备忘录中没有这张图片：$name');
    }
  }
}
