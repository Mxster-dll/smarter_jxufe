import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_session.dart';

void main() {
  group('ChaoxingBrowserSession', () {
    test('allows navigation only to HTTPS Chaoxing pages', () async {
      final driver = _FakeChaoxingBrowserDriver();
      final session = ChaoxingBrowserSession(driver: driver);

      expect(
        await session.navigate('https://mooc1.chaoxing.com/mycourse/'),
        'https://mooc1.chaoxing.com/mycourse/',
      );
      await expectLater(
        session.navigate('https://chaoxing.com.evil.test/'),
        throwsFormatException,
      );
      expect(driver.navigations, ['https://mooc1.chaoxing.com/mycourse/']);
      await session.close();
    });

    test('closes the session when navigation redirects outside Chaoxing', () async {
      final driver = _FakeChaoxingBrowserDriver()
        ..landingUrl = 'https://outside.example.test/';
      final session = ChaoxingBrowserSession(driver: driver);

      await expectLater(
        session.navigate('https://i.chaoxing.com/base'),
        throwsFormatException,
      );
      expect(driver.closed, isTrue);
      expect(() => session.source(), throwsStateError);
    });

    test('requires explicit opt-in for page scripts and clicks', () async {
      final driver = _FakeChaoxingBrowserDriver();
      final session = ChaoxingBrowserSession(driver: driver);

      expect(
        () => session.evaluate('1 + 1'),
        throwsA(isA<BrowserActionNotAllowed>()),
      );
      expect(
        () => session.click('#submit'),
        throwsA(isA<BrowserActionNotAllowed>()),
      );
      expect(driver.evaluations, isEmpty);
      expect(driver.clicks, isEmpty);
      await session.close();
    });
  });
}

class _FakeChaoxingBrowserDriver implements ChaoxingBrowserDriver {
  final navigations = <String>[];
  final evaluations = <String>[];
  final clicks = <String>[];
  String? landingUrl;
  bool closed = false;

  @override
  Future<String> navigate(String url) async {
    navigations.add(url);
    return landingUrl ?? url;
  }

  @override
  Future<String> source() async => '<html></html>';

  @override
  Future<Map<String, Object?>> dom() async => const {};

  @override
  Future<Uint8List> screenshot() async => Uint8List(0);

  @override
  Future<bool> back() async => false;

  @override
  Future<bool> forward() async => false;

  @override
  Future<bool> reload() async => false;

  @override
  Future<Object?> evaluate(String expression) async {
    evaluations.add(expression);
    return null;
  }

  @override
  Future<Object?> click(String selector) async {
    clicks.add(selector);
    return null;
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}
