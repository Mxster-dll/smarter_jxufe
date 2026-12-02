import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';

void main() {
  test('counts only a complete reader without downloading or building PDF', () async {
    for (final complete in [true, false]) {
      final browser = _FakeBrowser({
        'pageCount': 2,
        'pages': [
          {'number': 2, 'url': 'https://mooc1.chaoxing.com/pages/2.png'},
          if (complete) {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        ],
      });
      final exporter = ChaoxingTeachingMaterialExporter(
        browserFactory: _FakeBrowserFactory(browser, (_) {}),
        downloadPage: (_, _, _) async => fail('page count must not download images'),
        buildPdf: (_) async => fail('page count must not build a PDF'),
      );
      final count = exporter.pageCount(
        tgc: 'synthetic-ticket',
        course: const ChaoxingCourse(courseId: 'c', classId: 'k', cpi: 'i', name: '示例课程'),
        progress: const ChaoxingCourseProgress(enc: 'synthetic-enc'),
        section: const ChaoxingChapterSection(knowledgeId: 'demo-section'),
      );
      if (complete) {
        expect(await count, 2);
      } else {
        await expectLater(count, throwsFormatException);
      }
      expect(browser.closed, isTrue);
    }
  });

  test('loads ordered preview images with the embedded reader path', () async {
    final browser = _FakeBrowser({
      'pageCount': 2,
      'pages': [
        {'number': 2, 'url': 'https://mooc1.chaoxing.com/pages/2.png'},
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ],
    });
    final exporter = ChaoxingTeachingMaterialExporter(
      browserFactory: _FakeBrowserFactory(browser, (_) {}),
      useEmbeddedStudyPath: true,
      downloadPage: (_, referer, number) async {
        expect(Uri.parse(referer).path, '/mycourse/studentstudy');
        expect(browser.navigated!.queryParameters['refer'], referer);
        return ChaoxingAttachmentFile(
          fileName: 'page.png', mimeType: 'image/png',
          bytes: Uint8List.fromList([number]),
        );
      },
      buildPdf: (_) async => fail('preview must not build a PDF'),
    );
    final images = await exporter.loadImages(
      tgc: 'synthetic-ticket',
      course: const ChaoxingCourse(courseId: 'c', classId: 'k', cpi: 'i', name: '示例课程'),
      progress: const ChaoxingCourseProgress(enc: 'synthetic-enc'),
      section: const ChaoxingChapterSection(knowledgeId: 'demo-section'),
    );
    expect(images.map((image) => image.single), [1, 2]);
    expect(browser.closed, isTrue);
  });

  test('downloads only the requested page after validating the reader sequence', () async {
    final browser = _FakeBrowser({
      'pageCount': 2,
      'pages': [
        {'number': 2, 'url': 'https://mooc1.chaoxing.com/pages/2.png'},
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ],
    });
    final downloaded = <int>[];
    final exporter = ChaoxingTeachingMaterialExporter(
      browserFactory: _FakeBrowserFactory(browser, (_) {}),
      downloadPage: (_, _, number) async {
        downloaded.add(number);
        return ChaoxingAttachmentFile(
          fileName: 'page.png', mimeType: 'image/png',
          bytes: Uint8List.fromList([number]),
        );
      },
      buildPdf: (_) async => fail('a single page must not be converted to PDF'),
    );
    Future<({ChaoxingAttachmentFile file, int pageCount})> read(int page) =>
        exporter.exportPage(
          tgc: 'synthetic-ticket',
          course: const ChaoxingCourse(courseId: 'c', classId: 'k', cpi: 'i', name: '示例课程'),
          progress: const ChaoxingCourseProgress(enc: 'synthetic-enc'),
          section: const ChaoxingChapterSection(knowledgeId: 'demo-section'),
          pageNumber: page,
        );

    final result = await read(2);
    expect(result.file.bytes, [2]);
    expect(result.pageCount, 2);
    expect(browser.closed, isTrue);
    browser.closed = false;
    await expectLater(read(3), throwsA(isA<TeachingMaterialPageOutOfRange>()
        .having((error) => error.pageCount, 'pageCount', 2)));
    expect(downloaded, [2]);
    expect(browser.closed, isTrue);
  });

  test('exports every validated page through the injected browser and downloader', () async {
    final browser = _FakeBrowser({
      'pageCount': 2,
      'pages': [
        {'number': 2, 'url': 'https://mooc1.chaoxing.com/pages/2.png'},
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ],
    });
    String? seenTgc;
    final downloaded = <int>[];
    final exporter = ChaoxingTeachingMaterialExporter(
      browserFactory: _FakeBrowserFactory(browser, (tgc) => seenTgc = tgc),
      downloadPage: (url, referer, pageNumber) async {
        expect(Uri.parse(referer).path, '/mooc-ans/mycourse/studentstudy');
        expect(Uri.parse(referer).queryParameters['chapterId'], 'knowledge-4');
        downloaded.add(pageNumber);
        return ChaoxingAttachmentFile(
          fileName: 'page.png',
          mimeType: 'image/png',
          bytes: Uint8List.fromList([pageNumber]),
        );
      },
      buildPdf: (pages) async {
        expect(pages.map((page) => page.single), [1, 2]);
        return Uint8List.fromList([9, 8, 7]);
      },
    );

    final result = await exporter.export(
      tgc: 'secret-ticket',
      course: const ChaoxingCourse(
        courseId: 'course-1', classId: 'class-2', cpi: 'cpi-3',
        name: '课程',
      ),
      progress: const ChaoxingCourseProgress(enc: 'private-enc'),
      section: const ChaoxingChapterSection(
        name: '课件', knowledgeId: 'knowledge-4',
      ),
    );

    expect(seenTgc, 'secret-ticket');
    expect(downloaded, [1, 2]);
    expect(result, [9, 8, 7]);
    expect(browser.closed, isTrue);
    expect(browser.navigated!.host, 'mooc1.chaoxing.com');
    expect(browser.navigated!.path, '/mycourse/transfer');
    expect(browser.navigated!.queryParameters['moocId'], 'course-1');
    expect(browser.navigated!.queryParameters['clazzid'], 'class-2');
    expect(browser.navigated!.queryParameters['refer'], contains('chapterId=knowledge-4'));
  });

  test('rejects incomplete reader results without downloading pages', () async {
    final browser = _FakeBrowser({
      'pageCount': 2,
      'pages': [
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ],
    });
    var downloads = 0;
    final exporter = ChaoxingTeachingMaterialExporter(
      browserFactory: _FakeBrowserFactory(browser, (_) {}),
      downloadPage: (_, __, ___) async {
        downloads++;
        return ChaoxingAttachmentFile(
          fileName: 'page.png',
          mimeType: 'image/png',
          bytes: Uint8List.fromList([1]),
        );
      },
      buildPdf: (_) async => Uint8List(0),
    );

    await expectLater(
      exporter.export(
        tgc: 'ticket',
        course: const ChaoxingCourse(
          courseId: 'c', classId: 'k', cpi: 'i', name: '课程',
        ),
        progress: const ChaoxingCourseProgress(enc: 'enc'),
        section: const ChaoxingChapterSection(knowledgeId: 'knowledge'),
      ),
      throwsFormatException,
    );
    expect(downloads, 0);
    expect(browser.closed, isTrue);
  });
}

class _FakeBrowserFactory implements ChaoxingTeachingMaterialBrowserFactory {
  _FakeBrowserFactory(this.browser, this.onLaunch);
  final _FakeBrowser browser;
  final void Function(String tgc) onLaunch;

  @override
  Future<ChaoxingTeachingMaterialBrowser> launch({required String tgc}) async {
    onLaunch(tgc);
    return browser;
  }
}

class _FakeBrowser implements ChaoxingTeachingMaterialBrowser {
  _FakeBrowser(this.probe);
  final Object? probe;
  Uri? navigated;
  bool closed = false;

  @override
  Future<void> navigate(Uri url) async => navigated = url;

  @override
  Future<Object?> capturePages() async => probe;

  @override
  Future<void> close() async => closed = true;
}
