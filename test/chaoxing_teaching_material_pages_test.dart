import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/teaching_material_pages.dart';

void main() {
  group('parseTeachingMaterialProbe', () {
    test('accepts a reader-reported complete numbered page list', () {
      final pages = parseTeachingMaterialProbe('''
        {"pageCount":2,"pages":[
          {"number":2,"url":"https://mooc1.chaoxing.com/p/2.png"},
          {"number":1,"url":"https://mooc1.chaoxing.com/p/1.png"}
        ]}
      ''');
      expect(pages.map((page) => page.number), [1, 2]);
    });

    test('refuses absent reader count and visible-page-only results', () {
      expect(() => parseTeachingMaterialProbe({'pages': [
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/p/1.png'},
      ]}), throwsFormatException);
      expect(() => parseTeachingMaterialProbe({'pageCount': 2, 'pages': [
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/p/1.png'},
      ]}), throwsFormatException);
    });

    test('refuses a numbered-anchor gap even when every returned anchor has an image', () {
      expect(() => parseTeachingMaterialProbe({'pageCount': 3, 'pages': [
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/p/1.png'},
        {'number': 3, 'url': 'https://mooc1.chaoxing.com/p/3.png'},
      ]}), throwsFormatException);
    });
  });

  group('parseTeachingMaterialPages', () {
    test('returns all pages in reading order, independent of probe order', () {
      final pages = parseTeachingMaterialPages([
        {'number': 2, 'url': 'https://mooc1.chaoxing.com/course/pages/2.png'},
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/course/pages/1.png'},
      ], expectedPageCount: 2);

      expect(pages.map((page) => page.number), [1, 2]);
      expect(pages.map((page) => page.url.path), ['/course/pages/1.png', '/course/pages/2.png']);
    });

    test('rejects empty and partial page sets', () {
      expect(() => parseTeachingMaterialPages([], expectedPageCount: 2), throwsFormatException);
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ], expectedPageCount: 2), throwsFormatException);
    });

    test('rejects duplicate, missing, and out-of-range page numbers', () {
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/2.png'},
      ], expectedPageCount: 2), throwsFormatException);
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        {'number': 3, 'url': 'https://mooc1.chaoxing.com/pages/3.png'},
      ], expectedPageCount: 2), throwsFormatException);
    });

    test('rejects duplicate URLs, non-HTTPS and untrusted origins', () {
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        {'number': 2, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ], expectedPageCount: 2), throwsFormatException);
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        {'number': 2, 'url': 'http://mooc1.chaoxing.com/pages/2.png'},
      ], expectedPageCount: 2), throwsFormatException);
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
        {'number': 2, 'url': 'https://example.invalid/pages/2.png'},
      ], expectedPageCount: 2), throwsFormatException);
    });

    test('rejects ambiguous counts and malformed entries', () {
      expect(() => parseTeachingMaterialPages([
        {'number': 1, 'url': 'https://mooc1.chaoxing.com/pages/1.png'},
      ], expectedPageCount: 0), throwsFormatException);
      expect(() => parseTeachingMaterialPages([null], expectedPageCount: 1), throwsFormatException);
    });
  });
}
