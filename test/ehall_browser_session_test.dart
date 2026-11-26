import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';

void main() {
  group('EhallBrowserSession navigation boundary', () {
    test('allows only HTTP(S) pages on the ehall origin', () {
      expect(
        EhallBrowserSession.isAllowedTarget(
          'http://ehall.jxufe.edu.cn/new/index.html?x=1',
        ),
        isTrue,
      );
      expect(
        EhallBrowserSession.isAllowedTarget(
          'https://ehall.jxufe.edu.cn/new/index.html',
        ),
        isTrue,
      );
      expect(
        EhallBrowserSession.isAllowedTarget('https://example.com/'),
        isFalse,
      );
      expect(
        EhallBrowserSession.isAllowedTarget(
          'http://ehall.jxufe.edu.cn.evil.example/',
        ),
        isFalse,
      );
      expect(
        EhallBrowserSession.isAllowedTarget('javascript:alert(1)'),
        isFalse,
      );
      expect(
        EhallBrowserSession.isAllowedTarget('http://user@ehall.jxufe.edu.cn/'),
        isFalse,
      );
    });
  });

  group('EhallBrowserSession page actions', () {
    test('denies eval and click unless explicitly enabled', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);

      expect(
        () => session.evaluate('1 + 1'),
        throwsA(isA<BrowserActionNotAllowed>()),
      );
      expect(
        () => session.click('#submit'),
        throwsA(isA<BrowserActionNotAllowed>()),
      );
      expect(driver.evaluated, isEmpty);
      expect(driver.clicked, isEmpty);
    });

    test('forwards eval and click only when explicitly enabled', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver, allowActions: true);

      expect(await session.evaluate('1 + 1'), 2);
      expect(await session.click('#submit'), 'clicked:#submit');
      expect(driver.evaluated, ['1 + 1']);
      expect(driver.clicked, ['#submit']);
    });
  });
}

class _FakeDriver implements EhallBrowserDriver {
  final evaluated = <String>[];
  final clicked = <String>[];

  @override
  Future<String> navigate(String url) async => url;

  @override
  Future<String> source() async => '<html></html>';

  @override
  Future<Map<String, Object?>> dom() async => {'title': 'test'};

  @override
  Future<Object?> evaluate(String expression) async {
    evaluated.add(expression);
    return 2;
  }

  @override
  Future<Object?> click(String selector) async {
    clicked.add(selector);
    return 'clicked:$selector';
  }

  @override
  Future<void> close() async {}
}
