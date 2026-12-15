import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/cxstar/data/datasources/cxstar_remote_datasource.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_models.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_reader.dart';
import 'package:smarter_jxufe/features/cxstar/domain/cxstar_shelf.dart';

typedef CxstarShelfPage = ({
  String categoryId,
  String keyword,
  CxstarBookPage result,
});

typedef CxstarShelfBrowse = ({
  CxstarCategoryGroup? group,
  CxstarShelfSelection? selection,
});

class CxstarShelfSelectionException extends AppException {
  const CxstarShelfSelectionException(super.message, this.details);

  final Map<String, Object?> details;
}

/// The reader's personal session defines the institution and access scope
/// for every bookshelf read. Frontends only supply the query and page.
class CxstarBookshelf {
  CxstarBookshelf(this._source, this._session);

  final CxstarRemoteDataSource _source;
  final CxstarReaderContext _session;

  Future<CxstarShelfCategories> categories() => _source.fetchShelfCategories(
    _session.token, pinst: _session.pinst,
  );

  Future<CxstarHotSearchPanel> hotSearch() async {
    try {
      return CxstarHotSearchPanel(
        await _source.fetchHotSearch(pinst: _session.pinst),
      );
    } on CxstarApiException {
      // The upstream diagnostic can include the gateway's response body.
      throw const CxstarApiException('暂时无法获取热门检索词，请稍后重试。');
    }
  }

  /// Without a requested group use the same initial selection as the GUI.
  /// Explicit group requests never fall back or select a hidden node.
  static CxstarShelfBrowse selectBrowse(
    CxstarShelfCategories categories, {
    String preferredGroupKey = cxstarDefaultShelfGroupKey,
    String? groupKey,
    String? categoryId,
  }) {
    final group = groupKey == null
        ? categories.preferredGroup(preferredGroupKey)
        : categories.groupOf(groupKey);
    if (groupKey != null && group == null) {
      throw CxstarShelfSelectionException('当前书架没有该分类体系。', {
        'availableGroups': [for (final group in categories.groups) group.key],
      });
    }
    if (categoryId == null) {
      final root = group?.firstRoot;
      return (group: group, selection: root == null ? null : (root: root, child: null));
    }
    final selection = group?.visibleSelectionOf(categoryId);
    if (selection == null) {
      throw CxstarShelfSelectionException('无法在指定分类体系中唯一核对这个可见分类。', {
        'group': groupKey,
        'categoryId': categoryId,
      });
    }
    return (group: group, selection: selection);
  }

  Future<CxstarShelfPage> books({
    String? selectedId,
    String keyword = '',
    int page = 1,
  }) async {
    final query = keyword.trim();
    final categoryId = cxstarShelfCategoryId(selectedId, keyword: query);
    if (!isCxstarResourceId(categoryId)) {
      throw const CxstarApiException('畅想之星返回了无效的书架分类标识。');
    }
    final result = await _source.fetchCategoryBooks(
      _session.token,
      categoryId: categoryId,
      pinst: _session.pinst,
      page: page,
      keyword: query,
    );
    return (categoryId: categoryId, keyword: query, result: result);
  }
}
