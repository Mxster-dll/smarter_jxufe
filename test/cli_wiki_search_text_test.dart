import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  test('wiki human search preserves title location and incomplete coverage', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe_wiki_search_');
    addTearDown(() => dir.delete(recursive: true));
    final assets = '${dir.path}/assets';
    final catalog = File('$assets/campus_wiki/meta/catalog.json');
    await catalog.parent.create(recursive: true);
    await catalog.writeAsString(jsonEncode({
      'root': {
        'id': 'root', 'title': '百科', 'children': [
          {
            'id': 'area', 'title': '学习生活', 'children': [
              {'id': 'page', 'title': '图书馆指南', 'content': 'content/page.md'},
              {'id': 'missing', 'title': '其他内容', 'content': 'content/missing.md'},
            ],
          },
        ],
      },
    }));
    final page = File('$assets/campus_wiki/content/page.md');
    await page.parent.create(recursive: true);
    await page.writeAsString('这篇文章未提到搜索词。');

    Future<String> search(String query, List<String> flags) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([
        'wiki', 'search', query, '--cached', '--assets-dir', assets,
        '--data-dir', '${dir.path}/data', ...flags,
      ], out: out, err: err);
      expect(code, 0, reason: '$out\n$err');
      expect(err.toString(), isEmpty);
      return out.toString();
    }

    final human = await search('图书馆', ['--human']);
    expect(human, contains('有 1 页正文未能读取，搜索结果可能不完整。'));
    expect(human, contains('标题命中（1）\n图书馆指南 [page]\n  学习生活'));
    expect(human, contains('正文命中（0）\n已读取的正文中没有找到匹配'));
    expect(human, isNot(contains('没有匹配「')));

    final data = (jsonDecode(await search('图书馆', [])) as Map)['data'] as Map;
    expect(data['titleHits'], [
      {
        'id': 'page', 'title': '图书馆指南', 'hasContent': true,
        'snippet': '图书馆指南', 'location': '学习生活',
      },
    ]);
    expect(data['bodySearch'], {'status': 'partial', 'unavailablePageIds': ['missing']});
    expect(data['display'], {
      'emptyMessage': null,
      'emptySuggestion': null,
      'coverageMessage': '有 1 页正文未能读取，搜索结果可能不完整。',
      'showBodyHits': true,
      'bodyEmptyMessage': '已读取的正文中没有找到匹配',
    });

    final titleOnly = (jsonDecode(await search('不存在', ['--titles-only']))
        as Map)['data'] as Map;
    expect(titleOnly['bodySearch']['status'], 'not_requested');
    expect(titleOnly['display'], {
      'emptyMessage': '没有匹配「不存在」的条目',
      'emptySuggestion': '试试切到「搜正文」',
      'coverageMessage': null,
      'showBodyHits': false,
      'bodyEmptyMessage': null,
    });
    expect(await search('不存在', ['--titles-only', '--human']),
        contains('试试切到「搜正文」'));

    await page.delete();
    final unavailable = (jsonDecode(await search('不存在', [])) as Map)['data'] as Map;
    expect(unavailable['bodySearch']['status'], 'unavailable');
    expect(unavailable['display'], {
      'emptyMessage': null,
      'emptySuggestion': null,
      'coverageMessage': '有 2 页正文未能读取，搜索结果可能不完整。',
      'showBodyHits': false,
      'bodyEmptyMessage': null,
    });
  });
}
