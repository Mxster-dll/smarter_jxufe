import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_navigation.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_reload.dart';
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

    test('captures the current page without enabling page actions', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);

      expect(await session.screenshot(), [1, 2, 3]);
    });

    test('forwards browser-native history navigation without action opt-in', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);

      expect(await session.back(), isTrue);
      expect(await session.forward(), isTrue);
      expect(await session.reload(), isTrue);
      expect(driver.historyMoves, ['back', 'forward', 'reload']);
    });
  });

  group('EhallBrowserNavigation', () {
    const requested = 'https://ehall.jxufe.edu.cn/';
    const landing = 'https://ehall.jxufe.edu.cn/new/index.html';
    late EhallBrowserNavigation navigation;
    late Completer<Map<String, Object?>> response;
    late Map<String, Object?> frame;
    late List<String> calls;

    setUp(() {
      navigation = EhallBrowserNavigation(
        isAllowedTarget: EhallBrowserSession.isAllowedTarget,
      );
      response = Completer<Map<String, Object?>>();
      frame = {'id': 'main', 'loaderId': 'next', 'url': landing};
      calls = [];
    });

    Future<Map<String, Object?>> send(
      String method,
      Map<String, Object?> params,
    ) async {
      calls.add(method);
      if (method == 'Page.navigate') {
        expect(params, {'url': requested});
        return response.future;
      }
      expect(method, 'Page.getFrameTree');
      return {'frameTree': {'frame': frame}};
    }

    void load(String frameId, String loaderId, {String name = 'load'}) {
      navigation.onLifecycleEvent({
        'frameId': frameId, 'loaderId': loaderId, 'name': name,
      });
    }

    test('waits for the matching document, returning the redirect landing', () async {
      final result = navigation.run(requested, send);
      load('main', 'previous');
      load('child', 'next');
      response.complete({'frameId': 'main', 'loaderId': 'next'});
      load('main', 'next', name: 'DOMContentLoaded');
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['Page.navigate']);
      load('main', 'next');
      expect(await result, landing);
    });

    test('handles load before the navigate response without losing the event', () async {
      final result = navigation.run(requested, send);
      load('main', 'next');
      response.complete({'frameId': 'main', 'loaderId': 'next'});
      expect(await result, landing);
    });

    test('same-document navigation omits query and fragment', () async {
      frame['url'] = '$landing?ticket=synthetic#fragment';
      final result = navigation.run(requested, send);
      response.complete({'frameId': 'main'});
      expect(await result, landing);
    });

    for (final (label, invalidFrame) in <(String, Map<String, Object?>)>[
      ('off-portal page', {'url': 'https://example.org/cas?ticket=synthetic'}),
      ('authentication callback', {
        'url': 'https://ehall.jxufe.edu.cn/amp-auth-adapter/loginSuccess?ticket=synthetic',
      }),
      ('superseded loader', {'loaderId': 'superseded'}),
      ('error page', {'unreachableUrl': landing}),
    ]) {
      test('does not report a successful landing for $label', () async {
        frame.addAll(invalidFrame);
        final result = navigation.run(requested, send);
        final failure = expectLater(result, throwsStateError);
        load('main', 'next');
        response.complete({'frameId': 'main', 'loaderId': 'next'});
        await failure;
      });
    }

    test('aborts the load wait on disconnect', () async {
      final result = navigation.run(requested, send);
      final failure = expectLater(result, throwsStateError);
      response.complete({'frameId': 'main', 'loaderId': 'next'});
      navigation.onDisconnect();
      await failure;
    });
  });

  group('EhallBrowserReload', () {
    late EhallBrowserReload reload;
    late List<(String, Map<String, Object?>)> calls;
    late Map<String, Object?> frame;

    setUp(() {
      reload = EhallBrowserReload(
        isAllowedTarget: EhallBrowserSession.isAllowedTarget,
      );
      calls = [];
      frame = {
        'url': 'https://ehall.jxufe.edu.cn/new/index.html',
        'id': 'main',
        'loaderId': 'current-document',
      };
    });

    void observe(
      String method, {
      String frameId = 'main',
      String type = 'Document',
    }) {
      reload.onRequest({
        'type': type,
        'frameId': frameId,
        'loaderId': 'current-document',
        'request': {'method': method},
      });
    }

    Future<Map<String, Object?>> send(
      String method,
      Map<String, Object?> params,
    ) async {
      calls.add((method, params));
      return method == 'Page.getFrameTree'
          ? {'frameTree': {'frame': frame}}
          : {};
    }

    test('native reload is tied to the current GET document', () async {
      observe('GET');
      observe('POST', type: 'Fetch');
      expect(await reload.run(send), isTrue);
      expect(calls.map((call) => call.$1), ['Page.getFrameTree', 'Page.reload']);
      expect(calls.map((call) => call.$2), [
        <String, Object?>{},
        {'loaderId': 'current-document'},
      ]);
    });

    test('skips unknown or POST documents, including after a redirect', () async {
      expect(await reload.run(send), isFalse);
      observe('GET');
      observe('POST');
      expect(await reload.run(send), isFalse);
      expect(calls.map((call) => call.$1), everyElement('Page.getFrameTree'));
      observe('GET');
      expect(await reload.run(send), isTrue);
    });

    test('skips non-portal, failed and unrelated frame documents', () async {
      observe('GET', frameId: 'subframe');
      expect(await reload.run(send), isFalse);
      observe('GET');
      frame['unreachableUrl'] = frame['url'];
      expect(await reload.run(send), isFalse);
      frame.remove('unreachableUrl');
      frame['url'] = 'https://example.org/';
      expect(await reload.run(send), isFalse);
      expect(calls.map((call) => call.$1), everyElement('Page.getFrameTree'));
    });
  });
}

class _FakeDriver implements EhallBrowserDriver {
  final evaluated = <String>[];
  final clicked = <String>[];
  final historyMoves = <String>[];

  @override
  Future<String> navigate(String url) async => url;

  @override
  Future<String> source() async => '<html></html>';

  @override
  Future<Map<String, Object?>> dom() async => {'title': 'test'};

  @override
  Future<Uint8List> screenshot() async => Uint8List.fromList([1, 2, 3]);

  @override
  Future<bool> back() async {
    historyMoves.add('back');
    return true;
  }

  @override
  Future<bool> forward() async {
    historyMoves.add('forward');
    return true;
  }

  @override
  Future<bool> reload() async {
    historyMoves.add('reload');
    return true;
  }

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
