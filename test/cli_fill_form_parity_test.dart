import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/fill_form/domain/docx_package.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('inspect and preview describe the TSV contract used by export', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe-fill-parity');
    addTearDown(() async {
      await AppKernel.current?.close();
      await dir.delete(recursive: true);
    });

    const headers = ['序号', '项目', '类别', '级别', '获得时间', '附件数', '分值'];
    String row(Iterable<String> cells) =>
        '<w:tr>${cells.map((text) => '<w:tc><w:p><w:r><w:t>$text</w:t></w:r></w:p></w:tc>').join()}</w:tr>';
    final archive = Archive()
      ..add(ArchiveFile.string(kDocxContentTypesPart, '<Types/>'))
      ..add(
        ArchiveFile.string(
          kDocxDocumentPart,
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body><w:tbl>${row(headers)}${row(List.filled(headers.length, ''))}</w:tbl>'
          '<w:tbl>${row(['填表日期', ''])}</w:tbl>'
          '</w:body></w:document>',
        ),
      );
    final source = File('${dir.path}/template.docx');
    final sourceBytes = ZipEncoder().encode(archive);
    await source.writeAsBytes(sourceBytes);
    final output = File('${dir.path}/output.docx');

    Future<Map<String, dynamic>> run(
      String action, {
      List<String> flags = const [],
      Map<String, String>? values,
    }) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli(
        [
          'fill-form',
          action,
          '--file',
          source.path,
          '--cached',
          '--data-dir',
          dir.path,
          ...flags,
          if (values != null) '--values-stdin',
        ],
        now: DateTime(2026, 10, 7),
        out: out,
        err: err,
        readInputLine: values == null ? null : () async => jsonEncode(values),
      );
      expect(code, 0, reason: '$out\n$err');
      return (jsonDecode(out.toString()) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
    }

    final inspect = await run('inspect');
    final fields = (inspect['fields'] as List).cast<Map<String, dynamic>>();
    final listField = fields.singleWhere(
      (field) => field['kind'] == 'listTable',
    );
    final date = fields.singleWhere((field) => field['label'] == '填表日期');
    expect(inspect['fieldCount'], 2);
    expect(inspect['suggestedFieldCount'], 1);
    expect(date['suggestedValue'], isNotEmpty);
    expect(date, isNot(contains('listTable')));
    expect(listField['listTable'], {
      'format': 'tsv',
      'materialRows': true,
      'columns': [
        for (final (index, kind) in [
          'seq',
          'project',
          'category',
          'level',
          'date',
          'attachCount',
          'score',
        ].indexed)
          {'header': headers[index], 'kind': kind},
      ],
    });

    final listId = listField['id'] as String;
    final values = {date['id'] as String: '', listId: '1\t合成项目\t\t\t\t\t7'};
    final preview = await run('preview', values: values);
    expect(preview['fieldCount'], 2);
    expect(preview['suggestedFieldCount'], 1);
    expect(preview['filledFieldIds'], [listId]);
    final previewFields = preview['fields'] as List;
    expect(
      previewFields.singleWhere((field) => field['id'] == listId)['listTable'],
      listField['listTable'],
    );
    expect(await output.exists(), isFalse);

    final exported = await run(
      'export',
      flags: ['--output', output.path],
      values: values,
    );
    expect(exported['filledFieldIds'], preview['filledFieldIds']);
    final document = DocxPackage.fromBytes(
      await output.readAsBytes(),
    )!.readUtf8(kDocxDocumentPart);
    expect(document, contains('合成项目'));
    expect(document, contains('>7</w:t>'));
    expect(document, isNot(contains(date['suggestedValue'] as String)));
    expect(await source.readAsBytes(), sourceBytes);
  });
}
