import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _ReaderAdapter implements HttpClientAdapter {
  final writes = <int>[];
  final downloads = <String>[];
  Future<void> Function()? beforeReceipt;
  bool failFirst = true;

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? body,
      Future<void>? cancelFuture) async {
    final path = request.uri.path;
    final String response;
    switch (path) {
      case '/api/user':
        response = '{"schoolId":"synthetic-school","userName":"Synthetic Reader"}';
      case '/api/user/readsummary':
        response = '{"todayReadMinutes":3}';
      case '/api/books/book-1/read':
        response = '{"title":"Synthetic Book","totalPage":24,"logId":"synthetic-log"}';
      case '/api/books/book-1/read/progress':
        if (request.method == 'GET') {
          response = '{"page":1}';
        } else {
          writes.add((request.data as Map)['page'] as int);
          await beforeReceipt?.call();
          response = failFirst && writes.length == 1 ? 'unconfirmed' : '';
        }
      case '/api/books/book-1/pdfContent':
        downloads.add(request.uri.queryParameters['pageno']!);
        response = 'synthetic-pdf-${downloads.last}';
      default:
        throw StateError('Unexpected synthetic request: $path');
    }
    return ResponseBody.fromString(response, 200, headers: {
      Headers.contentTypeHeader: ['application/pdf'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory directory;
  late _ReaderAdapter adapter;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cxstar-progress-failure-');
    adapter = _ReaderAdapter();
    final kernel = await AppKernel.open(dataDir: directory.path);
    await (await kernel.accountRepository()).saveAccount(const Account(
      cardNumber: '2202500001', password: 'synthetic-password',
    ));
    await kernel.setCurrentAccount('2202500001');
    await (await kernel.box('cxstar')).put('cxstar_tk_2202500001',
      'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0.synthetic_signature_only');
    await kernel.close();
  });

  tearDown(() async {
    await AppKernel.current?.close();
    await directory.delete(recursive: true);
  });

  Future<({int code, Map envelope, String err})> run(
    List<String> commands, {List<String>? args, Stream<String>? input, int? timeout,}
  ) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli([
      'cxstar', ...?args,
      if (args == null) ...[
        'read', 'book-1', '--output-dir', '${directory.path}/pages',
        '--force', '--stdin',
      ],
      if (timeout != null) ...['--timeout', '$timeout'],
    ], out: out, err: err, inputLines: input ?? Stream.fromIterable(commands),
      openKernel: ({dataDir, account}) async {
        final kernel = await AppKernel.open(dataDir: directory.path, account: account);
        kernel.cxstarDio.httpClientAdapter = adapter;
        return kernel;
      });
    return (code: code, envelope: jsonDecode(out.toString()) as Map, err: err.toString());
  }

  test('unconfirmed progress keeps exported page and does not resend on same-page navigation', () async {
    final result = await run(['next', 'goto 2', 'retry', 'quit']);
    expect(result.code, 0, reason: '${result.envelope} ${result.err}');
    final data = result.envelope['data'] as Map;
    expect(data['lastPage'], 2);
    expect(data['pages'], [1, 2]);
    expect(data['openPasswords']['2'], cxstarPdfPassword('book-1', 2));
    expect(await File(data['files']['2'] as String).readAsString(), 'synthetic-pdf-2');
    expect(data['progressStatus'], 'unknown');
    expect(data['progressSaved'], false);
    expect(data['unconfirmedProgressPage'], 2);
    expect(data['progressWarning'], contains('cxstar progress book-1'));
    expect(result.err, contains('未确认'));
    expect(adapter.writes, [2]);
    expect(adapter.downloads, ['1', '2']);
  });

  test('later confirmed navigation supersedes unknown state and reuses exported files', () async {
    final result = await run(['next', 'prev', 'goto 2', 'quit']);
    expect(result.code, 0, reason: '${result.envelope} ${result.err}');
    final data = result.envelope['data'] as Map;
    expect(data['lastPage'], 2);
    expect(data['progressStatus'], 'saved');
    expect(data['progressSaved'], true);
    expect(data['unconfirmedProgressPage'], isNull);
    expect(data['progressWarning'], isNull);
    // Returning after leaving is explicit navigation, not an automatic retry.
    expect(adapter.writes, [2, 1, 2]);
    expect(adapter.downloads, ['1', '2']);
    expect(result.err, contains('成功回执将取代此前未确认状态'));
  });

  test('standalone set-progress still rejects an unconfirmed receipt', () async {
    final result = await run([], args: ['set-progress', 'book-1', '2', '--force']);
    expect(result.code, 7);
    expect(result.envelope['error']['code'], 'outcome_unknown');
    expect(adapter.writes, [2]);
    expect(adapter.downloads, isEmpty);
  });

  test('timeout during an in-flight interactive progress write stays outcome_unknown', () async {
    final receipt = Completer<void>();
    final dispatched = Completer<void>();
    adapter.beforeReceipt = () {
      dispatched.complete();
      return receipt.future;
    };
    final pending = run(['next', 'next', 'quit'], timeout: 1);
    await dispatched.future;
    final result = await pending;
    expect(result.code, 7);
    expect(result.envelope['error']['code'], 'outcome_unknown');
    receipt.complete();
    // Drain the late response: it must not resume navigation or clear timeout.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(adapter.writes, [2]);
    expect(adapter.downloads, ['1', '2']);
  });

  test('timeout waiting for input after a completed uncertain write is not in-flight', () async {
    final input = StreamController<String>();
    input.add('next');
    try {
      final result = await run([], input: input.stream, timeout: 1);
      expect(result.code, 4);
      expect(result.envelope['error']['code'], 'network_failed');
      expect(result.err, contains('未确认'));
      expect(adapter.writes, [2]);
    } finally {
      await input.close();
    }
  });
}
