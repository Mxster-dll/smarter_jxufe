import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/cdp_get_reload.dart';
import 'package:smarter_jxufe/core/web/cdp_page_navigation.dart';
import 'package:smarter_jxufe/core/web/cdp_page_snapshot.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_navigation.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_portal_entries.dart';

void main() {
  group('EhallBrowserSession navigation boundary', () {
    for (final scheme in ['http', 'https']) {
      for (final fragment in ['section', '/services?tab=synthetic']) {
        test('forwards full $scheme URL with #$fragment for loaderless navigation', () async {
          final requested =
              '$scheme://ehall.jxufe.edu.cn/new/index.html?ticket=synthetic#$fragment';
          final driver = _SyntheticNavigationDriver(landing: requested);
          final session = EhallBrowserSession(driver: driver);

          final result = await session.navigate(requested);

          expect(driver.calls.map((call) => call.$1),
              ['Page.navigate', 'Page.getFrameTree']);
          expect(driver.calls.first.$2, {'url': requested});
          expect(driver.calls.last.$2, isEmpty);
          expect(result, '$scheme://ehall.jxufe.edu.cn/new/index.html');
          expect(result, isNot(contains('synthetic')));
          expect(result, isNot(contains('?')));
          expect(result, isNot(contains('#')));
        });
      }
    }

    for (final target in [
      'https://example.org/#section',
      'https://ehall.jxufe.edu.cn.evil.example/#section',
      'https://ehall.jxufe.edu.cn:8443/#section',
      'http://ehall.jxufe.edu.cn:8080/#section',
      'https://user@ehall.jxufe.edu.cn/#section',
      'javascript:alert(1)#section',
    ]) {
      test('rejects fragment target before CDP: $target', () {
        final driver = _SyntheticNavigationDriver(landing: target);
        final session = EhallBrowserSession(driver: driver);

        expect(() => session.navigate(target), throwsFormatException);
        expect(driver.calls, isEmpty);
      });
    }

    for (final landing in [
      'https://example.org/#section',
      'https://ehall.jxufe.edu.cn:8443/#section',
      'https://user@ehall.jxufe.edu.cn/#section',
      'https://ehall.jxufe.edu.cn/amp-auth-adapter/loginSuccess?ticket=synthetic#section',
    ]) {
      test('rejects unsafe loaderless landing: $landing', () async {
        const requested = 'https://ehall.jxufe.edu.cn/new/index.html#section';
        final driver = _SyntheticNavigationDriver(landing: landing);
        final session = EhallBrowserSession(driver: driver);

        await expectLater(session.navigate(requested), throwsStateError);
        expect(driver.calls.map((call) => call.$1),
            ['Page.navigate', 'Page.getFrameTree']);
      });
    }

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
      expect(
        () => session.clickText('可用应用'),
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
      expect(await session.clickText('可用应用'), 'clicked text:可用应用');
      expect(driver.evaluated, ['1 + 1']);
      expect(driver.clicked, ['#submit']);
    });

    test('captures the current page without enabling page actions', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);

      expect(await session.screenshot(), [1, 2, 3]);
    });

    test('reads portal entries without enabling page actions', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);
      final result = await session.portalEntries();
      expect(result['entries'], hasLength(3));
      expect(driver.evaluated, isEmpty);
      expect(driver.clicked, isEmpty);
      await session.close();
      expect(session.portalEntries, throwsStateError);
    });

    test('forwards browser-native history navigation without action opt-in', () async {
      final driver = _FakeDriver();
      final session = EhallBrowserSession(driver: driver);

      expect(await session.historyState(), (canGoBack: true, canGoForward: false));
      expect(driver.historyMoves, isEmpty);
      expect(await session.back(), isTrue);
      expect(await session.forward(), isTrue);
      expect(await session.reload(), isTrue);
      expect(driver.historyMoves, ['back', 'forward', 'reload']);
    });
  });

  test('portal entry projection reports observations and does not echo raw inputs', () {
    final result = projectEhallPortalEntries({
      'matches': [[0, 'portal_link'], [0, 'portal_link'], [1, 'control'], [2, 'other_link']],
      'navigation': [
        ['课程服务', 'portal_link', false, null],
        ['网上办事大厅', 'portal_link', true, false],
        ['个人空间', 'other_link', false, null],
      ],
      'navigationTruncated': true,
      'truncated': true,
      'url': 'https://example.invalid/?ticket=synthetic-private-value',
      'frames': [
        {
          'matches': [[1, 'portal_link']],
          'navigation': [['个人中心', 'portal_link', true, true]],
          'navigationTruncated': false,
          'truncated': false,
          'url': 'https://example.invalid/?ticket=synthetic-private-frame',
        },
      ],
      'framesTruncated': true,
    });
    expect(result, {
      'entries': [
        {'label': '网上办事大厅', 'observed': true,
          'matchesByKind': {'portal_link': 2, 'other_link': 0, 'control': 0}},
        {'label': '个人中心', 'observed': true,
          'matchesByKind': {'portal_link': 0, 'other_link': 0, 'control': 1}},
        {'label': '网络教学', 'observed': true,
          'matchesByKind': {'portal_link': 0, 'other_link': 1, 'control': 0}},
      ],
      'navigation': [
        {'label': '课程服务', 'kind': 'portal_link', 'disabled': false, 'expanded': null},
        {'label': '网上办事大厅', 'kind': 'portal_link', 'disabled': true, 'expanded': false},
        {'label': '个人空间', 'kind': 'other_link', 'disabled': false, 'expanded': null},
      ],
      'navigationTruncated': true,
      'truncated': true,
      'frames': [
        {
          'entries': [
            {'label': '网上办事大厅', 'observed': false,
              'matchesByKind': {'portal_link': 0, 'other_link': 0, 'control': 0}},
            {'label': '个人中心', 'observed': true,
              'matchesByKind': {'portal_link': 1, 'other_link': 0, 'control': 0}},
            {'label': '网络教学', 'observed': false,
              'matchesByKind': {'portal_link': 0, 'other_link': 0, 'control': 0}},
          ],
          'navigation': [{'label': '个人中心', 'kind': 'portal_link', 'disabled': true, 'expanded': true}],
          'navigationTruncated': false,
          'truncated': false,
        },
      ],
      'framesTruncated': true,
    });
    const emptyDocument = {
      'matches': [],
      'truncated': false,
      'navigation': [],
      'navigationTruncated': false,
    };
    const emptyPage = {
      ...emptyDocument,
      'frames': [],
      'framesTruncated': false,
    };
    final missing = projectEhallPortalEntries(emptyPage);
    expect(missing, containsPair('frames', isEmpty));
    expect((missing['entries'] as List).map((entry) => entry['observed']),
        [false, false, false]);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'matches': [[0, 'synthetic-secret']],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'matches': [[3, 'portal_link']],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'frames': List.filled(11, emptyDocument),
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'frames': [{
        ...emptyDocument,
        'navigation': List.generate(51, (_) => ['课程服务', 'portal_link', false, null]),
      }],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'frames': [{...emptyDocument, 'truncated': 'false'}],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'navigation': [['课程服务', 'javascript_link', false, null]],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'navigation': [[List.filled(201, '超长').join(), 'portal_link', false, null]],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'navigation': List.generate(201, (_) => ['课程服务', 'portal_link', false, null]),
      'navigationTruncated': true,
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'navigation': [['课程服务', 'portal_link', 'false', null]],
    }), throwsStateError);
    expect(() => projectEhallPortalEntries({
      ...emptyPage,
      'navigation': [['课程服务', 'portal_link', false, 'false']],
    }), throwsStateError);
  });

  test('snapshot limits native choices per control and document and strips internal values', () {
    const option = {'label': 'North', 'disabled': false, 'selected': true, 'value': 'private-code'};
    Map<String, Object?> select(List<Object?> options) => {
      'role': 'select', 'label': 'Campus', 'disabled': false, 'selectedOptions': ['North'],
      'options': options, 'multiple': false, 'required': true, 'optionsTruncated': false,
    };
    Map<String, Object?> project(List<Object?> controls) => projectCdpPageSnapshot({
      'title': '', 'text': '', 'headings': [], 'links': [], 'controls': controls, 'truncated': {},
    }, includeValues: true);
    final full = select(List.filled(50, option));
    final data = project(List.filled(4, full));
    expect(data.toString(), isNot(contains('private-code')));
    expect(() => project(List.filled(5, full)), throwsStateError);
    expect(() => project([select(List.filled(51, option))]), throwsStateError);
    expect(() => project([select([{...option, 'selected': 'true'}])]), throwsStateError);
    expect(() => project([{...full, 'optionsTruncated': null}]), throwsStateError);
  });

  test('page snapshot projection keeps semantic fields and drops private fields', () {
    final result = projectCdpPageSnapshot({
      'title': '办事大厅',
      'text': '办理事项',
      'headings': ['服务目录'],
      'links': [
        {
          'label': '学生服务',
          'sameOrigin': true,
          'href': 'https://ehall.example.invalid/?ticket=synthetic-secret',
        },
      ],
      'controls': [
        {
          'role': 'input',
          'label': '学号',
          'disabled': false,
          'checked': null,
          'selectedOptions': <String>[],
          'valueKind': 'text',
          'value': 'synthetic-private-value',
        },
        {
          'role': 'select',
          'label': '校区',
          'disabled': false,
          'checked': null,
          'selectedOptions': ['麦庐园'],
          'valueKind': null,
          'value': 'synthetic-private-option-id',
        },
        {
          'role': 'checkbox',
          'label': '接收通知',
          'disabled': false,
          'checked': true,
          'selectedOptions': <String>[],
          'valueKind': null,
          'value': 'synthetic-checkbox-value',
        },
        {
          'role': 'summary',
          'label': '服务列表',
          'disabled': false,
          'expanded': false,
          'checked': null,
          'selectedOptions': <String>[],
          'aria-controls': 'synthetic-private-target',
        },
        {
          'role': 'input',
          'label': '密码',
          'disabled': false,
          'checked': null,
          'selectedOptions': <String>[],
          'valueKind': null,
          'value': 'synthetic-password',
        },
      ],
      'truncated': {
        'text': false,
        'headings': false,
        'links': false,
        'controls': false,
      },
      'url': 'https://ehall.example.invalid/?ticket=synthetic-secret',
    });

    final json = jsonEncode(result);
    expect(json, contains('学生服务'));
    expect(json, isNot(contains('ehall.example.invalid')));
    expect(json, isNot(contains('synthetic-secret')));
    expect(json, isNot(contains('synthetic-private-value')));
    expect(json, isNot(contains('synthetic-private-option-id')));
    expect(json, isNot(contains('synthetic-checkbox-value')));
    expect(json, isNot(contains('synthetic-password')));
    expect(json, isNot(contains('synthetic-private-target')));
    expect(result['links'], [
      {'label': '学生服务', 'sameOrigin': true},
    ]);
    expect(result['controls'], [
      {'role': 'input', 'label': '学号', 'disabled': false, 'expanded': null, 'checked': null,
        'selectedOptions': <String>[], 'valueKind': 'text', 'value': null},
      {'role': 'select', 'label': '校区', 'disabled': false, 'expanded': null, 'checked': null,
        'selectedOptions': ['麦庐园'], 'valueKind': null, 'value': null},
      {'role': 'checkbox', 'label': '接收通知', 'disabled': false, 'expanded': null, 'checked': true,
        'selectedOptions': <String>[], 'valueKind': null, 'value': null},
      {'role': 'summary', 'label': '服务列表', 'disabled': false, 'expanded': false, 'checked': null,
        'selectedOptions': <String>[], 'valueKind': null, 'value': null},
      {'role': 'input', 'label': '密码', 'disabled': false, 'expanded': null, 'checked': null,
        'selectedOptions': <String>[], 'valueKind': null, 'value': null},
    ]);
  });

  test('page snapshot includes only bounded opted-in eligible control values', () {
    final longValue = List<String>.filled(550, 'x').join();
    final result = projectCdpPageSnapshot({
      'title': '表单',
      'text': '',
      'headings': <String>[],
      'links': <Map<String, Object?>>[],
      'controls': [
        {'role': 'input', 'label': '姓名', 'disabled': false, 'checked': null,
          'selectedOptions': <String>[], 'valueKind': 'text', 'value': longValue},
        {'role': 'textarea', 'label': '说明', 'disabled': false, 'checked': null,
          'selectedOptions': <String>[], 'valueKind': 'textarea', 'value': '普通文本'},
        {'role': 'input', 'label': '密码', 'disabled': false, 'checked': null,
          'selectedOptions': <String>[], 'valueKind': null, 'value': 'secret'},
        {'role': 'input', 'label': '隐藏', 'disabled': false, 'checked': null,
          'selectedOptions': <String>[], 'valueKind': null, 'value': 'hidden'},
        {'role': 'input', 'label': '文件', 'disabled': false, 'checked': null,
          'selectedOptions': <String>[], 'valueKind': null, 'value': 'C:/private'},
        {'role': 'input', 'label': '选择', 'disabled': false, 'checked': true,
          'selectedOptions': <String>[], 'valueKind': null, 'value': 'private-option-id'},
        {'role': 'select', 'label': '校区', 'disabled': false, 'checked': null,
          'selectedOptions': ['麦庐园'], 'valueKind': null, 'value': 'private-campus-id'},
      ],
      'truncated': {'text': false, 'headings': false, 'links': false, 'controls': false},
    }, includeValues: true);

    final controls = result['controls'] as List;
    expect((controls[0] as Map)['value'], hasLength(500));
    expect((controls[1] as Map)['value'], '普通文本');
    for (final index in [2, 3, 4, 5, 6]) {
      expect((controls[index] as Map)['value'], isNull);
    }
    expect(jsonEncode(result), isNot(contains('private-option-id')));
    expect(jsonEncode(result), isNot(contains('private-campus-id')));
  });

  test('page snapshot projection accepts an explicitly raised bounded item limit', () {
    final value = {
      'title': '目录',
      'text': '',
      'headings': List<String>.generate(350, (index) => '标题 $index'),
      'links': List<Map<String, Object?>>.generate(
        350,
        (index) => {'label': '入口 $index', 'sameOrigin': true},
      ),
      'controls': <Map<String, Object?>>[],
      'truncated': {
        'text': false,
        'headings': false,
        'links': false,
        'controls': false,
      },
    };

    final result = projectCdpPageSnapshot(value, maxItems: 350);
    expect((result['headings'] as List), hasLength(350));
    expect((result['links'] as List), hasLength(350));
    expect(
      () => projectCdpPageSnapshot(value, maxItems: 501),
      throwsRangeError,
    );
  });

  group('portal entry browser read', () {
    const document = (
      frameId: 'main', loaderId: 'before', url: 'https://ehall.jxufe.edu.cn/',
    );
    const replacement = (
      frameId: 'main', loaderId: 'after', url: 'https://ehall.jxufe.edu.cn/',
    );

    test('evaluates the fixed probe only in the isolated main-frame context', () async {
      final results = await readEhallPortalEntries(
        currentDocument: () async => document,
        send: (method, params) async {
          if (method == 'Page.createIsolatedWorld') {
            expect(params['frameId'], 'main');
            expect(params.containsKey('grantUniveralAccess'), isFalse);
            return {'executionContextId': 12};
          }
          expect(method, 'Runtime.evaluate');
          expect(params, containsPair('contextId', 12));
          expect(params, containsPair('userGesture', false));
          expect(params, containsPair('expression', ehallPortalEntriesProbe));
          return {'result': {'value': {
            'matches': [[1, 'control']],
            'truncated': false,
            'navigation': [['个人中心', 'control', true, false]],
            'navigationTruncated': false,
            'frames': [],
            'framesTruncated': false,
          }}};
        },
      );
      expect((results['entries'] as List)[1], containsPair('observed', true));
    });

    for (final when in ['Page.createIsolatedWorld', 'Runtime.evaluate']) {
      test('discards results if the same URL reloads during $when', () async {
        var current = document;
        var evaluated = false;
        final read = readEhallPortalEntries(
          currentDocument: () async => current,
          send: (method, _) async {
            if (method == when) current = replacement;
            if (method == 'Page.createIsolatedWorld') return {'executionContextId': 12};
            evaluated = true;
            return {'result': {'value': {
              'matches': [[1, 'control']],
              'truncated': false,
              'navigation': [['个人中心', 'control', false, null]],
              'navigationTruncated': false,
              'frames': [],
              'framesTruncated': false,
            }}};
          },
        );
        await expectLater(read, throwsStateError);
        expect(evaluated, when == 'Runtime.evaluate');
      });
    }

    test('never falls back to the page context when isolation fails', () async {
      await expectLater(readEhallPortalEntries(
        currentDocument: () async => document,
        send: (method, _) async {
          expect(method, 'Page.createIsolatedWorld');
          return {};
        },
      ), throwsStateError);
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

    test('reports a failed page load without exposing the CDP error text', () async {
      final result = navigation.run(requested, send);
      final failure = expectLater(
        result,
        throwsA(isA<CdpPageLoadError>().having(
          (error) => error.message, 'message', '页面导航失败。',
        )),
      );
      response.complete({
        'frameId': 'main', 'errorText': 'net::ERR_BLOCKED_BY_CLIENT',
      });
      await failure;
      expect(calls, ['Page.navigate']);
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

  group('CdpGetReload', () {
    late CdpGetReload reload;
    late List<(String, Map<String, Object?>)> calls;
    late Map<String, Object?> frame;

    setUp(() {
      reload = CdpGetReload(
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

// Exercises session -> portal policy -> shared CDP navigation without a browser.
class _SyntheticNavigationDriver extends _FakeDriver {
  _SyntheticNavigationDriver({required this.landing});

  final String landing;
  final calls = <(String, Map<String, Object?>)>[];
  final _navigation = EhallBrowserNavigation(
    isAllowedTarget: EhallBrowserSession.isAllowedTarget,
  );

  @override
  Future<String> navigate(String url) => _navigation.run(url, (method, params) async {
    calls.add((method, params));
    if (method == 'Page.navigate') {
      // No loaderId and no lifecycle event: a same-document navigation.
      return <String, Object?>{'frameId': 'main'};
    }
    expect(method, 'Page.getFrameTree');
    return <String, Object?>{
      'frameTree': {
        'frame': {'id': 'main', 'loaderId': 'existing', 'url': landing},
      },
    };
  });
}

class _FakeDriver implements EhallBrowserDriver {
  final evaluated = <String>[];
  final clicked = <String>[];
  final historyMoves = <String>[];

  @override
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files) async =>
      {'ok': true, 'fileCount': files.length};

  @override
  Future<String> navigate(String url) async => url;

  @override
  Future<String> source() async => '<html></html>';

  @override
  Future<Map<String, Object?>> dom() async => {'title': 'test'};

  @override
  Future<Map<String, Object?>> portalEntries() async =>
      projectEhallPortalEntries({
        'matches': [],
        'truncated': false,
        'navigation': [],
        'navigationTruncated': false,
        'frames': [],
        'framesTruncated': false,
      });

  @override
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) async =>
      projectCdpPageSnapshot({
        'title': 'test',
        'text': '',
        'headings': [],
        'links': [],
        'controls': [],
        'truncated': {
          'text': false,
          'headings': false,
          'links': false,
          'controls': false,
        },
      }, includeValues: includeValues);

  @override
  Future<Uint8List> screenshot() async => Uint8List.fromList([1, 2, 3]);

  @override
  Future<BrowserHistoryState> historyState() async =>
      (canGoBack: true, canGoForward: false);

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
  Future<Object?> clickText(String label) async => 'clicked text:$label';

  @override
  Future<void> pressKey(String key) async {}

  @override
  Future<void> close() async {}
}
