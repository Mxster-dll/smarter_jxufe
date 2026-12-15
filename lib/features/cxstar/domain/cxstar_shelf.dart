/// 畅想之星书架域模型（分类树 / 分类书单 / 检索）。
///
/// 数据来源（2026-09-14 实测，全部在 `/api` 前缀下）：
/// - `GET /api/system/categories?pinst=<pinst>` → 分类字典（`clc` 中图法 /
///   `subject` 学科 / `college` 院系三套体系，**不是 data 列表**）；
/// - `GET /api/categories/{categoryId}/books?page&size&pinst&sortField=
///   orderno&sortType=DESC&keyword=&Publishers=&Authors=&Pubdates=&Types=
///   &Aggs=true` → 书单（`data[]` + `total` + 分面聚合），`keyword` 即检索词；
/// - `GET /api/system/hotSearch?pinst=<pinst>` → 热门检索词。
library;

import 'cxstar_json.dart';
import 'cxstar_models.dart' show isCxstarResourceId;
export 'cxstar_json.dart' show cxstarNum;

/// 去掉检索结果里的高亮标签与实体（服务端会把命中词包成 `<em>…</em>`）。
String cxstarPlainText(String raw) {
  if (raw.isEmpty) return '';
  final noTags = raw.replaceAll(RegExp(r'<[^>]*>'), '');
  return noTags
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}

/// 分类节点（可嵌套；`children` 为空表示叶子）。
class CxstarCategoryNode {
  final String id;
  final String name;
  final int total;
  final List<CxstarCategoryNode> children;

  const CxstarCategoryNode({
    required this.id,
    required this.name,
    this.total = 0,
    this.children = const [],
  });

  bool get hasChildren => children.isNotEmpty;

  factory CxstarCategoryNode.fromJson(Map<String, dynamic> json) {
    final rawChildren = (json['children'] as List?) ?? const [];
    return CxstarCategoryNode(
      id: '${json['id'] ?? ''}',
      name: cxstarPlainText('${json['name'] ?? ''}'),
      total: cxstarNum(json['total']),
      children: [
        for (final c in rawChildren)
          if (c is Map) CxstarCategoryNode.fromJson(c.cast<String, dynamic>()),
      ],
    );
  }
}

/// 分类体系名（服务端键 → 中文）。
const Map<String, String> cxstarCategoryGroupLabels = {
  'clc': '中图法',
  'subject': '学科',
  'college': '院系',
};

const cxstarDefaultShelfGroupKey = 'clc';

/// The search panel shown before a keyword is submitted.
class CxstarHotSearchPanel {
  CxstarHotSearchPanel(Iterable<String> keywords)
    : keywords = List.unmodifiable(keywords);

  final List<String> keywords;
  static const title = '热门检索';
  static const guidance =
      '提示：按分类浏览请点右上角「退出检索」。书架与阅读器共用个人会话，'
      '在校园网内会自动 IP 免密，但个人进度需先「使用统一身份认证登录」。';

  String? get emptyText =>
      keywords.isEmpty ? '暂无热门词，直接输入关键词检索即可。' : null;
}

/// 检索总是查全库；没有分类时也使用全库路径。
String cxstarShelfCategoryId(String? selectedId, {String keyword = ''}) =>
    keyword.isNotEmpty || selectedId == null || selectedId.isEmpty
    ? '0'
    : selectedId;

String cxstarShelfResultTitle({
  required int total,
  required String keyword,
  String? categoryName,
}) {
  final scope = keyword.isEmpty ? (categoryName ?? '全部图书') : '「$keyword」';
  return '$scope · 共 $total 本';
}

typedef CxstarShelfSelection = ({
  CxstarCategoryNode root,
  CxstarCategoryNode? child,
});

/// 一套分类体系（如「中图法」的 22 个根节点）。
class CxstarCategoryGroup {
  final String key;
  final String label;
  final List<CxstarCategoryNode> roots;

  const CxstarCategoryGroup({
    required this.key,
    required this.label,
    required this.roots,
  });

  bool get isEmpty => roots.isEmpty;

  CxstarCategoryNode? get firstRoot => roots.isEmpty ? null : roots.first;

  /// 「全部」对应根节点；书架只显示直属子分类，不接受歧义 ID。
  CxstarShelfSelection? visibleSelectionOf(String id) {
    if (id == '0') return null;
    CxstarShelfSelection? selected;
    for (final root in roots) {
      if (root.id == id) {
        if (selected != null) return null;
        selected = (root: root, child: null);
      }
      for (final child in root.children) {
        if (child.id != id) continue;
        if (selected != null) return null;
        selected = (root: root, child: child);
      }
    }
    return selected;
  }

