import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/ehall_browser_cli.dart';

void main() {
  group('EhallBrowserJsonlProtocol', () {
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
  Future<Object?> Function(String script)? evaluate,
  Future<Object?> Function(String selector)? click,
  Future<void> Function()? close,
}) => EhallBrowserJsonlProtocol(
  navigate: navigate ?? (url) async => url,
  source: source ?? () async => 'source',
  dom: dom ?? () async => <String, Object?>{},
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
