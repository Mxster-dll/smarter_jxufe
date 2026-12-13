import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/campus_wiki/data/campus_wiki_repository.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_block.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/wiki_search.dart';

void main() {
  test(
    'bundled wiki GUI pages, search hits and images are reachable from the CLI',
    () async {
      final dir = await Directory.systemTemp.createTemp('sjx_wiki_bundle_');
      addTearDown(() => dir.delete(recursive: true));
      final gui = ProviderContainer(
        overrides: [
          campusWikiAssetReaderProvider.overrideWithValue(
            (asset) => File(asset).readAsString(),
          ),
        ],
      );
      addTearDown(gui.dispose);
      final catalog = await gui.read(campusWikiCatalogProvider.future);
      final bodies = await gui.read(campusWikiBodiesProvider.future);
      expect(bodies.length, catalog.pagesWithContent.length);
      Future<String> invoke(List<String> args) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runCli(
          [
            'wiki',
            ...args,
            '--cached',
            '--assets-dir',
            Directory('assets').absolute.path,
            '--data-dir',
            dir.path,
          ],
          out: out,
          err: err,
        );
        expect(code, 0, reason: '$args: $err');
        return out.toString();
      }

      Future<Map<String, dynamic>> data(List<String> args) async =>
          jsonDecode(await invoke([...args, '--json']))['data']
              as Map<String, dynamic>;
      final ids = <String>{};
      final images = <String>{};
      var references = 0;
      for (final page in catalog.allPages) {
        expect(
          ids.add(page.id),
          isTrue,
          reason: 'Duplicate page ID ${page.id}',
        );
        final menu = await data(['list', page.id]);
        expect(
          (menu['children'] as List).map((e) => e['id']),
          page.children.map((p) => p.id),
        );
        final article = await data(['read', page.id]);
        expect(article['title'], page.title);
        expect(article['icon'] ?? '', page.icon);
        expect(article['markdown'], bodies[page.id]);
        expect(article['source']['capturedAt'], catalog.source.capturedAt);
        expect(
          (article['path'] as List).map((e) => e['id']),
          catalog.pathTo(page.id).map((p) => p.id),
        );
        final blocks = await gui.read(campusWikiArticleProvider(page).future);
        expect(article['blocks'], hasLength(blocks.length));
        var imageIndex = 0;
        for (final (i, block) in blocks.indexed) {
          final cli = article['blocks'][i];
          expect(cli['kind'], block.kind.name);
          if (block.kind == WikiBlockKind.image) {
            imageIndex++;
            references++;
            expect(cli['imageIndex'], imageIndex);
            expect(cli['asset'], block.imageAsset);
            final preview = await data([
              'image',
              page.id,
              '$imageIndex',
              '--preview',
            ]);
            expect(preview['caption'], block.caption);
            expect(preview['mimeType'], 'image/webp');
            expect(preview.containsKey('path'), isFalse);
            expect(
              base64Decode(preview['base64']),
              await File(block.imageAsset).readAsBytes(),
            );
            images.add(block.imageAsset);
          } else if (block.table case final table?) {
            expect(cli['headers'], table.headers);
            expect(cli['rows'], table.rows);
          } else {
            expect(cli['text'], block.text);
          }
        }
        if (imageIndex > 0) {
          final text = await invoke(['read', page.id, '--human']);
          expect(text, contains('wiki image ${page.id} $imageIndex'));
        }
      }
      expect(images, isNotEmpty);
      for (final query in ['选课', '图书馆', '校园', '校区']) {
        final search = await data(['search', query]);
        expect(search['bodySearch']['status'], 'complete');
        expect(
          (search['titleHits'] as List).map((e) => e['id']),
          searchTitles(catalog, query).map((hit) => hit.page.id),
        );
        expect(
          (search['bodyHits'] as List).map((e) => e['id']),
          searchBodyIndex(
            catalog,
            query,
            bodies,
          ).hits.map((hit) => hit.page.id),
        );
      }
      debugPrint(
        'Wiki: ${ids.length} pages, ${bodies.length} articles, $references images (${images.length} distinct).',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
