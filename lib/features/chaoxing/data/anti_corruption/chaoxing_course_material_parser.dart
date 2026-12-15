/// 学习通 · 课程页「**资料**」解析（2026-10-17 立）。
///
/// ## 数据来源（实测）
/// 课程页壳里登记的 10 个 tab 之一：
/// ```
/// GET https://mooc2-ans.chaoxing.com/mooc2-ans/coursedata/stu-datalist
///     ?courseid=…&clazzid=…&cpi=…&ut=s
/// → 200 · 95.8 KB（服务端渲染的表格）
/// ```
///
/// 实测 DOM（2026-10-17，只抄结构不抄内容）：
/// ```html
/// <ul class="dataHead_th">
///   <li class="dataHead_file_stu"></li>      <!-- 类型图标列 -->
///   <li class="dataHead_name">名称</li>
///   <li class="dataHead_size_stu">大小</li>
///   <li class="dataHead_creater_stu">上传者</li>
///   <li class="dataHead_time_stu">时间<span class="sort_up"></span></li>
/// </ul>
/// <div class="dataBody">
///   <ul class="dataBody_td">
///     <li class="dataBody_disabled"><input type="checkbox"></li>
///     <li class="dataBody_file"><img src="…图标…"></li>
///     <li class="dataBody_name_stu"><dl class="dataBody_text"><dt>
///       <div class="dataBody_ellipsis"><a class="rename_title cdoneLine">文件名</a></div>
///     </dt></dl></li>
///     <li class="dataBody_size_stu">…</li>
///     <li class="dataBody_creater_stu">…</li>
///     <li class="dataBody_time_stu">…</li>
///   </ul>
/// </div>
/// ```
///
/// ⚠ **只读**：页面里还有 `popMove_name` / `popMoveDele`（移动 / 删除）那套按钮 ——
/// 本模块**永不调用**它们（连它们对应的接口都不碰）。
///
/// ⚠ 模型（[ChaoxingCourseMaterial] / [ChaoxingMaterialRow]）**与解析器同文件**：它们是这次
/// 解析的纯输出 DTO，没有行为、也不落 Hive（资料清单每次都按需取，见模块 README）。
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// 资料清单里的一行。
class ChaoxingMaterialRow {
  const ChaoxingMaterialRow({
    this.name = '',
    this.size = '',
    this.creator = '',
    this.time = '',
    this.iconUrl = '',
    this.dataId = '',
    this.type = '',
    this.downloadAllowed = false,
  });

  /// 文件名（`a.rename_title`）。
  final String name;

  /// 大小（`li.dataBody_size_stu`）。
  final String size;

  /// 上传者（`li.dataBody_creater_stu`）。
  final String creator;

  /// 时间（`li.dataBody_time_stu`）。
  final String time;

  /// 文件类型图标（`li.dataBody_file img[src]`，只留档，界面按扩展名自己给图标）。
  final String iconUrl;

  /// 资料行的站方数据ID（下载和目录打开使用）。
  final String dataId;

  /// 站方资料类型；`afolder`为资料夹。
  final String type;

  /// 资料行`isdown=1`时站方允许下载。
  final bool downloadAllowed;

  bool get isFolder => type == 'afolder';
  bool get canOpenFolder => isFolder && dataId.isNotEmpty;
  bool get canDownload => !isFolder && downloadAllowed && dataId.isNotEmpty;

  String get displaySubtitle => [
    if (size.isNotEmpty && size != '-') size,
    if (creator.isNotEmpty) creator,
    if (time.isNotEmpty) time,
    if (isFolder && !canOpenFolder) '无法打开资料夹',
    if (!isFolder && !canDownload) '不可下载',
  ].join(' · ');

  bool get hasData => name.isNotEmpty;

  /// 扩展名（小写，不含点）；认不出为空串。
  String get extension {
    final i = name.lastIndexOf('.');
    if (i < 0 || i == name.length - 1) return '';
    return name.substring(i + 1).toLowerCase();
  }
}

/// 一门课的**资料清单**（`stu-datalist` 的解析结果）。
class ChaoxingCourseMaterial {
  const ChaoxingCourseMaterial({
    this.courseId = '',
    this.rows = const [],
    this.folderName = '',
    this.enc = '',
    this.timeToken = '0',
    this.microTopicId = '0',
    this.parentIds = const [],
    this.pageUrl = '',
  });

