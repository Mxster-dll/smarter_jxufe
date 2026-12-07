import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/cdp_page_snapshot.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_session.dart';

void main() {
  group('learning page snapshot probe', () {
    const document = (
      frameId: 'main',
      loaderId: 'learning-home',
      url: 'https://i.chaoxing.com/base',
    );
    const snapshot = {
      'title': '学习空间',
      'text': '课程目录',
      'headings': ['课程目录'],
      'links': [],
      'controls': [],
      'valuesIncluded': false,
      'truncated': {
        'text': false,
        'headings': false,
        'links': false,
        'controls': false,
      },
      'frames': [],
      'framesTruncated': false,
    };

    test('uses only the verified isolated world and projects its result', () async {
      final commands = <String>[];
      final result = await readCdpPageSnapshot(
        currentDocument: () async => document,
        send: (method, params) async {
          commands.add(method);
          if (method == 'Page.createIsolatedWorld') {
            expect(params['frameId'], 'main');
            expect(params.containsKey('grantUniveralAccess'), isFalse);
            return {'executionContextId': 12};
          }
          expect(method, 'Runtime.evaluate');
          expect(params['contextId'], 12);
          expect(params['userGesture'], isFalse);
          expect(params['expression'], contains(r'/\s+/g'));
          expect(params['expression'], contains('const maxItems = 200;'));
          return {
            'result': {'value': {...snapshot, 'url': 'synthetic-private-url'}},
          };
        },
      );
      expect(commands, [
        'Page.createIsolatedWorld',
        'Runtime.evaluate',
      ]);
      expect(result, snapshot);
    });

    test('raises the per-category snapshot limit only when explicitly requested', () async {
      String? expression;
      await readCdpPageSnapshot(
        currentDocument: () async => document,
        limit: 350,
        send: (method, params) async {
          if (method == 'Page.createIsolatedWorld') {
            return {'executionContextId': 12};
          }
          expression = params['expression'] as String;
          return {'result': {'value': snapshot}};
        },
      );
      expect(expression, contains('const maxItems = 350;'));
    });

    test('projects a flat bounded child summary without frame identity', () async {
      final child = {
        ...snapshot,
        'title': '课程内容',
        'text': List.filled(5001, '字').join(),
        'headings': ['本周学习任务'],
        'url': 'https://example.invalid/private',
        'frameId': 'synthetic-frame',
        'loaderId': 'synthetic-loader',
        'frames': [{'title': 'unexpected nested summary'}],
      };
      final commands = <String>[];
      final result = await readCdpPageSnapshot(
        currentDocument: () async => document,
        send: (method, params) async {
          commands.add(method);
          if (method == 'Page.createIsolatedWorld') {
            expect(params['frameId'], 'main');
            return {'executionContextId': 12};
          }
          expect(method, 'Runtime.evaluate');
          expect(params['contextId'], 12);
          return {'result': {'value': {...snapshot, 'frames': [child]}}};
        },
      );
      expect(commands, ['Page.createIsolatedWorld', 'Runtime.evaluate']);
      expect(result['framesTruncated'], isFalse);
      final frame = (result['frames'] as List).single as Map;
      expect(frame['title'], '课程内容');
      expect(frame['headings'], ['本周学习任务']);
      expect(frame['text'], hasLength(5000));
      expect((frame['truncated'] as Map)['text'], isTrue);
      for (final key in ['url', 'frameId', 'loaderId', 'frames']) {
        expect(frame, isNot(contains(key)));
      }
      expect(() => projectCdpPageSnapshot({
        ...snapshot,
        'frames': [{...snapshot, 'headings': ['one', 'two']}],
      }, maxItems: 1), throwsStateError);
      expect(() => projectCdpPageSnapshot({
        ...snapshot,
        'frames': List.filled(11, child),
      }), throwsStateError);
    });

    test('opts into ordinary values while the probe excludes sensitive control types', () async {
      String? expression;
      await readCdpPageSnapshot(
        currentDocument: () async => document,
        includeValues: true,
        send: (method, params) async {
          if (method == 'Page.createIsolatedWorld') {
            return {'executionContextId': 12};
          }
          expression = params['expression'] as String;
          return {'result': {'value': {...snapshot, 'valuesIncluded': true}}};
        },
      );
      expect(expression, contains('const includeValues = true;'));
      expect(expression, contains("return 'textarea'"));
      expect(expression, contains("return 'contenteditable'"));
      expect(expression, contains("['text','search','email','url','tel','number','date'"));
      expect(expression, isNot(contains("'password'")));
      expect(expression, isNot(contains("'hidden'")));
      expect(expression, isNot(contains("'file'")));
      expect(expression, isNot(contains("'checkbox'")));
      expect(expression, isNot(contains("'radio'")));
      expect(expression, contains('option.label || option.textContent'));
    });

    test('discards the result when the main document becomes a login page', () async {
      var redirected = false;
      await expectLater(
        readCdpPageSnapshot(
          currentDocument: () async {
            if (redirected) throw const ChaoxingBrowserAuthenticationRequired();
            return document;
          },
          send: (method, _) async {
            if (method == 'Page.createIsolatedWorld') {
              return {'executionContextId': 12};
            }
            expect(method, 'Runtime.evaluate');
            redirected = true;
            return {'result': {'value': snapshot}};
          },
        ),
        throwsA(isA<ChaoxingBrowserAuthenticationRequired>()),
      );
    });
  });

  group('ChaoxingBrowserSession', () {
    test('reads history state without action opt-in and rejects reads after close', () async {
      final session = ChaoxingBrowserSession(driver: _FakeChaoxingBrowserDriver());

      expect(await session.historyState(), (canGoBack: false, canGoForward: true));
      await session.close();
      expect(session.historyState, throwsStateError);
    });

    test('reads the current learning page summary without enabling actions', () async {
      final session = ChaoxingBrowserSession(driver: _FakeChaoxingBrowserDriver());
      addTearDown(session.close);

      expect(await session.snapshot(), {
        'title': '学习空间',
        'headings': ['课程目录'],
      });
      await session.close();
      expect(() => session.snapshot(), throwsStateError);
    });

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
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files) async =>
      {'ok': true, 'fileCount': files.length};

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
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) async => const {
    'title': '学习空间',
    'headings': ['课程目录'],
  };

  @override
  Future<Uint8List> screenshot() async => Uint8List(0);

  @override
  Future<BrowserHistoryState> historyState() async =>
      (canGoBack: false, canGoForward: true);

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
  Future<void> pressKey(String key) async {}

  @override
  Future<void> close() async {
    closed = true;
  }
}
