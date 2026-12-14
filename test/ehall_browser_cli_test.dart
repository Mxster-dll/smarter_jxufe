import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/chaoxing_browser_command.dart';
import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';
import 'package:smarter_jxufe/cli/ehall_browser_command.dart';
import 'package:smarter_jxufe/core/web/visible_text_click.dart';
import 'package:smarter_jxufe/core/web/cdp_page_keyboard.dart';
import 'package:smarter_jxufe/core/web/cdp_page_navigation.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_session.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart'
    show EhallBrowserDriver, EhallBrowserSession;
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('visible-text click quotes labels and bounds its DOM scan', () {
    final script = visibleTextClickScript("A'\\nB");
    expect(script, contains(jsonEncode("A'\\nB")));
    expect(script, contains('inspected > 2000'));
    expect(script, contains("error:'ambiguous'"));
    expect(script, contains('matches[0].click()'));
    expect(script, isNot(contains('location.href')));
  });

  test('CDP keyboard accepts a small key allowlist and emits a down/up pair', () async {
    final calls = <({String method, Map<String, Object?> params})>[];
    final keyboard = CdpPageKeyboard(
      send: (method, [params = const {}]) async {
        calls.add((method: method, params: params));
        return <String, Object?>{};
      },
    );

    await keyboard.press('Enter');

    expect(calls, hasLength(2));
    expect(calls.map((call) => call.method), everyElement('Input.dispatchKeyEvent'));
    expect(calls.map((call) => call.params['type']), ['keyDown', 'keyUp']);
    expect(calls.first.params['key'], 'Enter');
    expect(CdpPageKeyboard.supports('F12'), isFalse);
    await expectLater(keyboard.press('F12'), throwsFormatException);
  });

  test('visible-text select uses unique accessible control and option labels', () {
    final script = visibleTextSelectOptionScript('校区', '麦庐园');
    expect(script, contains(jsonEncode('校区')));
    expect(script, contains(jsonEncode('麦庐园')));
    expect(script, contains('inspected > 2000'));
    expect(script, contains("error:'option_ambiguous'"));
    expect(script, contains('element.multiple'));
    expect(script, contains("dispatchEvent(new Event('change'"));
    expect(script, isNot(contains('return option.value')));
  });

  test('visible-text multi-select replaces labels without reading option values', () {
    final script = visibleTextSelectOptionsScript('课程类别', ['必修课', '通识教育']);
    expect(script, contains('select[multiple]'));
    expect(script, contains(jsonEncode('课程类别')));
    expect(script, contains(jsonEncode(['必修课', '通识教育'])));
    expect(script, contains('new Set(wanted)'));
    expect(script, contains('control.required'));
    expect(script, contains('option_ambiguous'));
    expect(script, contains('option_not_found'));
    expect(script, contains('option.selected = next'));
    expect(script, contains("dispatchEvent(new Event('change'"));
    expect(script, contains("return {ok:true}"));
    expect(script, isNot(contains('option.value')));
    expect(script, isNot(contains('selectedOptions')));
  });

  test('visible-text checkbox sets explicit state without returning it', () {
    final script = visibleTextSetCheckboxScript('接收通知', true);
    expect(script, contains(jsonEncode('接收通知')));
    expect(script, contains('input[type="checkbox"]'));
    expect(script, contains('inspected > 2000'));
    expect(script, contains('checkbox.checked = wanted'));
    expect(script, contains("dispatchEvent(new Event('change'"));
    expect(script, isNot(contains('return checkbox.checked')));
  });

  test('visible-text radio selects only a unique visible native control', () {
    final script = visibleTextSelectRadioScript('微信支付');
    expect(script, contains(jsonEncode('微信支付')));
    expect(script, contains('input[type="radio"]'));
    expect(script, contains('inspected > 2000'));
    expect(script, contains('radio.click()'));
    expect(script, contains("error:'ambiguous'"));
    expect(script, isNot(contains('return radio.checked')));
  });

  test('visible-text fill quotes values, bounds scanning, and excludes sensitive controls', () {
    final script = visibleTextFillScript('查询词', 'a"\nsecret');
    expect(script, contains(jsonEncode('查询词')));
    expect(script, contains(jsonEncode('a"\nsecret')));
    expect(script, contains('inspected > 2000'));
    expect(script, contains('value_too_long'));
    expect(script, contains("['text','search','email','url','tel','number', ...temporalTypes]"));
    expect(script, isNot(contains("'password'")));
    expect(script, isNot(contains("'file'")));
    expect(script, contains("return {ok:true}"));
    expect(script, isNot(contains('field.value')));
  });

  test('visible-text fill validates temporal syntax before touching the field', () {
    final script = visibleTextFillScript('@@VALUE@@', '2026-02-30');
    expect(script, contains('const expected = "@@VALUE@@"'));
    expect(script, contains('const nextValue = "2026-02-30"'));
    expect(script, contains("['date','datetime-local','month','week','time']"));
    expect(script, contains('declaredDisabled(element)'));
    expect(script, contains("e.matches(':disabled')"));
    final validation = script.indexOf("error:'invalid_value'");
    expect(validation, greaterThan(script.indexOf('valueProperty.set.call(probe, nextValue)')));
    expect(validation, lessThan(script.indexOf('valueProperty.set.call(field, nextValue)')));
  });

  test('chaoxing browser routes read-only snapshot through its kernel session', () async {
    final kernel = _LearningBrowserKernel();
    final out = StringBuffer();
    final err = StringBuffer();

    final code = await runChaoxingBrowserCli(
      [],
      input: Stream.value(utf8.encode(
        '{"op":"snapshot","selector":"input"}\n'
        '{"op":"snapshot","limit":350}\n'
        '{"op":"portal-entries"}\n'
        '{"op":"close"}\n',
      )),
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async => kernel,
    );

    expect(code, 0);
    expect(err.isEmpty, isTrue);
    final lines = _decodedLines(out);
    expect(lines, hasLength(5));
    expect(lines[0]['event'], 'ready');
    expect(lines[0]['data'], containsPair('allowActions', false));
    expect(lines[1]['error'], containsPair('code', 'invalid_request'));
    expect(lines[2], {
      'ok': true,
      'op': 'snapshot',
      'data': {
        'title': '学习空间',
        'text': '课程目录',
        'limit': 350,
        'frames': _snapshotFrames,
        'framesTruncated': true,
      },
    });
    expect(lines[3]['error'], containsPair('code', 'unknown_operation'));
    expect(lines[4], {'ok': true, 'op': 'close', 'data': null});
    expect(kernel.driver.snapshotCalls, 1);
    expect(kernel.driver.closeCalls, 1);
    expect(kernel.closed, isTrue);
  });

  test('chaoxing browser returns to its configured home without actions', () async {
    final kernel = _LearningBrowserKernel();
    final out = StringBuffer();
    final err = StringBuffer();

    final code = await runChaoxingBrowserCli(
      [],
      input: Stream.value(utf8.encode(
        '{"op":"navigate","url":"https://i.chaoxing.com/courses"}\n'
        '{"op":"home","url":"https://i.chaoxing.com/other"}\n'
        '{"op":"home"}\n',
      )),
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async => kernel,
    );

    expect(code, 0);
    expect(err.isEmpty, isTrue);
    final lines = _decodedLines(out);
    expect(lines[1]['data'], 'https://i.chaoxing.com/courses');
    expect(lines[2]['error'], containsPair('code', 'invalid_request'));
    expect(lines[3], {
      'ok': true, 'op': 'home', 'data': 'https://i.chaoxing.com/base',
    });
    expect(kernel.driver.visited, [
      'https://i.chaoxing.com/courses', 'https://i.chaoxing.com/base',
    ]);
  });

  test('chaoxing browser reports a missing CAS session before ready', () async {
    final directory = await Directory.systemTemp.createTemp('chaoxing_no_auth');
    addTearDown(() => directory.delete(recursive: true));
    final output = StringBuffer();
    final diagnostics = StringBuffer();

    final exitCode = await HttpOverrides.runZoned(
      () => runChaoxingBrowserCli(
        ['--data-dir', directory.path, '--account', '2202500001'],
        input: const Stream<List<int>>.empty(), out: output, err: diagnostics,
      ),
      createHttpClient: (_) => fail('missing session must not request the network'),
    );

    expect(exitCode, 3);
    final response = jsonDecode(output.toString());
    expect(response['ok'], isFalse);
    expect(response['event'], isNull);
    expect(response['error']['code'], 'auth_failed');
    expect(response['error']['details'], {'reason': 'missing_session'});
    expect(response['error']['hint'], contains('login --saved'));
    expect(diagnostics.isEmpty, isTrue);
  });

  test('ehall browser reports a missing CAS session before ready', () async {
    final directory = await Directory.systemTemp.createTemp('ehall_no_auth');
    addTearDown(() => directory.delete(recursive: true));
    final output = StringBuffer();
    final diagnostics = StringBuffer();

    final exitCode = await runEhallBrowserCli(
      ['--data-dir', directory.path, '--account', '2202500001'],
      input: const Stream<List<int>>.empty(), out: output, err: diagnostics,
    );

    expect(exitCode, 3);
    final response = jsonDecode(output.toString());
    expect(response['ok'], isFalse);
    expect(response['event'], isNull);
    expect(response['error']['code'], 'auth_failed');
    expect(response['error']['details'], {'reason': 'missing_session'});
    expect(response['error']['hint'], contains('login --saved'));
    expect(diagnostics.isEmpty, isTrue);
  });

  for (final (name, runBrowser) in [
    ('ehall', runEhallBrowserCli), ('chaoxing', runChaoxingBrowserCli),
  ]) {
    test('$name browser reports navigation failure before ready', () async {
      final kernel = _PageLoadFailureKernel();
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runBrowser(
        [], input: const Stream<List<int>>.empty(), out: out, err: err,
        openKernel: ({dataDir, account}) async => kernel,
      );
      expect(code, 4);
      expect(_decodedLines(out).single, {
        'ok': false,
        'op': null,
        'error': {'code': 'network_failed', 'message': '浏览器未能加载页面。'},
      });
      expect(err.isEmpty, isTrue);
      expect(kernel.closed, isTrue);
    });
  }

  test('ehall browser returns via the configured entry and not the ready URL', () async {
    final kernel = _PortalBrowserKernel();
    final out = StringBuffer();
    final err = StringBuffer();

    final code = await runEhallBrowserCli(
      [],
      input: Stream.value(utf8.encode('{"op":"home"}\n')),
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async => kernel,
    );

    expect(code, 0);
    expect(err.isEmpty, isTrue);
    expect(_decodedLines(out).last, {
      'ok': true, 'op': 'home', 'data': 'http://ehall.jxufe.edu.cn/new/index.html',
    });
  });

  test('ehall browser preserves embedded document summaries in JSONL', () async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runEhallBrowserCli(
      [],
      input: Stream.value(utf8.encode('{"op":"snapshot"}\n')),
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async => _PortalBrowserKernel(),
    );

    expect(code, 0);
    expect(err.isEmpty, isTrue);
    final lines = _decodedLines(out);
    expect(lines, hasLength(2));
    expect(lines.first['data'], containsPair('allowActions', false));
    expect(lines.last, {
      'ok': true,
      'op': 'snapshot',
      'data': {
        'title': '办事大厅',
        'text': '服务目录',
        'frames': _snapshotFrames,
        'framesTruncated': true,
      },
    });
  });

  for (final (name, run, kernel, expected) in <(
    String,
    Future<int> Function(List<String>, {
      required Stream<List<int>> input,
      required StringSink out,
      required StringSink err,
      required Future<AppKernel> Function({String? dataDir, String? account}) openKernel,
    }),
    AppKernel,
    Map<String, bool>,
  )>[
    ('ehall', runEhallBrowserCli, _PortalBrowserKernel(),
      {'canGoBack': true, 'canGoForward': false}),
    ('chaoxing', runChaoxingBrowserCli, _LearningBrowserKernel(),
      {'canGoBack': false, 'canGoForward': true}),
  ]) {
    test('$name browser exposes history state without action opt-in', () async {
      final out = StringBuffer();
      final err = StringBuffer();

      final code = await run(
        [],
        input: Stream.value(utf8.encode(
          '{"op":"history-state","extra":false}\n'
          '{"op":"history-state"}\n',
        )),
        out: out,
        err: err,
        openKernel: ({dataDir, account}) async => kernel,
      );

      expect(code, 0);
      expect(err.isEmpty, isTrue);
      final lines = _decodedLines(out);
      expect(lines, hasLength(3));
      expect(lines.first['data'], containsPair('allowActions', false));
      expect(lines[1]['error'], containsPair('code', 'invalid_request'));
      expect(lines[2], {'ok': true, 'op': 'history-state', 'data': expected});
    });
  }

  group('BrowserJsonlProtocol', () {
    test('supports the generic protocol name with the stable JSONL envelope', () async {
      final output = StringBuffer();
      final protocol = BrowserJsonlProtocol(
        navigate: (url) async => url,
        source: () async => '<html></html>',
        dom: () async => const {'title': 'fixture'},
        screenshot: () async => <int>[1, 2, 3],
        back: () async => false,
        forward: () async => false,
        reload: () async => true,
        evaluate: (_) async => null,
        click: (_) async => null,
        close: () async {},
        allowActions: false,
      );

      await protocol.run(Stream<String>.value('{"op":"dom"}'), output);

      expect(output.toString(), '{"ok":true,"op":"dom","data":{"title":"fixture"}}\n');
    });
  });

  group('EhallBrowserJsonlProtocol', () {
    test('portal-entries is read-only and requires an explicitly supplied adapter', () async {
      final out = StringBuffer();
      var calls = 0;
      const frame = {
        'entries': [],
        'truncated': false,
        'navigation': [{'label': '嵌入服务', 'kind': 'control'}],
        'navigationTruncated': false,
      };
      await _protocol(allowActions: false, portalEntries: () async {
        calls++;
        return {
          'entries': [],
          'truncated': false,
          'navigation': [
            {'label': '课程服务', 'kind': 'portal_link'},
          ],
          'navigationTruncated': false,
          'frames': [frame],
          'framesTruncated': true,
        };
      }).run(Stream.fromIterable([
        '{"op":"portal-entries","script":"synthetic"}',
        '{"op":"portal-entries"}',
      ]), out);
      final results = _decodedLines(out);
      expect(results.first['error'], containsPair('code', 'invalid_request'));
      expect(results.last, {'ok': true, 'op': 'portal-entries',
        'data': {
          'entries': [],
          'truncated': false,
          'navigation': [
            {'label': '课程服务', 'kind': 'portal_link'},
          ],
          'navigationTruncated': false,
          'frames': [frame],
          'framesTruncated': true,
        }});
      expect(calls, 1);

      final unsupported = StringBuffer();
      await _protocol().run(Stream.value('{"op":"portal-entries"}'), unsupported);
      expect(_decodedLines(unsupported).single['error'],
          containsPair('code', 'unknown_operation'));
    });

    test('snapshot dispatches read-only semantic data and rejects extra arguments', () async {
      final out = StringBuffer();
      var calls = 0;
      final requestedLimits = <int>[];
      final requestedValues = <bool>[];
      await _protocol(snapshot: (limit, includeValues) async {
        calls++;
        requestedLimits.add(limit);
        requestedValues.add(includeValues);
        return {'title': '办事大厅', 'text': '服务目录'};
      }).run(Stream.fromIterable([
        '{"op":"snapshot","selector":"input"}',
        '{"op":"snapshot"}',
        '{"op":"snapshot","limit":501}',
        '{"op":"snapshot","limit":2.5}',
        '{"op":"snapshot","limit":275}',
        '{"op":"snapshot","includeValues":true}',
        '{"op":"snapshot","includeValues":"yes"}',
        '{"op":"snapshot","includeValues":null}',
      ]), out);
      final results = _decodedLines(out);
      expect(results.first['error'], containsPair('code', 'invalid_request'));
      expect(results[1], {
        'ok': true,
        'op': 'snapshot',
        'data': {'title': '办事大厅', 'text': '服务目录'},
      });
      expect(results[2]['error'], containsPair('code', 'invalid_request'));
      expect(results[3]['error'], containsPair('code', 'invalid_request'));
      expect(results[4], {
        'ok': true,
        'op': 'snapshot',
        'data': {'title': '办事大厅', 'text': '服务目录'},
      });
      expect(results[5], {
        'ok': true,
        'op': 'snapshot',
        'data': {'title': '办事大厅', 'text': '服务目录'},
      });
      expect(results[6]['error'], containsPair('code', 'invalid_request'));
      expect(results[7]['error'], containsPair('code', 'invalid_request'));
      expect(requestedLimits, [200, 275, 200]);
      expect(requestedValues, [false, false, true]);
      expect(calls, 3);

      final unsupported = StringBuffer();
      await _protocol().run(Stream.value('{"op":"snapshot"}'), unsupported);
      expect(_decodedLines(unsupported).single['error'],
          containsPair('code', 'unknown_operation'));
    });

    test('saves screenshots without overwriting existing files', () async {
      final directory = await Directory.systemTemp.createTemp(
        'sjxufe-ehall-screenshot-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/nested/page.png';
      final bytes = [137, 80, 78, 71, 13, 10, 26, 10];
      final out = StringBuffer();

      await _protocol(screenshot: () async => bytes).run(
        Stream<String>.value(jsonEncode({'op': 'screenshot', 'path': path})),
        out,
      );

      expect(_decodedLines(out), [
        {
          'ok': true,
          'op': 'screenshot',
          'data': {
            'path': File(path).absolute.path,
            'format': 'png',
            'sizeInBytes': bytes.length,
          },
        },
      ]);
      expect(await File(path).readAsBytes(), bytes);

      final second = StringBuffer();
      await _protocol(screenshot: () async => [1]).run(
        Stream<String>.value(jsonEncode({'op': 'screenshot', 'path': path})),
        second,
      );
      expect(
        (_decodedLines(second).single['error'] as Map<String, Object?>)[
          'code'
        ],
        'output_exists',
      );
      expect(await File(path).readAsBytes(), bytes);
    });

    test(
      'dispatches read operations and emits one JSON envelope per line',
      () async {
        final calls = <String>[];
        final protocol = EhallBrowserJsonlProtocol(
          navigate: (url) async {
            calls.add('navigate:$url');
            return 'https://ehall.jxufe.edu.cn/home';
          },
          source: () async {
            calls.add('source');
            return '<html>home</html>';
          },
          dom: () async {
            calls.add('dom');
            return <String, Object?>{'title': 'Home', 'links': 2};
          },
          screenshot: () async => [1],
          back: () async => true,
          forward: () async => true,
          reload: () async => true,
          evaluate: (script) async {
            calls.add('evaluate:$script');
            return 42;
          },
          click: (selector) async {
            calls.add('click:$selector');
            return true;
          },
          close: () async => calls.add('close'),
          allowActions: true,
        );
        final out = StringBuffer();

        await protocol.run(
          Stream<String>.fromIterable([
            jsonEncode({
              'op': 'navigate',
              'url': 'https://ehall.jxufe.edu.cn/',
            }),
            jsonEncode({'op': 'source'}),
            jsonEncode({'op': 'dom'}),
            jsonEncode({'op': 'eval', 'script': '1 + 1'}),
            jsonEncode({'op': 'click', 'selector': '#open'}),
            jsonEncode({'op': 'close'}),
          ]),
          out,
        );

        final lines = out.toString().trimRight().split('\n');
        final envelopes = lines.map((line) => jsonDecode(line) as Map).toList();
        expect(envelopes, [
          {
            'ok': true,
            'op': 'navigate',
            'data': 'https://ehall.jxufe.edu.cn/home',
          },
          {'ok': true, 'op': 'source', 'data': '<html>home</html>'},
          {
            'ok': true,
            'op': 'dom',
            'data': {'title': 'Home', 'links': 2},
          },
          {'ok': true, 'op': 'eval', 'data': 42},
          {'ok': true, 'op': 'click', 'data': true},
          {'ok': true, 'op': 'close', 'data': null},
        ]);
        expect(calls, [
          'navigate:https://ehall.jxufe.edu.cn/',
          'source',
          'dom',
          'evaluate:1 + 1',
          'click:#open',
          'close',
        ]);
      },
    );

    test('dispatches browser history back and forward through JSONL', () async {
      final calls = <String>[];
      final out = StringBuffer();

      await _protocol(
        back: () async {
          calls.add('back');
          return true;
        },
        forward: () async {
          calls.add('forward');
          return false;
        },
      ).run(
        Stream<String>.fromIterable([
          jsonEncode({'op': 'back'}),
          jsonEncode({'op': 'forward'}),
        ]),
        out,
      );

      expect(_decodedLines(out), [
        {'ok': true, 'op': 'back', 'data': true},
        {'ok': true, 'op': 'forward', 'data': false},
      ]);
      expect(calls, ['back', 'forward']);
    });

    test('reports whether a safe reload was issued without action opt-in', () async {
      var attempts = 0;
      final out = StringBuffer();
      await _protocol(
        allowActions: false,
        reload: () async => ++attempts == 1,
      ).run(
        Stream<String>.fromIterable(['{"op":"reload"}', '{"op":"reload"}']),
        out,
      );

      expect(_decodedLines(out), [
        {'ok': true, 'op': 'reload', 'data': true},
        {'ok': true, 'op': 'reload', 'data': false},
      ]);
    });

    test(
      'eval and click are denied unless allow-actions was enabled',
      () async {
        var actionCalls = 0;
        final protocol = _protocol(
          allowActions: false,
          evaluate: (_) async {
            actionCalls++;
            return 'unexpected';
          },
          click: (_) async {
            actionCalls++;
            return 'unexpected';
          },
        );
        final out = StringBuffer();

        await protocol.run(
          Stream<String>.fromIterable([
            jsonEncode({'op': 'eval', 'script': 'document.title'}),
            jsonEncode({'op': 'click', 'selector': 'button'}),
          ]),
          out,
        );

        expect(_decodedLines(out), [
          {
            'ok': false,
            'op': 'eval',
            'error': {
              'code': 'action_not_allowed',
              'message': 'Browser actions require --allow-actions.',
            },
          },
          {
            'ok': false,
            'op': 'click',
            'error': {
              'code': 'action_not_allowed',
              'message': 'Browser actions require --allow-actions.',
            },
          },
        ]);
        expect(actionCalls, 0);
      },
    );

    test('scroll is bounded, action-gated, and supports an optional container selector', () async {
      var calls = 0;
      String? script;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        evaluate: (value) async { calls++; script = value; return {'ok': true}; },
      ).run(Stream<String>.value('{"op":"scroll","deltaY":300}'), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final validated = StringBuffer();
      await _protocol(
        evaluate: (value) async { calls++; script = value; return {'ok': true, 'scrollTop': 240}; },
      ).run(Stream.fromIterable([
        '{"op":"scroll","deltaY":2001}',
        '{"op":"scroll","deltaX":null,"deltaY":100}',
        '{"op":"scroll","deltaY":0}',
        '{"op":"scroll","deltaY":100,"selector":""}',
        '{"op":"scroll","deltaY":100,"selector":".content","extra":true}',
        '{"op":"scroll","deltaY":-240,"selector":".content"}',
      ]), validated);
      final results = _decodedLines(validated);
      expect(
        results.take(5).map((result) => (result['error'] as Map)['code']),
        everyElement('invalid_request'),
      );
      expect(results.last, {
        'ok': true,
        'op': 'scroll',
        'data': {'ok': true, 'scrollTop': 240},
      });
      expect(calls, 1);
      expect(script, contains('document.querySelector(".content")'));
      expect(script, contains('top:-240.0'));
    });

    test('click-text requires action opt-in and accepts only a unique label request', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        clickText: (_) async { calls++; return {'ok': true}; },
      ).run(Stream<String>.value('{"op":"click-text","label":"课程目录"}'), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        clickText: (label) async { calls++; return {'ok': false, 'error': 'ambiguous', 'label': label}; },
      ).run(Stream.fromIterable([
        '{"op":"click-text","label":"课程目录","extra":true}',
        '{"op":"click-text","label":"课程目录"}',
      ]), accepted);
      expect(_decodedLines(accepted).first['error'], containsPair('code', 'invalid_request'));
      expect(_decodedLines(accepted).last['data'], {'ok': false, 'error': 'ambiguous', 'label': '课程目录'});
      expect(calls, 1);
    });

    test('press-key requires action opt-in and an allowlisted key name', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        pressKey: (_) async { calls++; },
      ).run(Stream.value('{"op":"press-key","key":"Enter"}'), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        pressKey: (_) async { calls++; },
      ).run(Stream.fromIterable([
        '{"op":"press-key","key":"F12"}',
        '{"op":"press-key","key":"Enter","extra":true}',
        '{"op":"press-key","key":"Enter"}',
      ]), accepted);
      final results = _decodedLines(accepted);
      expect(results[0]['error'], containsPair('code', 'invalid_request'));
      expect(results[1]['error'], containsPair('code', 'invalid_request'));
      expect(results[2]['data'], {'ok': true});
      expect(calls, 1);
    });

    test('fill-text requires action opt-in and never returns the provided value', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        fillText: (_, _) async { calls++; return {'ok': true}; },
      ).run(Stream<String>.value(jsonEncode({'op': 'fill-text', 'label': '关键词', 'value': 'private'})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        fillText: (label, value) async {
          calls++;
          expect(label, '关键词');
          expect(value, 'private');
          return {'ok': true};
        },
      ).run(Stream<String>.fromIterable([
        jsonEncode({'op': 'fill-text', 'label': '关键词', 'value': 'private', 'extra': true}),
        jsonEncode({'op': 'fill-text', 'label': '关键词', 'value': 'private'}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines.first['error'], containsPair('code', 'invalid_request'));
      expect(lines.last['data'], {'ok': true});
      expect(jsonEncode(lines), isNot(contains('private')));
      expect(calls, 1);
    });

    test('set-file-input requires action opt-in and does not echo local paths', () async {
      var calls = 0;
      const privatePath = r'D:\private\synthetic-fixture.pdf';
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        setFileInputFiles: (_, _) async { calls++; return {'ok': true, 'fileCount': 1}; },
      ).run(Stream.value(jsonEncode({'op': 'set-file-input', 'selector': 'input[type=file]', 'files': [privatePath]})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        setFileInputFiles: (selector, files) async {
          calls++;
          expect(selector, 'input[type=file]');
          expect(files, [privatePath]);
          return {'ok': true, 'fileCount': files.length};
        },
      ).run(Stream.fromIterable([
        jsonEncode({'op': 'set-file-input', 'selector': 'input[type=file]', 'files': [privatePath], 'extra': true}),
        jsonEncode({'op': 'set-file-input', 'selector': 'input[type=file]', 'files': []}),
        jsonEncode({'op': 'set-file-input', 'selector': 'input[type=file]', 'files': [privatePath]}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines[0]['error'], containsPair('code', 'invalid_request'));
      expect(lines[1]['error'], containsPair('code', 'invalid_request'));
      expect(lines.last['data'], {'ok': true, 'fileCount': 1});
      expect(jsonEncode(lines), isNot(contains(privatePath)));
      expect(calls, 1);
    });

    test('select-option requires action opt-in and emits only a successful selection', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        selectOption: (_, _) async { calls++; return {'ok': true}; },
      ).run(Stream.value(jsonEncode({'op': 'select-option', 'label': '校区', 'option': '麦庐园'})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        selectOption: (label, option) async {
          calls++;
          expect(label, '校区');
          expect(option, '麦庐园');
          return {'ok': true};
        },
      ).run(Stream.fromIterable([
        jsonEncode({'op': 'select-option', 'label': '校区', 'option': '麦庐园', 'extra': true}),
        jsonEncode({'op': 'select-option', 'label': '校区', 'option': '麦庐园'}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines.first['error'], containsPair('code', 'invalid_request'));
      expect(lines.last['data'], {'ok': true});
      expect(calls, 1);
    });

    test('select-options requires action opt-in and validates bounded unique labels', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        selectOptions: (_, _) async { calls++; return {'ok': true}; },
      ).run(Stream.value(jsonEncode({'op': 'select-options', 'label': '课程类别', 'options': ['必修']})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        selectOptions: (label, options) async {
          calls++;
          expect(label, '课程类别');
          expect(options, ['必修', '通识']);
          return {'ok': true};
        },
      ).run(Stream.fromIterable([
        jsonEncode({'op': 'select-options', 'label': '课程类别', 'options': ['必修', ' 必修 ']}),
        jsonEncode({'op': 'select-options', 'label': '课程类别', 'options': List<String>.filled(201, '选项')}),
        jsonEncode({'op': 'select-options', 'label': '课程类别', 'options': ['必修', '通识']}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines[0]['error'], containsPair('code', 'invalid_request'));
      expect(lines[1]['error'], containsPair('code', 'invalid_request'));
      expect(lines[2]['data'], {'ok': true});
      expect(calls, 1);
    });

    test('set-checkbox requires action opt-in and a boolean state', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        setCheckbox: (_, _) async { calls++; return {'ok': true}; },
      ).run(Stream.value(jsonEncode({'op': 'set-checkbox', 'label': '接收通知', 'checked': true})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        setCheckbox: (label, checked) async {
          calls++;
          expect(label, '接收通知');
          expect(checked, isTrue);
          return {'ok': true};
        },
      ).run(Stream.fromIterable([
        jsonEncode({'op': 'set-checkbox', 'label': '接收通知', 'checked': 'true'}),
        jsonEncode({'op': 'set-checkbox', 'label': '接收通知', 'checked': true, 'extra': 1}),
        jsonEncode({'op': 'set-checkbox', 'label': '接收通知', 'checked': true}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines[0]['error'], containsPair('code', 'invalid_request'));
      expect(lines[1]['error'], containsPair('code', 'invalid_request'));
      expect(lines[2]['data'], {'ok': true});
      expect(calls, 1);
    });

    test('select-radio requires action opt-in and an exact request shape', () async {
      var calls = 0;
      final denied = StringBuffer();
      await _protocol(
        allowActions: false,
        selectRadio: (_) async { calls++; return {'ok': true}; },
      ).run(Stream.value(jsonEncode({'op': 'select-radio', 'label': '微信支付'})), denied);
      expect(_decodedLines(denied).single['error'], containsPair('code', 'action_not_allowed'));
      expect(calls, 0);

      final accepted = StringBuffer();
      await _protocol(
        selectRadio: (label) async { calls++; expect(label, '微信支付'); return {'ok': true}; },
      ).run(Stream.fromIterable([
        jsonEncode({'op': 'select-radio', 'label': '微信支付', 'extra': true}),
        jsonEncode({'op': 'select-radio', 'label': '微信支付'}),
      ]), accepted);
      final lines = _decodedLines(accepted);
      expect(lines.first['error'], containsPair('code', 'invalid_request'));
      expect(lines.last['data'], {'ok': true});
      expect(calls, 1);
    });

    test(
      'invalid JSON, invalid requests, and unknown operations have stable errors',
      () async {
        final protocol = _protocol();
        final out = StringBuffer();

        await protocol.run(
          Stream<String>.fromIterable([
            '{not json',
            jsonEncode(['not', 'an object']),
            jsonEncode({'op': 'eval'}),
            jsonEncode({'op': 'launch'}),
          ]),
          out,
        );

        expect(_decodedLines(out), [
          {
            'ok': false,
            'op': null,
            'error': {
              'code': 'invalid_json',
              'message': 'Input line must be a JSON object.',
            },
          },
          {
            'ok': false,
            'op': null,
            'error': {
              'code': 'invalid_request',
              'message': 'Request must be a JSON object.',
            },
          },
          {
            'ok': false,
            'op': 'eval',
            'error': {
              'code': 'invalid_request',
              'message': 'Operation "eval" requires a string "script".',
            },
          },
          {
            'ok': false,
            'op': 'launch',
            'error': {
              'code': 'unknown_operation',
              'message': 'Unknown browser operation "launch".',
            },
          },
        ]);
      },
    );

    test(
      'a session failure is normalized and later JSONL requests still run',
      () async {
        final protocol = _protocol(
          source: () async => throw StateError('private session detail'),
        );
        final out = StringBuffer();

        await protocol.run(
          Stream<String>.fromIterable([
            jsonEncode({'op': 'source'}),
            jsonEncode({'op': 'dom'}),
          ]),
          out,
        );

        expect(_decodedLines(out), [
          {
            'ok': false,
            'op': 'source',
            'error': {
              'code': 'session_error',
              'message': 'Browser session operation failed.',
            },
          },
          {'ok': true, 'op': 'dom', 'data': <String, Object?>{}},
        ]);
        expect(out.toString(), isNot(contains('private session detail')));
      },
    );

    test(
      'requires non-empty string arguments for navigate and click',
      () async {
        final protocol = _protocol();
        final out = StringBuffer();

        await protocol.run(
          Stream<String>.fromIterable([
            jsonEncode({'op': 'navigate', 'url': ''}),
            jsonEncode({'op': 'click', 'selector': 4}),
          ]),
          out,
        );

        expect(_decodedLines(out), [
          {
            'ok': false,
            'op': 'navigate',
            'error': {
              'code': 'invalid_request',
              'message':
                  'Operation "navigate" requires a non-empty string "url".',
            },
          },
          {
            'ok': false,
            'op': 'click',
            'error': {
              'code': 'invalid_request',
              'message':
                  'Operation "click" requires a non-empty string "selector".',
            },
          },
        ]);
      },
    );

    test(
      'close responds and stops reading before the input stream ends',
      () async {
        final controller = StreamController<String>();
        final calls = <String>[];
        final protocol = _protocol(
          close: () async => calls.add('close'),
          source: () async {
            calls.add('source');
            return 'should not run';
          },
        );
        final out = StringBuffer();
        final run = protocol.run(controller.stream, out);

        controller
          ..add(jsonEncode({'op': 'close'}))
          ..add(jsonEncode({'op': 'source'}));

        final completedBeforeEof = await run
            .then((_) => true)
            .timeout(const Duration(milliseconds: 100), onTimeout: () => false);
        await controller.close();
        await run;

        expect(completedBeforeEof, isTrue);
        expect(_decodedLines(out), [
          {'ok': true, 'op': 'close', 'data': null},
        ]);
        expect(calls, ['close']);
      },
    );
  });
}

EhallBrowserJsonlProtocol _protocol({
  bool allowActions = true,
  Future<String> Function(String url)? navigate,
  Future<String> Function()? source,
  Future<Map<String, Object?>> Function()? dom,
  Future<Map<String, Object?>> Function()? portalEntries,
  Future<Map<String, Object?>> Function(int limit, bool includeValues)? snapshot,
  Future<List<int>> Function()? screenshot,
  Future<bool> Function()? back,
  Future<bool> Function()? forward,
  Future<bool> Function()? reload,
  Future<Object?> Function(String script)? evaluate,
  Future<Object?> Function(String selector)? click,
  Future<Object?> Function(String label)? clickText,
  Future<Object?> Function(String label, String value)? fillText,
  Future<Object?> Function(String label, String option)? selectOption,
  Future<Object?> Function(String label, List<String> options)? selectOptions,
  Future<Object?> Function(String label, bool checked)? setCheckbox,
  Future<Object?> Function(String label)? selectRadio,
  Future<void> Function(String key)? pressKey,
  Future<Object?> Function(String selector, List<String> files)? setFileInputFiles,
  Future<void> Function()? close,
}) => EhallBrowserJsonlProtocol(
  navigate: navigate ?? (url) async => url,
  source: source ?? () async => 'source',
  dom: dom ?? () async => <String, Object?>{},
  portalEntries: portalEntries,
  snapshot: snapshot,
  screenshot: screenshot ?? () async => [1],
  back: back ?? () async => false,
  forward: forward ?? () async => false,
  reload: reload ?? () async => false,
  evaluate: evaluate ?? (_) async => null,
  click: click ?? (_) async => null,
  clickText: clickText,
  fillText: fillText,
  selectOption: selectOption,
  selectOptions: selectOptions,
  setCheckbox: setCheckbox,
  selectRadio: selectRadio,
  pressKey: pressKey,
  setFileInputFiles: setFileInputFiles,
  close: close ?? () async {},
  allowActions: allowActions,
);

List<Map<String, Object?>> _decodedLines(StringBuffer out) => out
    .toString()
    .trimRight()
    .split('\n')
    .map((line) => jsonDecode(line) as Map<String, Object?>)
    .toList();

const _snapshotFrames = [
  {
    'title': '嵌入公告',
    'text': '合成公告正文',
    'headings': ['公告'],
    'links': [],
    'controls': [],
    'truncated': {'text': false},
  },
];

class _PageLoadFailureKernel implements AppKernel {
  bool closed = false;

  @override
  Future<({EhallBrowserSession session, String url})>
  openEhallBrowserSession({String? account, bool allowActions = false}) async =>
      throw CdpPageLoadError();

  @override
  Future<({ChaoxingBrowserSession session, String url})>
  openChaoxingBrowserSession({String? account, bool allowActions = false}) async =>
      throw CdpPageLoadError();

  @override
  Future<void> close() async => closed = true;

  @override
  Never noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PortalBrowserKernel implements AppKernel {
  @override
  Future<({EhallBrowserSession session, String url})>
  openEhallBrowserSession({String? account, bool allowActions = false}) async => (
    session: EhallBrowserSession(driver: _PortalBrowserDriver(), allowActions: allowActions),
    url: 'http://ehall.jxufe.edu.cn/new/index.html',
  );

  @override
  Future<void> close() async {}

  @override
  Never noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PortalBrowserDriver implements EhallBrowserDriver {
  @override
  Future<BrowserHistoryState> historyState() async =>
      (canGoBack: true, canGoForward: false);

  @override
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) async => {
    'title': '办事大厅',
    'text': '服务目录',
    'frames': _snapshotFrames,
    'framesTruncated': true,
  };

  @override
  Future<String> navigate(String url) async {
    final uri = Uri.parse(url);
    if (uri.path != '/amp-auth-adapter/login' ||
        uri.queryParameters['service'] != 'http://ehall.jxufe.edu.cn/') {
      throw StateError('Expected the same entry as the GUI, not the ready URL');
    }
    return 'http://ehall.jxufe.edu.cn/new/index.html';
  }

  @override
  Future<void> close() async {}

  @override
  Never noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LearningBrowserKernel implements AppKernel {
  final driver = _LearningBrowserDriver();
  bool closed = false;

  @override
  Future<({ChaoxingBrowserSession session, String url})>
  openChaoxingBrowserSession({String? account, bool allowActions = false}) async => (
    session: ChaoxingBrowserSession(driver: driver, allowActions: allowActions),
    url: 'https://i.chaoxing.com/base',
  );

  @override
  Future<void> close() async => closed = true;

  @override
  Never noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LearningBrowserDriver implements ChaoxingBrowserDriver {
  final visited = <String>[];
  int snapshotCalls = 0;
  int closeCalls = 0;

  @override
  Future<BrowserHistoryState> historyState() async =>
      (canGoBack: false, canGoForward: true);

  @override
  Future<String> navigate(String url) async {
    visited.add(url);
    return '$url?internal=synthetic#fragment';
  }

  @override
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files) async =>
      {'ok': true, 'fileCount': files.length};

  @override
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) async {
    snapshotCalls++;
    return {
      'title': '学习空间',
      'text': '课程目录',
      'limit': limit,
      'frames': _snapshotFrames,
      'framesTruncated': true,
    };
  }

  @override
  Future<void> close() async => closeCalls++;

  @override
  Never noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
