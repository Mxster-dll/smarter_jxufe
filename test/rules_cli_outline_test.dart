import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/rules/data/md_parser.dart';
import 'package:smarter_jxufe/features/rules/data/rules_repository.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_reader_outline.dart';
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
        {'id': 'notice', 'file': 'notice.md', 'pdf': 'sample.pdf',
          'title': '印发通知', 'group': '教学培养', 'kind': 'notice'},
        for (final template in ['regulation', 'catalog'])
          {'id': template, 'file': '$template.md', 'pdf': 'sample.pdf',
            'kind': 'attachment', 'parent': 'notice',
            'title': '示例文件', 'group': '教学培养', 'template': template},
      ],
    }));
    const firstTable = '<table><tr><td>项目</td></tr><tr><td>第一张表</td></tr></table>';
    const secondTable = '<table><tr><td colspan="2">项目</td></tr>'
        '<tr><td>第二张表</td><td>内容</td></tr></table>';
    const catalogMarkdown = '说明文字。\n\n## 一、同名分类\n\n## 一、同名分类\n\n'
        '$firstTable\n\n$secondTable\n\n表外说明。';
    await File('$rules/text/catalog.md').writeAsString(catalogMarkdown);
    await File('$rules/text/notice.md').writeAsString('请查阅附件。');
    await File('$rules/text/regulation.md').writeAsString(
      '通知正文。\n\n## 第一章总则\n\n通用条款。\n\n## 第二章附则\n\n附加条款。',
    );

    Future<String> invoke(List<String> args, {bool usage = false}) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([
        'rules', ...args, '--cached', '--assets-dir', dir.path,
        '--data-dir', '${dir.path}/data',
      ], out: out, err: err);
      if (usage) {
        expect(code, isNot(0));
        expect(jsonDecode(out.toString())['error']['code'], 'usage');
      } else {
        expect(code, 0, reason: '$out\n$err');
      }
      return out.toString();
    }

    Future<Map<String, dynamic>> data(List<String> args) async =>
        jsonDecode(await invoke(args))['data'] as Map<String, dynamic>;
    Future<Map<String, dynamic>> read(String id) => data(['read', id]);

    final catalog = await read('catalog');
    expect(catalog['markdown'], catalogMarkdown);
    expect(catalog['chapters'], isEmpty);
    expect(catalog['outline'], [
      {'kind': 'section', 'label': '一、同名分类', 'blockIndex': 3},
      {'kind': 'section', 'label': '一、同名分类', 'blockIndex': 4},
    ]);
    expect((catalog['blocks'] as List)[4]['kind'], 'table');
    final selectedTable = await data(['read', 'catalog', '--block-index', '4']);
    expect(selectedTable['blocks'], [catalog['blocks'][4]]);
    expect(selectedTable['blocks'].single['spans'].single['colSpan'], 2);
    final text = await invoke(['read', 'catalog', '--block-index', '4', '--human']);
    expect(text, contains('第二张表 | 内容'));
    expect(text, isNot(contains('第一张表')));
    expect(text, isNot(contains('表外说明')));

    final regulation = await read('regulation');
    expect(regulation['chapters'], [
      {'label': '第一章总则', 'blockIndex': 1},
      {'label': '第二章附则', 'blockIndex': 3},
    ]);
    expect(regulation['outline'], [
      {'kind': 'chapter', 'label': '第一章 总则', 'blockIndex': 1},
      {'kind': 'chapter', 'label': '第二章 附则', 'blockIndex': 3},
    ]);
    final outline = await data(['outline', 'regulation']);
    expect(outline['outline'], regulation['outline']);
    expect(outline, isNot(contains('markdown')));
    expect(outline, isNot(contains('blocks')));
    final menu = await invoke(['outline', 'regulation', '--human']);
    expect(menu, contains('所属通知：印发通知 → rules read notice'));
    final notice = await invoke(['outline', 'notice', '--human']);
    expect(notice, contains('没有可跳转的目录项，查看全文：rules read notice'));
    expect(notice, contains('附件：示例文件 → rules read catalog'));
    await invoke(['read', 'notice', '--block-index', '0'], usage: true);
    expect(menu, contains('第一章 总则'));
    expect(menu, contains('rules read regulation --block-index 3'));
    expect(menu, isNot(contains('通用条款')));
    for (final index in [1, 3]) {
      final chapter = await data(['read', 'regulation', '--block-index', '$index']);
      expect(chapter['selection'], regulation['outline'][index == 1 ? 0 : 1]);
      expect(chapter['blocks'], (regulation['blocks'] as List).sublist(index, index + 2));
      expect(chapter, isNot(contains('markdown')));
    }
    final first = await invoke(['read', 'regulation', '--block-index=1', '--human']);
    expect(first, contains('通用条款'));
    expect(first, isNot(contains('附加条款')));
    expect(first, isNot(contains('通知正文')));
    for (final index in ['-1', '99', '0', '2', 'foo', '1.5']) {
      await invoke(['read', 'regulation', '--block-index', index], usage: true);
    }
    await invoke(['read', 'regulation', '--block-index'], usage: true);
    await invoke(['outline', 'regulation', '--block-index', '1'], usage: true);
    await invoke(['original', 'regulation', '--block-index', '1'], usage: true);
    await invoke(['outline', 'catalog', '--open'], usage: true);
    await invoke(['outline', 'catalog', '--preview', '--json'], usage: true);
    await invoke(['read', 'catalog', '--block-index', '4', '--open'], usage: true);
    await invoke(['read', 'catalog', '--block-index', '4', '--preview', '--json'], usage: true);
    await invoke(['read', 'catalog', '--block-index', '4', '--ai-rule-read'], usage: true);
  });

  test('every bundled GUI reader destination opens the matching CLI blocks', () async {
    final dir = await Directory.systemTemp.createTemp('sjx_rules_bundle_');
    addTearDown(() => dir.delete(recursive: true));
    final gui = ProviderContainer(overrides: [
      rulesAssetReaderProvider.overrideWithValue((asset) => File(asset).readAsString()),
    ]);
    addTearDown(gui.dispose);
    final catalog = await gui.read(rulesCatalogProvider.future);
    expect(catalog.docs, isNotEmpty);
    Future<Map<String, dynamic>> cli(List<String> args) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([
        'rules', ...args, '--cached', '--json', '--assets-dir', Directory('assets').absolute.path,
        '--data-dir', dir.path,
      ], out: out, err: err);
      expect(code, 0, reason: '$args: $err');
      return jsonDecode(out.toString())['data'] as Map<String, dynamic>;
    }

    var destinations = 0;
    for (final doc in catalog.docs) {
      final article = await gui.read(rulesArticleProvider(doc).future);
      final entries = ruleReaderOutline(article, doc.template);
      final menu = await cli(['outline', doc.id]);
      expect(menu['outline'], [for (final e in entries)
        {'kind': e.kind.name, 'label': e.label, 'blockIndex': e.blockIndex},
      ], reason: doc.id);
      expect(menu['parentNotice']?['id'], doc.parentId, reason: doc.id);
      expect((menu['attachments'] as List).map((child) => child['id']),
          catalog.childrenOf(doc.id).map((child) => child.id), reason: doc.id);
      final family = catalog.familyOf(doc.id);
      expect(menu['family']?['defaultId'], family?.defaultDoc.id, reason: doc.id);
      if (family != null) {
        expect((menu['family']['members'] as List).map((member) => member['id']),
            family.members.map((member) => member.doc.id), reason: doc.id);
      }
      if (entries.isEmpty) continue;
      final full = await cli(['read', doc.id]);
      final blocks = full['blocks'] as List;
      expect(blocks, hasLength(article.blocks.length));
      for (final (i, entry) in entries.indexed) {
        final index = entry.blockIndex;
        final part = await cli(['read', doc.id, '--block-index', '$index']);
        expect(part['selection'], menu['outline'][i]);
        final end = doc.template == RuleTemplate.catalog ? index + 1
            : i + 1 < entries.length ? entries[i + 1].blockIndex : blocks.length;
        expect(part['blocks'], blocks.sublist(index, end), reason: '${doc.id} @ $index');
        destinations++;
      }
    }
    expect(destinations, greaterThan(0));
    debugPrint('Checked ${catalog.docs.length} documents and $destinations reader destinations.');
  }, timeout: const Timeout(Duration(minutes: 2)));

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
