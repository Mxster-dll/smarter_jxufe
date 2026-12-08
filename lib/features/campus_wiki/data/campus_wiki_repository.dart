import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../kernel/app_kernel.dart';
import '../domain/campus_wiki_page.dart';
import '../domain/wiki_block.dart';
import 'campus_wiki_library.dart';

export 'campus_wiki_library.dart' show kCampusWikiAssetRoot, kCampusWikiCatalogAsset;

/// 江财校园百科数据入口：资产常量 + Riverpod 提供者。
///
/// 与「规章制度」（`features/rules/`）同一套范式：**内容随包进 `assets/`、运行时解析**，
/// 学校改版只换资产、不改代码。
final campusWikiAssetReaderProvider = Provider<Future<String> Function(String)>(
  (ref) => rootBundle.loadString,
);

final _campusWikiLibraryProvider = Provider<CampusWikiLibrary>((ref) {
  return AppKernel.instance.campusWikiLibrary(
    assetReader: ref.watch(campusWikiAssetReaderProvider),
  );
});

/// 目录（整棵树 + 出处）。
final campusWikiCatalogProvider = FutureProvider<CampusWikiCatalog>(
  (ref) => ref.watch(_campusWikiLibraryProvider).catalog(),
);

/// 单页正文：按页懒加载 + 解析（缓存由 Riverpod 的 family 负责）。
///
/// 为什么按页而不是整本一次性解析：正文里 **图片引用 397 处**，整本一次解析出来
/// 会让首屏白等（≈6 万字 / 124 页）；按页懒加载后，进入某一页只解析那一页。
final campusWikiArticleProvider =
    FutureProvider.family<List<WikiBlock>, CampusWikiPage>(
      (ref, page) async =>
          (await ref.watch(_campusWikiLibraryProvider).article(page)).blocks,
    );

/// 全量正文（pageId → 正文原文）—— 只给「搜正文」用。
///
/// 实测整本正文约 6 万字 / 110 个文件，一次性读进内存完全可接受；
/// 页面在**用户第一次输入检索词时**才触发它（`ref.read`，不预热首屏）。
final campusWikiBodiesProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  final library = ref.watch(_campusWikiLibraryProvider);
  final catalog = await ref.watch(campusWikiCatalogProvider.future);
  return library.bodies(catalog);
});

/// 预取全量正文（幂等；已经取过就直接返回）。
Future<Map<String, String>> loadCampusWikiBodies(Ref ref) =>
    ref.read(campusWikiBodiesProvider.future);
