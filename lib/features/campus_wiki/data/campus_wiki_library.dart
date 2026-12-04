import 'dart:convert';

import '../domain/campus_wiki_page.dart';
import '../domain/wiki_block.dart';
import 'wiki_md_parser.dart';

const kCampusWikiAssetRoot = 'assets/campus_wiki/';
const kCampusWikiCatalogAsset = '${kCampusWikiAssetRoot}meta/catalog.json';

/// The bundle/file adapter only supplies text; both frontends use this library.
class CampusWikiLibrary {
  const CampusWikiLibrary(this._readText);

  final Future<String> Function(String asset) _readText;

  Future<CampusWikiCatalog> catalog() async => CampusWikiCatalog.fromJson(
    jsonDecode(await _readText(kCampusWikiCatalogAsset)) as Map<String, dynamic>,
  );

  Future<String?> markdown(CampusWikiPage page) async {
    if (!page.hasContent) return null;
    final asset = page.contentAsset;
    final segments = asset.split('/');
    if (!asset.startsWith('content/') || !asset.endsWith('.md') ||
        asset.contains('\\') || asset.contains(':') ||
        segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw FormatException('无效的百科正文资产路径', asset);
    }
    return _readText('$kCampusWikiAssetRoot$asset');
  }

  Future<({String? markdown, List<WikiBlock> blocks})> article(
    CampusWikiPage page,
  ) async {
    final raw = await markdown(page);
    return (
      markdown: raw,
      blocks: raw == null ? const <WikiBlock>[] : const WikiMdParser().parse(raw),
    );
  }

  Future<Map<String, String>> bodies(CampusWikiCatalog catalog) async {
    final result = <String, String>{};
    for (final page in catalog.pagesWithContent) {
      try {
        final body = await markdown(page);
        if (body != null) result[page.id] = body;
      } catch (_) {
        // One missing document should not make the rest unsearchable.
      }
    }
    return result;
  }
}
