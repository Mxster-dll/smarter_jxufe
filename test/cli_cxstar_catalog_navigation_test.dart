import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/cxstar_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _CatalogAdapter implements HttpClientAdapter {
  _CatalogAdapter(this.totalPage);

  final int totalPage;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(request.method, 'GET');
    final body = switch (request.uri.path) {
      '/api/user' => '{"schoolId":"test-institution","userName":"Reader"}',
      '/api/books/book-1/catalog' =>
        '{"data":[{"title":"Start","page":1,"children":['
        '{"title":"At resume","page":8},'
        '{"title":"At total","page":10,"children":['
        '{"title":"Nested appendix","page":12}]},'
        '{"title":"Appendix","page":12},'
        '{"title":" ","page":1}]}]}',
      '/api/books/book-1/read' => '{"title":"Book","totalPage":$totalPage}',
      '/api/books/book-1/read/progress' => '{"page":8}',
      _ => fail('Unexpected request: ${request.uri.path}'),
    };
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final totalPage in [10, 0]) {
    test('catalog jumpability follows reader bounds with total $totalPage', () async {
      final directory = await Directory.systemTemp.createTemp('cxstar-catalog-');
      addTearDown(() async {
        await AppKernel.current?.close();
        await directory.delete(recursive: true);
      });
      const accountId = '2202500001';
      final kernel = await AppKernel.open(dataDir: directory.path);
      await (await kernel.accountRepository()).saveAccount(
        const Account(cardNumber: accountId, password: 'synthetic-password'),
      );
      await kernel.setCurrentAccount(accountId);
      await (await kernel.box('cxstar')).put(
        'cxstar_tk_$accountId',
        'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJzeW50aGV0aWMtdGVzdC0xIn0.synthetic_signature_only',
      );
      kernel.cxstarDio.httpClientAdapter = _CatalogAdapter(totalPage);

      final result = await CxstarCommand().run(CliRunContext(
        kernel: kernel,
        options: parseCliArgs(['cxstar', 'catalog', 'book-1', '--json']),
        verbose: false,
        diagnostics: StringBuffer(),
      ));
      final data = result.data;
      final display = data['display'] as Map<String, dynamic>;
      final rows = (display['rows'] as List).cast<Map<String, dynamic>>();
      final root = (data['entries'] as List).single as Map<String, dynamic>;
      final children = (root['children'] as List).cast<Map<String, dynamic>>();
      final expected = [true, true, totalPage == 10, false, false];
      expect(rows.map((row) => row['jumpable']), expected);
      expect([root, ...children].map((row) => row['jumpable']), expected);
      expect((children[1]['children'] as List).single['jumpable'], isFalse);
    });
  }
}
