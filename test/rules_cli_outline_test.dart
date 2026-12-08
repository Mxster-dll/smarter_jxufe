import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/rules/data/md_parser.dart';
import 'package:smarter_jxufe/features/rules/data/rules_repository.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/rules/presentation/rules_reader_screen.dart';

void main() {
  test('rules read exposes the reader outline for chapters and table sections', () async {
    final dir = await Directory.systemTemp.createTemp('sjx_rules_outline_');
    addTearDown(() => dir.delete(recursive: true));
    final rules = '${dir.path}/rules';
    await Directory('$rules/meta').create(recursive: true);
    await Directory('$rules/text').create();
    await File('$rules/meta/rules_catalog.json').writeAsString(jsonEncode({
      'groups': ['教学培养'],
      'docs': [
        for (final template in ['regulation', 'catalog'])
          {'id': template, 'file': '$template.md', 'pdf': 'sample.pdf',
            'title': '示例文件', 'group': '教学培养', 'template': template},
      ],
    }));
    const table = '<table><tr><td>项目</td></tr><tr><td>合成项目</td></tr></table>';
    const catalogMarkdown = '说明文字。\n\n## 一、第一类\n\n## 二、第二类\n\n$table\n\n$table\n';
    await File('$rules/text/catalog.md').writeAsString(catalogMarkdown);
    await File('$rules/text/regulation.md').writeAsString(
      '通知正文。\n\n## 第一章总则\n\n通用条款。\n\n## 第二章附则\n\n附加条款。',
    );

    Future<Map<String, dynamic>> read(String id) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([
        'rules', 'read', id, '--cached', '--assets-dir', dir.path,
        '--data-dir', '${dir.path}/data',
      ], out: out, err: err);
      expect(code, 0, reason: '$out\n$err');
      return jsonDecode(out.toString())['data'] as Map<String, dynamic>;
    }

    final catalog = await read('catalog');
    expect(catalog['markdown'], catalogMarkdown);
    expect(catalog['chapters'], isEmpty);
    expect(catalog['outline'], [
      {'kind': 'section', 'label': '一、第一类', 'blockIndex': 3},
      {'kind': 'section', 'label': '二、第二类', 'blockIndex': 4},
    ]);
    expect((catalog['blocks'] as List)[4]['kind'], 'table');

    final regulation = await read('regulation');
    expect(regulation['chapters'], [
      {'label': '第一章总则', 'blockIndex': 1},
      {'label': '第二章附则', 'blockIndex': 3},
    ]);
    expect(regulation['outline'], [
      {'kind': 'chapter', 'label': '第一章 总则', 'blockIndex': 1},
      {'kind': 'chapter', 'label': '第二章 附则', 'blockIndex': 3},
    ]);
  });

  testWidgets('the reader can jump to the second of two same-name sections', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const doc = RuleDoc(
      id: 'example', file: 'example.md', pdf: 'example.pdf', title: '示例目录',
      group: '教学培养', template: RuleTemplate.catalog,
    );
    final article = MdParser().parse(
      '## 一、同名分类\n\n## 一、同名分类\n\n'
      '<table><tr><td>项目</td></tr><tr><td>第一张表</td></tr>'
      '${'<tr><td>填充行</td></tr>' * 35}</table>\n\n'
      '<table><tr><td>项目</td></tr><tr><td>第二张表</td></tr></table>',
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        rulesArticleProvider.overrideWith((ref, doc) async => article),
        rulesCatalogProvider.overrideWith((ref) async => const RulesCatalog(
          groups: ['教学培养'], docs: [doc],
        )),
      ],
      child: const MaterialApp(home: RulesReaderScreen(doc: doc)),
    ));
    await tester.pumpAndSettle();
    final outlineTiles = find.widgetWithText(ListTile, '一、同名分类');
    expect(outlineTiles, findsNWidgets(2));
    final secondTable = find.text('第二张表');
    expect(secondTable.hitTestable(), findsNothing);
    await tester.tap(outlineTiles.last);
    await tester.pumpAndSettle();
    expect(secondTable.hitTestable(), findsOneWidget);
    expect(find.text('第一张表').hitTestable(), findsNothing);
  });
}
