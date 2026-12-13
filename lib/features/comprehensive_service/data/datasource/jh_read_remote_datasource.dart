import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart' show SspSessionExpiredException;
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_html_page.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/jh_read_record.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';

/// 蛟湖阅读详单远程数据源（SSP 学工平台）。
///
/// 数据页：/admin/tzz/puVolunteer/read_list.html（服务端渲染表格）。
/// 页面按当前登录学生姓名过滤后返回该生的一条（或多条）考核记录。
/// 表格列（tbody tr 的 td 顺序）：
///   0 复选框 | 1 序号 | 2 学号 | 3 姓名 | 4 学院 | 5 班级 |
///   6 加分项名称 | 7 是否完成入馆学习 | 8 借阅数量是否合格 |
///   9 学分 | 10 操作（查看 read_detail.html?id=）
class JhReadRemoteDataSource {
  final Dio _dio;

  JhReadRemoteDataSource(this._dio);

  /// 获取指定学生的蛟湖阅读考核记录。
  ///
  /// [sessionId] 为综合管理平台（SSP）JSESSIONID；
  /// [studentName] 用于按姓名过滤（服务端不支持按当前用户自动过滤）。
  /// 会话失效抛 [SspSessionExpiredException]，由上层刷新会话后重试。
  Future<List<JhReadRecord>> fetchReadRecords({
    required String sessionId,
    required String studentName,
  }) async {
    final body = await fetchSspHtmlPage(
      _dio,
      '/admin/tzz/puVolunteer/read_list.html',
      sessionId: sessionId,
      queryParameters: {
        'pageInit': 'yes',
        'pageNumber': '1',
        'pageSize': '20',
        'search_like_studentInfo.name': studentName,
      },
    );

    return _parseHtml(body);
  }

  List<JhReadRecord> _parseHtml(String html) {
    const invalidList = SspApiException('未能识别蛟湖阅读考核列表，请稍后重试。');
    final document = html_parser.parse(html);
    final tables = document.querySelectorAll('table#listTable');
    if (tables.length != 1) throw invalidList;
    final bodies = tables.single.children.where(
      (child) => child.localName == 'tbody',
    );
    if (bodies.length != 1) throw invalidList;
    final tbody = bodies.single;
    if (tbody.querySelector('table') != null) throw invalidList;

    final rows = tbody.children;
    final List<JhReadRecord> records = [];

    for (final row in rows) {
      final cells = row.children;
      if (row.localName != 'tr' || cells.any((cell) =>
          cell.localName != 'td' || (cell.attributes['rowspan'] ?? '1') != '1')) {
        throw invalidList;
      }
      if (rows.length == 1 && cells.length == 1 &&
          cells.single.attributes['colspan'] == '11' &&
          const {'暂无记录', '暂无数据'}.contains(cells.single.text.trim())) {
        return records;
      }
      if (cells.length != 11 ||
          cells.any((cell) => (cell.attributes['colspan'] ?? '1') != '1')) {
        throw invalidList;
      }
      final studentId = cells[2].text.trim();
      if (studentId.isEmpty) throw invalidList;

      try {
        // 详情 id：操作列 onclick="showDetail(<id>)"，与复选框 value 一致。
        String detailId = '';
        final opHtml = cells[10].outerHtml;
        final showMatch = RegExp(r"showDetail\((\d+)\)").firstMatch(opHtml);
        if (showMatch != null) {
          detailId = showMatch.group(1) ?? '';
        } else {
          final cb = cells[0].querySelector('input[type="checkbox"]');
          if (cb != null) {
            final v = cb.attributes['value'] ?? '';
            if (v.isNotEmpty && RegExp(r'^\d+$').hasMatch(v)) detailId = v;
          }
        }

        records.add(
          JhReadRecord(
            index: cells[1].text.trim(),
            studentId: studentId,
            name: cells[3].text.trim(),
            college: cells[4].text.trim(),
            className: cells[5].text.trim(),
            bonusName: cells[6].text.trim(),
            entryLearning: cells[7].text.trim(),
            borrowQualified: cells[8].text.trim(),
            credit: cells[9].text.trim(),
            detailId: detailId,
          ),
        );
      } catch (_) {
        throw invalidList;
      }
    }

    return records;
  }
}
