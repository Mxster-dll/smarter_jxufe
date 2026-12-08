/// 江财校园百科 —— 资料库运行时解析的领域模型。
///
/// 口径（照 AGENTS.md §26「资料库运行时解析」那套）：内容进 `assets/campus_wiki/`，
/// **运行时解析**，学校改版只换资产、不改代码。同理也不把目录写死成静态数据 ——
/// 目录本身就是资产 `meta/catalog.json`。
library;

/// Only reported after the article was read successfully (or no asset exists
/// by design). A failed asset read is not an empty article.
enum WikiArticleEmptyState {
  directoryOnly('directory_only', '这一页在原始文档里只有子页目录，没有独立正文。'),
  noArticle('no_article', '这一页没有独立正文，也没有子页。'),
  emptyArticle('empty_article', '这一页的正文为空。');

  const WikiArticleEmptyState(this.reason, this.message);

  final String reason;
  final String message;
}

/// 一个「页」（文档里的一节 / 一子页）。目录树与正文都以它为单位。
class CampusWikiPage {
  /// 文档内的稳定 id（用于定位与测试断言）。
  final String id;

  /// 页标题。
  final String title;

  /// 页图标（emoji；抓不到的为空串）。
  final String icon;

  /// 正文 md 的资产路径（`assets/campus_wiki/content/…`）；**空 = 这一页没有正文**
  /// （纯目录页，例如「选课指南」「附录文件」本身只是一张链接表）。
  final String contentAsset;

  final List<CampusWikiPage> children;

  const CampusWikiPage({
    required this.id,
    required this.title,
    this.icon = '',
    this.contentAsset = '',
    this.children = const [],
  });

  bool get hasContent => contentAsset.isNotEmpty;

  bool get hasChildren => children.isNotEmpty;

  WikiArticleEmptyState? articleEmptyState({required bool hasBlocks}) {
    if (hasBlocks) return null;
    if (hasContent) return WikiArticleEmptyState.emptyArticle;
    return hasChildren
        ? WikiArticleEmptyState.directoryOnly
        : WikiArticleEmptyState.noArticle;
  }

  factory CampusWikiPage.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'];
    return CampusWikiPage(
      id: (json['id'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      icon: (json['icon'] as String?) ?? '',
      contentAsset: (json['content'] as String?) ?? '',
      children: rawChildren is List
          ? [
              for (final c in rawChildren)
                if (c is Map<String, dynamic>) CampusWikiPage.fromJson(c),
            ]
          : const [],
    );
  }
}

/// 内容出处（页脚要标出来的那两样）。
class CampusWikiSource {
  final String title;
  final String platform;
  final String capturedAt;
  final String note;

  const CampusWikiSource({
    required this.title,
    required this.platform,
    required this.capturedAt,
    required this.note,
  });

  factory CampusWikiSource.fromJson(Map<String, dynamic> json) =>
      CampusWikiSource(
        title: (json['title'] ?? '') as String,
        platform: (json['platform'] ?? '') as String,
        capturedAt: (json['capturedAt'] ?? '') as String,
        note: (json['note'] ?? '') as String,
      );
}

/// 整本百科：一棵目录树 + 出处。
class CampusWikiCatalog {
  final CampusWikiSource source;
  final CampusWikiPage root;

  const CampusWikiCatalog({required this.source, required this.root});

  factory CampusWikiCatalog.fromJson(Map<String, dynamic> json) =>
      CampusWikiCatalog(
        source: CampusWikiSource.fromJson(
          (json['source'] as Map<String, dynamic>?) ?? const {},
        ),
        root: CampusWikiPage.fromJson(
          (json['root'] as Map<String, dynamic>?) ?? const {},
        ),
      );

  /// 深度优先的全部页（含根）。
  List<CampusWikiPage> get allPages => _flatten(root);

  static List<CampusWikiPage> _flatten(CampusWikiPage p) => [
    p,
    for (final c in p.children) ..._flatten(c),
  ];

  /// 有正文的页（搜索、正文计数用）。
  List<CampusWikiPage> get pagesWithContent =>
      allPages.where((p) => p.hasContent).toList();

  CampusWikiPage? byId(String id) {
    for (final p in allPages) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 从根到 [id] 的路径（含自身）；找不到返回空表。
  List<CampusWikiPage> pathTo(String id) {
    final out = <CampusWikiPage>[];
    bool walk(CampusWikiPage p) {
      out.add(p);
      if (p.id == id) return true;
      for (final c in p.children) {
        if (walk(c)) return true;
      }
      out.removeLast();
      return false;
    }

    return walk(root) ? out : const [];
  }

  /// 祖先链（不含自身，根在前）。
  List<CampusWikiPage> ancestorsOf(String id) {
    final path = pathTo(id);
    return path.length <= 1 ? const [] : path.sublist(0, path.length - 1);
  }
}

/// 一条搜索命中：命中的页 + 命中所在的那一行（正文命中时给上下文）。
class CampusWikiHit {
  final CampusWikiPage page;

  /// 命中片段的原文（标题命中时 = 标题本身）。
  final String snippet;

  /// 命中在正文里（而不是标题里）。
  final bool inBody;

  const CampusWikiHit({
    required this.page,
    required this.snippet,
    required this.inBody,
  });
}
