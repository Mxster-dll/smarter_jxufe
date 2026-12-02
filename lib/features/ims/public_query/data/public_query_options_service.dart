import 'package:smarter_jxufe/features/ims/public_query/data/datasources/public_query_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_account_defaults.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';

/// Public-query selector options shared by GUI providers and non-UI clients.
///
/// This owns the mapping between GUI selectors and the remote datasource. Keep
/// selector-specific request details here so frontends only choose a query.
class PublicQueryOptionsService {
  const PublicQueryOptionsService(this.dataSource);

  final PublicQueryRemoteDataSource dataSource;

  Future<PublicQueryAccountDefaults> accountDefaults({
    required String jsessionId,
    required PublicQueryAccountProfile profile,
    required PublicQueryTerm? term,
    required int fallbackYear,
    bool resolveClass = true,
  }) => loadPublicQueryAccountDefaults(
    profile: profile,
    term: term,
    fallbackYear: fallbackYear,
    loadCampuses: () => campuses(jsessionId: jsessionId),
    loadColleges: (year) => colleges(jsessionId: jsessionId, year: year),
    loadMajors: (year, college) => majors(
      jsessionId: jsessionId,
      year: year,
      collegeCode: college,
    ),
    loadClasses: resolveClass
        ? (request) => combo(jsessionId: jsessionId, request: request)
        : null,
  );

  Future<List<PublicQueryTerm>> terms({required String jsessionId}) =>
      dataSource.fetchTerms(jsessionId: jsessionId);

  Future<List<PublicQueryOption>> campuses({required String jsessionId}) =>
      dataSource.fetchCampuses(jsessionId: jsessionId);

  Future<List<PublicQueryOption>> departments({required String jsessionId}) =>
      dataSource.fetchDepartments(jsessionId: jsessionId);

  Future<List<PublicQueryOption>> colleges({
    required String jsessionId,
    required String year,
  }) => dataSource.fetchColleges(jsessionId: jsessionId, year: year);

  Future<List<PublicQueryOption>> majors({
    required String jsessionId,
    required String year,
    required String collegeCode,
  }) => dataSource.fetchMajors(
    jsessionId: jsessionId,
    year: year,
    collegeCode: collegeCode,
  );

  Future<List<PublicQueryOption>> trainLevels({required String jsessionId}) =>
      dataSource.fetchTrainLevels(jsessionId: jsessionId);

  Future<List<PublicQueryOption>> buildings({
    required String jsessionId,
    String campusCode = '',
  }) => dataSource.fetchBuildings(
    jsessionId: jsessionId,
    campusCode: campusCode,
  );

  Future<List<PublicQueryOption>> classrooms({
    required String jsessionId,
    String campusCode = '',
    String buildingCode = '',
  }) => dataSource.fetchClassrooms(
    jsessionId: jsessionId,
    campusCode: campusCode,
    buildingCode: buildingCode,
  );

  Future<List<PublicQueryOption>> combo({
    required String jsessionId,
    required PublicQueryRequest request,
  }) => dataSource.fetchComboBox(
    jsessionId: jsessionId,
    className: request.kind.comboClassName,
    params: request.comboParams(),
    referer: 'https://jwxt.jxufe.edu.cn${request.kind.pagePath}',
  );
}
