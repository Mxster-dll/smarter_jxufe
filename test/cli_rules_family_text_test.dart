import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  late Directory temp;
  late Directory assets;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sjx_rules_family_text_');
    addTearDown(() => temp.delete(recursive: true));
    assets = Directory('${temp.path}/assets');
    final catalog = File('${assets.path}/rules/meta/rules_catalog.json');
    await catalog.create(recursive: true);
    await catalog.writeAsString(jsonEncode(_catalog));
  });

  Future<String> list(List<String> flags) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli([
      'rules', 'list', '--cached', '--assets-dir', assets.path,
      '--data-dir', '${temp.path}/data', ...flags,
    ], out: out, err: err);
    expect(code, 0, reason: '$out\n$err');
    expect(err.toString(), isEmpty);
    return out.toString();
  }

  test('human list shows family default, labels and exact member IDs', () async {
    final output = await list(['--human']);

    expect(output, contains('【学科竞赛】'));
    expect(output, contains('竞赛管理办法（默认：rules-new · 竞赛管理办法 · 2025年）'));
    expect(output, contains('rules-new · 2025年修订 · 竞赛管理办法'));
    expect(output, contains('rules-old · 2020年版 · 竞赛管理办法'));
    expect(output.indexOf('竞赛管理办法（默认'), lessThan(output.indexOf('rules-new')));
    expect(output.indexOf('rules-new'), lessThan(output.indexOf('rules-old')));
  });

  test('human query filters by family names and member labels', () async {
    final byLabel = await list(['--human', '--query', '2020年版']);
    expect(byLabel, contains('竞赛管理办法'));
    expect(byLabel, contains('rules-old · 2020年版'));
    expect(byLabel, isNot(contains('规章制度总则')));

    final byFamilyName = await list(['--human', '--query', '总则']);
    expect(byFamilyName, contains('规章制度总则'));
    expect(byFamilyName, isNot(contains('竞赛管理办法')));
  });

  test('human group filter and empty result follow filtered family order', () async {
    final grouped = await list(['--human', '--group', '学科竞赛']);
    expect(grouped, contains('【学科竞赛】'));
    expect(grouped, isNot(contains('【校级规章】')));

    final empty = await list(['--human', '--query', '无此规则']);
    expect(empty, contains('未找到匹配的规则文件'));
    expect(empty, isNot(contains('【')));
  });

  test('JSON family projection remains unchanged', () async {
    final data = jsonDecode(await list([])) as Map<String, dynamic>;
    final envelope = data['data'] as Map<String, dynamic>;
    expect(envelope['families'], [
      {
        'name': '竞赛管理办法', 'group': '学科竞赛', 'defaultId': 'rules-new',
        'members': [
          {'id': 'rules-new', 'title': '竞赛管理办法', 'group': '学科竞赛', 'template': 'regulation', 'year': '2025', 'label': '2025年修订'},
          {'id': 'rules-old', 'title': '竞赛管理办法', 'group': '学科竞赛', 'template': 'regulation', 'year': '2020', 'label': '2020年版'},
        ],
      },
      {
        'name': '规章制度总则', 'group': '校级规章', 'defaultId': 'rules-general',
        'members': [
          {'id': 'rules-general', 'title': '规章制度总则', 'group': '校级规章', 'template': 'regulation', 'year': '2024', 'label': '现行版'},
        ],
      },
    ]);
  });
}

const _catalog = {
  'groups': ['学科竞赛', '校级规章'],
  'docs': [
    {'id': 'rules-new', 'file': 'new.md', 'pdf': 'new.pdf', 'title': '竞赛管理办法', 'group': '学科竞赛', 'year': '2025'},
    {'id': 'rules-old', 'file': 'old.md', 'pdf': 'old.pdf', 'title': '竞赛管理办法', 'group': '学科竞赛', 'year': '2020'},
    {'id': 'rules-general', 'file': 'general.md', 'pdf': 'general.pdf', 'title': '规章制度总则', 'group': '校级规章', 'year': '2024'},
  ],
  'families': [
    {
      'name': '竞赛管理办法', 'group': '学科竞赛', 'default': 'rules-new',
      'members': [
        {'id': 'rules-new', 'label': '2025年修订'},
        {'id': 'rules-old', 'label': '2020年版'},
      ],
    },
    {
      'name': '规章制度总则', 'group': '校级规章', 'default': 'rules-general',
      'members': [
        {'id': 'rules-general', 'label': '现行版'},
      ],
    },
  ],
};
