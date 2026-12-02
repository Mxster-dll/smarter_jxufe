import 'package:smarter_jxufe/features/ims/public_query/data/datasources/public_query_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_options_service.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_timetable.dart';

/// 公共查询报告（原始 GBK 已解码，一表一对象）。
class PublicQueryResult {
  final String html;
  final List<PublicTimetable> timetables;

  const PublicQueryResult({required this.html, required this.timetables});

  bool get isEmpty => isEmptyReport(html) || timetables.isEmpty;

  /// 没解析出表格不等于没有排课。仅可信报表或明确的空结果可以用来算空闲。
  bool get canInferClassroomAvailability {
    final noRecords = isEmptyReport(html);
    return timetables.isEmpty
        ? noRecords
        : !noRecords && timetables.every((table) => table.owner.trim().isNotEmpty);
  }

  static const classroomAvailabilityUnknown =
      '未取得可识别的教室课表，不能确认空闲时段。';

  @override
  String toString() => 'PublicQueryResult(${timetables.length} 个对象)';
}

/// 与前端无关的公共查询报告入口。
class PublicQueryService {
  final PublicQueryRemoteDataSource dataSource;

  const PublicQueryService(this.dataSource);

  PublicQueryOptionsService get options =>
      PublicQueryOptionsService(dataSource);

  Future<PublicQueryResult> report({
    required String jsessionId,
    required PublicQueryRequest request,
  }) async {
    final effective = request.pkts.isNotEmpty
        ? request
        : request.copyWith(pkts: await dataSource.fetchPkts(
            jsessionId: jsessionId,
            term: request.term,
            referer: 'https://jwxt.jxufe.edu.cn${request.kind.pagePath}',
          ));
    final html = await dataSource.queryReport(
      jsessionId: jsessionId,
      request: effective,
    );
    return PublicQueryResult(
      html: html,
      timetables: parsePublicTimetableReport(
        html,
        ownerPrefixes: [request.kind.ownerLabel],
      ),
    );
  }
}
