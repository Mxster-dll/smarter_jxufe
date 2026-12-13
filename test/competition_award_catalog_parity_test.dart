import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/competition_award_commands.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('award catalog exposes GUI class text and distinguishes no matches', () async {
    final root = await Directory.systemTemp.createTemp('award-catalog-parity-');
    addTearDown(() => root.delete(recursive: true));
    final assets = Directory.fromUri(root.uri.resolve('assets/'));
    final meta = File.fromUri(assets.uri.resolve('rules/meta/rules_catalog.json'));
    await meta.parent.create(recursive: true);
    await meta.writeAsString(jsonEncode({
      'groups': ['学科竞赛'],
      'docs': [
        {
          'id': 'synthetic-catalog',
          'file': 'synthetic.md',
          'pdf': 'synthetic.pdf',
          'title': '2025-2026 年学科竞赛目录',
          'group': '学科竞赛',
          'template': 'catalog',
        },
      ],
    }));
    final markdown = File.fromUri(assets.uri.resolve('rules/text/synthetic.md'));
    await markdown.parent.create(recursive: true);
    await markdown.writeAsString('''
# 2025-2026 年学科竞赛目录

## 一、Ⅰ类学科竞赛目录

<table><tr><td>序号</td><td>竞赛项目名称</td></tr>
<tr><td>1</td><td>虚构建模竞赛</td></tr></table>
''');

    Future<Map<String, Object?>> search(String keyword, Directory assetDir) async {
      final kernel = await AppKernel.open(dataDir: root.path);
      try {
        kernel.assetsDir = assetDir.path;
        final result = await CompetitionAwardCommand().run(CliRunContext(
          kernel: kernel,
          options: CliOptions(
            flags: {'cached': 'true'},
            positionals: ['competition-award', 'catalog', keyword],
          ),
          verbose: false,
          diagnostics: StringBuffer(),
        ));
        return result.data;
      } finally {
        await kernel.close();
      }
    }

    await HttpOverrides.runZoned(() async {
      final found = await search(' 建模 ', assets);
      expect(found['ready'], isTrue);
      expect(found['matchCount'], 1);
      expect(found, isNot(contains('emptyState')));
      expect((found['entries'] as List).single, containsPair('klassLabel', 'Ⅰ类'));
      expect(
        (found['entries'] as List).single,
        containsPair('klassDescription', '教育部、共青团中央主办的全国性综合竞赛'),
      );

      final empty = await search('不存在的竞赛', assets);
      expect(empty['ready'], isTrue);
      expect(empty['matchCount'], 0);
      expect(empty['entries'], isEmpty);
      expect(empty['emptyState'], {
        'reason': 'no_matches',
        'message': '没有匹配的竞赛，换个关键词试试。',
      });

      final absent = await search('建模', Directory.fromUri(root.uri.resolve('absent/')));
      expect(absent['ready'], isFalse);
      expect(absent['missing'], contains('competition-catalog'));
      expect(absent, isNot(contains('emptyState')));
    }, createHttpClient: (_) => fail('catalog search attempted network'));
  });
}
