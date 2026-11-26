import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/core/network/jw_page_decoding.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';

class TeachingPlanException extends AppException {
  const TeachingPlanException(super.message);
}

/// S20109 的「检索」向报表 iframe 发起只读表单查询，与理论课程 2508 无关。
class TeachingPlanRepository {
  const TeachingPlanRepository(this._session);

  final ImsSession _session;

  Future<TeachingPlanReport> fetch(
    TeachingPlanQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (!query.theory && !query.practice) {
      throw const TeachingPlanException('请至少选择理论课程或实践环节。');
    }
    const menuCode = 'S20109';
    try {
      final sessionId = await _session.ensureReady();
      final response = await _session.dio.post<String>(
        '/jxjh/szjxjh.ckjxjh_data.jsp',
        data: {
          'menucode': menuCode,
          'zfx': '1', // 主修。
          'fb': 'xffb',
          'dygs': '1',
          'rad_a4': '1',
          if (query.theory) 'chk_kc': '1',
          if (query.practice) 'chk_hj': '1',
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Cookie': 'JSESSIONID=$sessionId',
            'Referer': Uri.parse(_session.dio.options.baseUrl)
                .resolve('/jxjh/szjxjh.ckjxjh_stu.jsp?menucode=$menuCode')
                .toString(),
          },
          responseDecoder: _decodeReport,
        ),
      );
      if (response.statusCode != 200) {
        throw const TeachingPlanException('教务未返回教学计划，请稍后重试。');
      }
      return parseTeachingPlanReport(response.data ?? '');
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (isJwSessionExpiredError(error)) {
        throw const JwSessionExpiredException();
      }
      throw const TeachingPlanException('未能连接教务获取教学计划，请重试。');
    }
  }
}

final _decodeDeclared = gbkAwareResponseDecoder();

String _decodeReport(
  List<int> bytes,
  RequestOptions options,
  ResponseBody response,
) {
  try {
    return _decodeDeclared(bytes, options, response) as String;
  } on FormatException {
    return decodeJwPage(bytes);
  }
}

/// 只读取报表单元格，不执行服务端脚本，也不把页面 HTML 交给 UI。
TeachingPlanReport parseTeachingPlanReport(String body) {
  if (jwSessionExpired(body)) throw const JwSessionExpiredException();
  final document = html.parse(body);
  for (final table in document.querySelectorAll('table')) {
    final rows = table.querySelectorAll('tr').where((row) {
      return row.parent == table || row.parent?.parent == table;
    }).toList();
    final heading = rows.take(2).map((row) => _tableText(row)).join();
    if (!heading.contains('学分') || !heading.contains('学时')) continue;
    return _parseGrid(rows);
  }

  if (RegExp(r'暂无(?:教学计划|数据)|没有(?:教学计划|符合条件的记录)|无符合条件的记录')
      .hasMatch(document.body?.text ?? '')) {
    return TeachingPlanReport(rows: 0, columns: 0, cells: const []);
  }
  throw const TeachingPlanException('教务未返回可识别的教学计划表。');
}

String _tableText(Element element) {
  final buffer = StringBuffer();
  void visit(Node node) {
    if (node is Text) {
      buffer.write(node.text);
    } else if (node is Element) {
      if (node.localName == 'script' || node.localName == 'style') return;
      if (node.localName == 'br') buffer.write(' ');
      for (final child in node.nodes) {
        visit(child);
      }
    }
  }

  visit(element);
  return buffer.toString().replaceAll(RegExp(r'[\s\u00a0]+'), ' ').trim();
}

TeachingPlanReport _parseGrid(List<Element> rows) {
  // 下标保存为该列已占用到哪一行（不含该行）。
  final occupiedUntil = <int, int>{};
  final cells = <TeachingPlanCell>[];
  var columns = 0;
  var headerRows = 1;

  for (var row = 0; row < rows.length; row++) {
    var column = 0;
    for (final cell in rows[row].children) {
      if (cell.localName != 'td' && cell.localName != 'th') continue;
      final rowSpan = (int.tryParse(cell.attributes['rowspan'] ?? '') ?? 1)
          .clamp(1, rows.length - row);
      final columnSpan = (int.tryParse(cell.attributes['colspan'] ?? '') ?? 1)
          .clamp(1, 64);
      if (row == 0 && rowSpan > headerRows) headerRows = rowSpan;
      while (Iterable<int>.generate(columnSpan, (i) => column + i)
          .any((i) => (occupiedUntil[i] ?? 0) > row)) {
        column++;
      }
      cells.add(TeachingPlanCell(
        row: row,
        column: column,
        rowSpan: rowSpan,
        columnSpan: columnSpan,
        text: _tableText(cell),
        isHeader: row < headerRows || cell.localName == 'th',
      ));
      for (var offset = 0; offset < columnSpan; offset++) {
        occupiedUntil[column + offset] = row + rowSpan;
      }
      column += columnSpan;
    }
    if (columns < column) columns = column;
  }
  return TeachingPlanReport(rows: rows.length, columns: columns, cells: cells);
}