  final String courseId;

  /// 资料行（页面顺序）。
  final List<ChaoxingMaterialRow> rows;

  /// 当前目录名（页面上有面包屑时才认得出；认不出空串）。
  final String folderName;

  final String enc;
  final String timeToken;
  final String microTopicId;
  final List<String> parentIds;
  final String pageUrl;

  int get count => rows.length;

  bool get isEmpty => rows.isEmpty;

  String? get emptyMessage => isEmpty ? '这个资料夹里没有可解析的条目。' : null;
  String get displayTitle => folderName.isEmpty ? '课程资料' : folderName;
  static const accessNotice = '仅提供站方标记允许下载的文件；资料夹可进入查看。不会移动或删除课程资料。';

  /// 按扩展名粗分：文档 / 视频 / 图片 / 其它（界面分组用）。
  int get documentCount => rows.where((r) => _docExts.contains(r.extension)).length;
  int get mediaCount => rows.where((r) => _mediaExts.contains(r.extension)).length;

  static const Set<String> _docExts = {
    'pdf', 'doc', 'docx', 'ppt', 'pptx', 'xls', 'xlsx', 'txt', 'md', 'zip', 'rar', '7z',
  };
  static const Set<String> _mediaExts = {
    'mp4', 'avi', 'mov', 'mkv', 'flv', 'mp3', 'wav', 'png', 'jpg', 'jpeg', 'gif', 'webp',
  };
}

/// 解析「资料」页 HTML。
///
/// 兼容旧版列表和个别坏行；报空前必须认出资料表头和列表容器，且没有无法解析的行。
ChaoxingCourseMaterial parseChaoxingCourseMaterial(
  String html, {
  String courseId = '',
  String pageUrl = '',
}) {
  final doc = html_parser.parse(html);

  final rows = <ChaoxingMaterialRow>[];
  // ⚠ 只遍历**行容器** `ul.dataBody_td`：把 `li.dataBody_name_stu` 也放进同一个逗号选择器，
  // 会让每行被算两遍（父匹配一次、子匹配一次）—— 守卫抓到过（2 行变 4 行）。
  // 老版页面没有 `ul` 时才退回按 `li` 遍历。
  var rowNodes = doc.querySelectorAll('ul.dataBody_td');
  if (rowNodes.isEmpty) rowNodes = doc.querySelectorAll('li.dataBody_name_stu');
  for (final row in rowNodes) {
    final scope = row.localName == 'ul' ? row : (row.parent ?? row);
    final name = _text(
      scope.querySelector('a.rename_title, .dataBody_name_stu a, .dataBody_ellipsis a'),
    );
    if (name.isEmpty) continue;
    rows.add(
      ChaoxingMaterialRow(
        name: name,
        size: _text(scope.querySelector('.dataBody_size_stu')),
        creator: _text(scope.querySelector('.dataBody_creater_stu')),
        time: _text(scope.querySelector('.dataBody_time_stu')),
        iconUrl: scope.querySelector('.dataBody_file img')?.attributes['src']?.trim() ?? '',
        dataId: scope.attributes['id']?.trim() ?? '',
        type: scope.attributes['type']?.trim() ?? '',
        downloadAllowed: scope.attributes['isdown'] == '1',
      ),
    );
  }

  if (rows.isEmpty && (rowNodes.isNotEmpty ||
      doc.querySelector('.dataHead_th .dataHead_name') == null ||
      doc.querySelector('.dataBody') == null)) {
    throw const FormatException('学习通没有返回可识别的资料清单');
  }

  final crumb = _text(doc.querySelector('.crumbs, .breadcrumb, #folderName'));
  String hidden(String id, [String fallback = '']) =>
      doc.querySelector('#$id')?.attributes['value']?.trim() ?? fallback;
  final parentIds = hidden('parent').split(',').map((v) => v.trim())
      .where((v) => v.isNotEmpty).toList();
  return ChaoxingCourseMaterial(
    courseId: courseId,
    rows: rows,
    folderName: crumb,
    enc: hidden('enc'),
    timeToken: hidden('t', '0'),
    microTopicId: hidden('microTopicId', '0'),
    parentIds: parentIds,
    pageUrl: pageUrl,
  );
}

String _text(Node? node) {
  if (node == null) return '';
  final raw = node.text ?? '';
  return raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