  factory CxstarCategoryGroup.fromJson(String key, List<dynamic> raw) {
    return CxstarCategoryGroup(
      key: key,
      label: cxstarCategoryGroupLabels[key] ?? key,
      roots: [
        for (final n in raw)
          if (n is Map) CxstarCategoryNode.fromJson(n.cast<String, dynamic>()),
      ],
    );
  }
}

/// 分类字典（三套体系 + 本机构藏书量）。
class CxstarShelfCategories {
  final List<CxstarCategoryGroup> groups;

  /// 本机构（`pinst`）可读总册数。
  final int total;

  /// 服务端给的机构别名（本机构 = `蛟湖经典阅读`）。
  final String venueName;

  const CxstarShelfCategories({
    required this.groups,
    this.total = 0,
    this.venueName = '',
  });

  CxstarCategoryGroup? groupOf(String key) {
    for (final g in groups) {
      if (g.key == key) return g;
    }
    return null;
  }

  /// 选中指定分类体系；不可用时按平台顺序选择第一组。
  CxstarCategoryGroup? preferredGroup([String key = cxstarDefaultShelfGroupKey]) =>
      groupOf(key) ?? (groups.isEmpty ? null : groups.first);

  factory CxstarShelfCategories.fromJson(Map<String, dynamic> json) {
    return CxstarShelfCategories(
      groups: [
        for (final key in cxstarCategoryGroupLabels.keys)
          if ((json[key] as List?)?.isNotEmpty ?? false)
            CxstarCategoryGroup.fromJson(key, json[key] as List),
      ],
      total: cxstarNum(json['total']),
      venueName: cxstarPlainText('${json['collegeName'] ?? ''}'),
    );
  }
}

/// 书单中的一本书（字段与服务端 `data[]` 一致，未用字段不建模）。
class CxstarBook {
  final String id;
  final String title;
  final String author;
  final String cover;
  final String publisher;
  final String publishDate;
  final String intro;
  final String isbn;

  /// 平台侧阅读人次（`readNum`，用于「热门」排序展示）。
  final int readNum;

  const CxstarBook({
    required this.id,
    required this.title,
    this.author = '',
    this.cover = '',
    this.publisher = '',
    this.publishDate = '',
    this.intro = '',
    this.isbn = '',
    this.readNum = 0,
  });

  bool get hasCover => cover.isNotEmpty;

  /// 书卡能否进入阅读器；不代表平台会允许在线阅读。
  bool get canOpenReader => isCxstarResourceId(id);

  /// 书架书卡只有一行副标题，优先使用作者。
  String get displaySubtitle => author.isEmpty ? publishDate : author;

  /// 副标题行：「作者 · 出版年 · 出版社」中可用部分。
  String get subtitle {
    final parts = [
      if (author.isNotEmpty) author,
      if (publishDate.isNotEmpty) publishDate,
      if (publisher.isNotEmpty) publisher,
    ];
    return parts.join(' · ');
  }

  factory CxstarBook.fromJson(Map<String, dynamic> json) => CxstarBook(
    id: '${json['id'] ?? ''}',
    title: cxstarPlainText('${json['title'] ?? ''}'),
    author: cxstarPlainText('${json['author'] ?? ''}'),
    cover: '${json['cover'] ?? ''}',
    publisher: cxstarPlainText('${json['publisher'] ?? ''}'),
    publishDate: cxstarPlainText('${json['publishDate'] ?? ''}'),
    intro: cxstarPlainText('${json['intro'] ?? ''}'),
    isbn: cxstarPlainText('${json['isbn'] ?? ''}'),
    readNum: cxstarNum(json['readNum']),
  );
}

/// 首批结果为空时，区分浏览分类与全库检索。
enum CxstarShelfEmptyReason {
  noBooksInCategory('no_books_in_category', '该分类下暂无图书。'),
  noSearchMatches('no_search_matches', '没有匹配的图书，换个关键词试试。');

  const CxstarShelfEmptyReason(this.code, this.text);

  final String code;
  final String text;

  static CxstarShelfEmptyReason forKeyword(String keyword) =>
      keyword.isEmpty ? noBooksInCategory : noSearchMatches;
}

/// 一页书单。
class CxstarBookPage {
  final List<CxstarBook> books;
  final int total;
  final int page;
  final int size;

  const CxstarBookPage({
    required this.books,
    required this.total,
    required this.page,
    required this.size,
  });

  /// 空页即结束，避免服务端总数未更新时继续翻页。
  bool get hasMore => books.isNotEmpty && page * size < total;

  /// 后续空页只结束分页，不代表整份结果为空。
  CxstarShelfEmptyReason? emptyReason({required String keyword}) =>
      page == 1 && books.isEmpty
          ? CxstarShelfEmptyReason.forKeyword(keyword)
          : null;

  static const CxstarBookPage empty = CxstarBookPage(
    books: [],
    total: 0,
    page: 0,
    size: 0,
  );
}
