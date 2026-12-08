import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  test(
    'wiki image returns the selected bundled WebP without a local path',
    () async {
      final dir = await Directory.systemTemp.createTemp('sjxufe_wiki_image_');
      addTearDown(() => dir.delete(recursive: true));
      final assets = '${dir.path}/assets';
      final catalog = File('$assets/campus_wiki/meta/catalog.json');
      await catalog.parent.create(recursive: true);
      await catalog.writeAsString(
        jsonEncode({
          'root': {
            'id': 'example',
            'title': '示例页',
            'content': 'content/example.md',
          },
        }),
      );
      final article = File('$assets/campus_wiki/content/example.md');
      await article.parent.create(recursive: true);
      await article.writeAsString(
        '![未收录](img/missing.webp)\n![示例配图](img/sample.webp)\n'
        '![损坏](img/bad.webp)\n![越界](img/../private.webp)\n'
        '![过大](img/large.webp)',
      );
      const webp =
          'UklGRkIAAABXRUJQVlA4WAoAAAAQAAAAAQAAAQAAQUxQSAQAAAABiIgIVlA4IBgAAAAwAQCdASoCAAIAAcAsJaQAA3AA/vxKAAA=';
      final picture = File('$assets/campus_wiki/img/sample.webp');
      await picture.parent.create();
      await picture.writeAsBytes(base64Decode(webp));
      await File(
        '$assets/campus_wiki/img/bad.webp',
      ).writeAsString('not an image');
      await File(
        '$assets/campus_wiki/private.webp',
      ).writeAsBytes(base64Decode(webp));
      final large = await File(
        '$assets/campus_wiki/img/large.webp',
      ).open(mode: FileMode.write);
      await large.writeFrom(base64Decode(webp));
      await large.truncate(4 * 1024 * 1024 + 1);
      await large.close();

      Future<({int exit, String out, String err})> run(
        List<String> args,
      ) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final exit = await runCli(
          [
            'wiki',
            ...args,
            '--cached',
            '--assets-dir',
            assets,
            '--data-dir',
            '${dir.path}/data',
          ],
          out: out,
          err: err,
        );
        return (exit: exit, out: out.toString(), err: err.toString());
      }

      final result = await run([
        'image',
        'example',
        '2',
        '--preview',
        '--json',
      ]);
      expect(result.exit, 0, reason: '${result.out} ${result.err}');
      expect(result.err, isEmpty);
      expect(jsonDecode(result.out)['data'], {
        'pageId': 'example',
        'imageIndex': 2,
        'asset': 'assets/campus_wiki/img/sample.webp',
        'caption': '示例配图',
        'mimeType': 'image/webp',
        'base64': webp,
      });

      final leadingFlag = await run([
        'image',
        '--preview',
        'example',
        '2',
        '--json',
      ]);
      expect(leadingFlag.exit, 0, reason: leadingFlag.out);
      expect(jsonDecode(leadingFlag.out)['data'], jsonDecode(result.out)['data']);

      final pathOnly = await run(['image', 'example', '2', '--json']);
      expect(pathOnly.exit, 0);
      expect(
        jsonDecode(pathOnly.out)['data']['path'],
        await picture.resolveSymbolicLinks(),
      );
      expect(jsonDecode(pathOnly.out)['data'], isNot(contains('base64')));

      for (final index in ['1', '3', '4', '5']) {
        final rejected = await run([
          'image',
          'example',
          index,
          '--preview',
          '--json',
        ]);
        expect(rejected.exit, 6, reason: rejected.out);
        expect(jsonDecode(rejected.out)['error']['code'], 'unavailable');
        expect(rejected.out, isNot(contains(dir.path)));
      }

      for (final args in [
        ['read', 'example', '--preview', '--json'],
        ['image', 'example', '2', '--preview'],
        ['image', 'example', '2', '--preview', '--json', '--human'],
        [
          'image',
          'example',
          '2',
          '--preview',
          '--json',
          '--output',
          '${dir.path}/new.webp',
        ],
      ]) {
        final rejected = await run(args);
        expect(rejected.exit, 2, reason: rejected.out);
      }
      expect(await File('${dir.path}/new.webp').exists(), isFalse);
    },
  );
}
