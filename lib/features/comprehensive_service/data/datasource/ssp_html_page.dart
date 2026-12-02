import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/network/sso_login_page.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/ssp_exception.dart';

/// Reads a signed-in SSP HTML page, without following redirects to login.
/// The repository still owns session refresh and retry.
Future<String> fetchSspHtmlPage(
  Dio dio,
  String path, {
  required String sessionId,
  Map<String, dynamic>? queryParameters,
  String referer = 'http://ssp.jxufe.edu.cn/admin/common/main.html',
  ResponseType? responseType,
}) async {
  final response = await dio.get(
    path,
    queryParameters: queryParameters,
    options: Options(
      headers: {'Cookie': 'JSESSIONID=$sessionId', 'Referer': referer},
      followRedirects: false,
      responseType: responseType,
    ),
  );

  final status = response.statusCode ?? 0;
  if (status >= 300 && status < 400) {
    throw SspSessionExpiredException();
  }
  if (status != 200) {
    throw SspApiException('请求失败: $status');
  }

  final body = response.data?.toString() ?? '';
  if (ssoLoginPage(body)) {
    throw SspSessionExpiredException();
  }
  return body;
}
