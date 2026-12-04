import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/chaoxing_browser_command.dart';
import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';
import 'package:smarter_jxufe/cli/ehall_browser_command.dart';

void main() {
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
      await _protocol(allowActions: false, portalEntries: () async {
        calls++;
        return {'entries': [], 'truncated': false};
      }).run(Stream.fromIterable([
        '{"op":"portal-entries","script":"synthetic"}',
        '{"op":"portal-entries"}',
      ]), out);
      final results = _decodedLines(out);
      expect(results.first['error'], containsPair('code', 'invalid_request'));
      expect(results.last, {'ok': true, 'op': 'portal-entries',
        'data': {'entries': [], 'truncated': false}});
      expect(calls, 1);

      final unsupported = StringBuffer();
      await _protocol().run(Stream.value('{"op":"portal-entries"}'), unsupported);
      expect(_decodedLines(unsupported).single['error'],
          containsPair('code', 'unknown_operation'));
    });

    test('snapshot dispatches read-only semantic data and rejects extra arguments', () async {
      final out = StringBuffer();
      var calls = 0;
      await _protocol(snapshot: () async {
        calls++;
        return {'title': '办事大厅', 'text': '服务目录'};
      }).run(Stream.fromIterable([
        '{"op":"snapshot","selector":"input"}',
        '{"op":"snapshot"}',
      ]), out);
      final results = _decodedLines(out);
      expect(results.first['error'], containsPair('code', 'invalid_request'));
      expect(results.last, {
        'ok': true,
        'op': 'snapshot',
        'data': {'title': '办事大厅', 'text': '服务目录'},
      });
      expect(calls, 1);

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
  Future<Map<String, Object?>> Function()? snapshot,
  Future<List<int>> Function()? screenshot,
  Future<bool> Function()? back,
  Future<bool> Function()? forward,
  Future<bool> Function()? reload,
  Future<Object?> Function(String script)? evaluate,
  Future<Object?> Function(String selector)? click,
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
  close: close ?? () async {},
  allowActions: allowActions,
);

List<Map<String, Object?>> _decodedLines(StringBuffer out) => out
    .toString()
    .trimRight()
    .split('\n')
    .map((line) => jsonDecode(line) as Map<String, Object?>)
    .toList();
