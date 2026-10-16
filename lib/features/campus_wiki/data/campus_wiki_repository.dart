import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/campus_wiki_page.dart';
import '../domain/wiki_block.dart';
import 'wiki_md_parser.dart';

/// 江财校园百科数据入口：资产常量 + Riverpod 提供者。
///
/// 与「规章制度」（`features/rules/`）同一套范式：**内容随包进 `assets/`、运行时解析**，
/// 学校改版只换资产、不改代码。
const kCampusWikiAssetRoot = 'assets/campus_wiki/';
const kCampusWikiCatalogAsset = '${kCampusWikiAssetRoot}meta/catalog.json';

/// 目录（整棵树 + 出处）。
final campusWikiCatalogProvider = FutureProvider<CampusWikiCatalog>((ref) async {
  final json = await rootBundle.loadString(kCampusWikiCatalogAsset);
  return CampusWikiCatalog.fromJson(jsonDecode(json) as Map<String, dynamic>);
});

/// 单页正文：按页懒加载 + 解析（缓存由 Riverpod 的 family 负责）。
///
/// 为什么按页而不是整本一次性解析：正文里 **图片引用 397 处**，整本一次解析出来
/// 会让首屏白等（≈6 万字 / 124 页）；按页懒加载后，进入某一页只解析那一页。
final campusWikiArticleProvider =
    FutureProvider.family<List<WikiBlock>, CampusWikiPage>((ref, page) async {
      if (!page.hasContent) return const [];
      final md = await rootBundle.loadString('$kCampusWikiAssetRoot${page.contentAsset}');
      return const WikiMdParser().parse(md);
    });

/// 全量正文（pageId → 正文原文）—— 只给「搜正文」用。
///
/// 实测整本正文约 6 万字 / 110 个文件，一次性读进内存完全可接受；
/// 页面在**用户第一次输入检索词时**才触发它（`ref.read`，不预热首屏）。
final campusWikiBodiesProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  final catalog = await ref.watch(campusWikiCatalogProvider.future);
  final out = <String, String>{};
  for (final page in catalog.pagesWithContent) {
    try {
      out[page.id] = await rootBundle.loadString(
        '$kCampusWikiAssetRoot${page.contentAsset}',
      );
    } catch (_) {
      // 单个文件读不到不该让整次检索失败：跳过它即可。
    }
  }
  return out;
});

/// 预取全量正文（幂等；已经取过就直接返回）。
Future<Map<String, String>> loadCampusWikiBodies(Ref ref) =>
    ref.read(campusWikiBodiesProvider.future);
