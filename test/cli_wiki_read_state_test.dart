import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  test(
    'wiki read distinguishes directories, empty text and unreadable text',
    () async {
      final dir = await Directory.systemTemp.createTemp('sjxufe_wiki_read_');
      addTearDown(() => dir.delete(recursive: true));
      final assets = '${dir.path}/assets';
      final catalog = File('$assets/campus_wiki/meta/catalog.json');
      await catalog.parent.create(recursive: true);
      await catalog.writeAsString(
        jsonEncode({
          'root': {
            'id': 'root',
            'title': '百科',
            'children': [
              {
                'id': 'directory',
                'title': '入学指南',
                'children': [
                  {'id': 'leaf', 'title': '待补充'},
                  {'id': 'blank', 'title': '空稿', 'content': 'content/blank.md'},
                  {
                    'id': 'missing',
                    'title': '缺失的稿件',
                    'content': 'content/missing.md',
                  },
                  {
                    'id': 'article',
                    'title': '可读正文',
                    'content': 'content/article.md',
                  },
                ],
              },
            ],
          },
        }),
      );
      final blank = File('$assets/campus_wiki/content/blank.md');
      await blank.parent.create(recursive: true);
      await blank.writeAsString('  \n');
      const markdown = '示例正文';
      await File(
        '$assets/campus_wiki/content/article.md',
      ).writeAsString(markdown);

      Future<String> read(String id, {bool human = false, int code = 0}) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final result = await runCli(
          [
            'wiki',
            'read',
            id,
            human ? '--human' : '--json',
            '--cached',
            '--assets-dir',
            assets,
            '--data-dir',
            '${dir.path}/data',
          ],
          out: out,
          err: err,
        );
        expect(result, code, reason: '$out | $err');
        return out.toString();
      }

      final directory = jsonDecode(await read('directory'))['data'];
      expect(directory['markdown'], isNull);
      expect(directory['blocks'], isEmpty);
      expect(directory['emptyState']['reason'], 'directory_only');
      final human = await read('directory', human: true);
      expect(human, contains('这一页在原始文档里只有子页目录，没有独立正文。'));
      expect(human, contains('sjxufe wiki list directory'));

      final leaf = jsonDecode(await read('leaf'))['data'];
      expect(leaf['emptyState'], {
        'reason': 'no_article',
        'message': '这一页没有独立正文，也没有子页。',
      });
      final empty = jsonDecode(await read('blank'))['data'];
      expect(empty['markdown'], '  \n');
      expect(empty['emptyState'], {
        'reason': 'empty_article',
        'message': '这一页的正文为空。',
      });

      final missing = jsonDecode(await read('missing', code: 6));
      expect(missing['error']['code'], 'unavailable');
      final article = jsonDecode(await read('article'))['data'];
      expect(article['emptyState'], isNull);
      expect((await read('article', human: true)).trim(), markdown);
    },
  );
}
