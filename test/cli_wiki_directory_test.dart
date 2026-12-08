import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  test('wiki directory can expand one branch by page ID without loading articles', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe_wiki_dir_');
    addTearDown(() => dir.delete(recursive: true));
    final assets = '${dir.path}/assets';
    final catalog = File('$assets/campus_wiki/meta/catalog.json');
    await catalog.parent.create(recursive: true);
    await catalog.writeAsString(jsonEncode({
      'source': {'title': '测试百科'},
      'root': {
        'id': 'root', 'title': '百科', 'children': [
          {
            'id': 'study', 'title': '学习生活', 'children': [
              {
                'id': 'library', 'title': '图书馆', 'children': [
                  {'id': 'guide', 'title': '入馆指南', 'content': 'content/guide.md'},
                ],
              },
              {'id': 'timetable', 'title': '课表', 'content': 'content/timetable.md'},
            ],
          },
          {'id': 'campus', 'title': '校园生活'},
        ],
      },
    }));

    Future<String> list(List<String> args, {int exitCode = 0}) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([
        'wiki', 'list', ...args, '--cached', '--assets-dir', assets,
        '--data-dir', '${dir.path}/data',
      ], out: out, err: err);
      expect(code, exitCode, reason: '$out | $err');
      return out.toString();
    }

    final data = (jsonDecode(await list(['study'])) as Map)['data'] as Map;
    expect(data['source']['title'], '测试百科');
    expect(data['path'].map((page) => page['id']), ['root', 'study']);
    expect(data['children'], [
      {'id': 'library', 'title': '图书馆', 'hasContent': false, 'hasChildren': true},
      {'id': 'timetable', 'title': '课表', 'hasContent': true, 'hasChildren': false},
    ]);

    final human = await list(['--human']);
    expect(human, contains('学习生活 [study]'));
    expect(human, contains('校园生活 [campus]'));
    expect(human, isNot(contains('图书馆')));
    final branch = await list(['library', '--human']);
    expect(branch, contains('百科 › 学习生活 › 图书馆'));
    expect(branch, contains('入馆指南 [guide]'));
    expect(await list(['guide', '--human']), contains('没有子页'));
    await list(['missing'], exitCode: 2);

    final legacy = (jsonDecode(await list([])) as Map)['data'] as Map;
    expect(legacy.keys, unorderedEquals(['source', 'root']));
    expect(legacy['root']['children'][0]['children'][0]['children'], [
      {'id': 'guide', 'title': '入馆指南', 'hasContent': true, 'children': []},
    ]);
  });
}
