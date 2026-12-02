import 'dart:typed_data';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/chaoxing/data/teaching_material_pages.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';

/// Browser seam used only by the Chaoxing teaching-material reader.
abstract interface class ChaoxingTeachingMaterialBrowser {
  Future<void> navigate(Uri url);
  Future<Object?> capturePages();
  Future<void> close();
}

abstract interface class ChaoxingTeachingMaterialBrowserFactory {
  Future<ChaoxingTeachingMaterialBrowser> launch({required String tgc});
}

class TeachingMaterialPageOutOfRange extends AppException {
  TeachingMaterialPageOutOfRange(this.pageCount) : super('课件只有 $pageCount 页。');

  final int pageCount;
}

/// Collects and validates the full reader page sequence before downloading.
/// The browser is always closed, including on incomplete or unsafe results.
class ChaoxingTeachingMaterialExporter {
  ChaoxingTeachingMaterialExporter({
    required ChaoxingTeachingMaterialBrowserFactory browserFactory,
    required Future<ChaoxingAttachmentFile> Function(
      String url, String referer, int pageNumber,
    ) downloadPage,
    required Future<Uint8List> Function(List<Uint8List> pages) buildPdf,
    DateTime Function()? now,
  }) : _browserFactory = browserFactory,
       _downloadPage = downloadPage,
       _buildPdf = buildPdf,
       _now = now ?? DateTime.now;

  final ChaoxingTeachingMaterialBrowserFactory _browserFactory;
  final Future<ChaoxingAttachmentFile> Function(String, String, int)
      _downloadPage;
  final Future<Uint8List> Function(List<Uint8List>) _buildPdf;
  final DateTime Function() _now;

  Future<Uint8List> export({
    required String tgc,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
  }) => _withPages(
    tgc: tgc, course: course, progress: progress, section: section,
    read: (pages, referer) async {
      final images = <Uint8List>[];
      for (final page in pages) {
        images.add((await _readPage(page, referer)).bytes);
      }
      return _buildPdf(images);
    },
  );

  Future<({ChaoxingAttachmentFile file, int pageCount})> exportPage({
    required String tgc,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
    required int pageNumber,
  }) => _withPages(
    tgc: tgc, course: course, progress: progress, section: section,
    read: (pages, referer) async {
      if (pageNumber < 1 || pageNumber > pages.length) {
        throw TeachingMaterialPageOutOfRange(pages.length);
      }
      return (
        file: await _readPage(pages[pageNumber - 1], referer),
        pageCount: pages.length,
      );
    },
  );

  Future<ChaoxingAttachmentFile> _readPage(TeachingMaterialPage page, String referer) async {
    final file = await _downloadPage(page.url.toString(), referer, page.number);
    if (!file.isImage) throw FormatException('第 ${page.number} 页没有下载到图片');
    return file;
  }

  Future<T> _withPages<T>({
    required String tgc,
    required ChaoxingCourse course,
    required ChaoxingCourseProgress progress,
    required ChaoxingChapterSection section,
    required Future<T> Function(List<TeachingMaterialPage>, String) read,
  }) async {
    if (tgc.isEmpty || course.courseId.isEmpty || course.classId.isEmpty ||
        course.cpi.isEmpty || progress.enc.isEmpty ||
        section.knowledgeId.isEmpty) {
      throw const FormatException('课件导出所需的会话或章节信息不完整');
    }
    final target = Uri.https('mooc1.chaoxing.com', '/mooc-ans/mycourse/studentstudy', {
      'chapterId': section.knowledgeId,
      'courseId': course.courseId,
      'clazzid': course.classId,
      'cpi': course.cpi,
      'enc': progress.enc,
      'mooc2': '1',
      'hidetype': '0',
      'fanyaVersion': '0',
    });
    final transfer = Uri.https('mooc1.chaoxing.com', '/mycourse/transfer', {
      'moocId': course.courseId,
      'clazzid': course.classId,
      'linkTime': '${_now().millisecondsSinceEpoch}',
      'ut': 's',
      'refer': target.toString(),
    });
    final browser = await _browserFactory.launch(tgc: tgc);
    try {
      await browser.navigate(transfer);
      final pages = parseTeachingMaterialProbe(await browser.capturePages());
      return await read(pages, target.toString());
    } finally {
      await browser.close();
    }
  }
}
