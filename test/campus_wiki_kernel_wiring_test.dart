import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/campus_wiki/data/campus_wiki_repository.dart';

void main() {
  test(
    'bundle-backed wiki loads articles lazily and preserves readable search results',
    () async {
      const catalogJson =
          '{"root":{"id":"root","title":"百科","children":['
          '{"id":"readable","title":"示例正文","content":"content/readable.md"},'
          '{"id":"missing","title":"缺失正文","content":"content/missing.md"},'
          '{"id":"directory","title":"目录"}]}}';
      const readableAsset = 'assets/campus_wiki/content/readable.md';
      const missingAsset = 'assets/campus_wiki/content/missing.md';
      const markdown = '示例内容可读取。';
      final requested = <String>{};
      Future<String> readBundle(String asset) async {
        requested.add(asset);
        return switch (asset) {
          kCampusWikiCatalogAsset => catalogJson,
          readableAsset => markdown,
          _ => throw StateError('Asset unavailable'),
        };
      }

      final container = ProviderContainer(
        overrides: [
          campusWikiAssetReaderProvider.overrideWithValue(readBundle),
        ],
      );
      addTearDown(container.dispose);

      final catalog = await container.read(campusWikiCatalogProvider.future);
      expect(catalog.root.children.map((page) => page.id), [
        'readable',
        'missing',
        'directory',
      ]);
      expect(requested, {kCampusWikiCatalogAsset});

      final page = catalog.byId('readable')!;
      final blocks = await container.read(
        campusWikiArticleProvider(page).future,
      );
      expect(blocks.single.text, markdown);
      expect(requested, {kCampusWikiCatalogAsset, readableAsset});

      final bodies = await container.read(campusWikiBodiesProvider.future);
      expect(bodies, {'readable': markdown});
      expect(requested, {kCampusWikiCatalogAsset, readableAsset, missingAsset});
    },
  );
}
