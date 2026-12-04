import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';

/// Map remote failures without exposing signed URLs, headers or response bodies.
Future<T> requestChaoxingData<T>(
  Future<T> Function() read, {
  required String subject,
}) async {
  try {
    return await read();
  } on ChaoxingSessionExpiredException {
    throw CliException(CliErrorCode.auth, '学习通会话已失效，请重新登录。');
  } on ChaoxingCasSessionException catch (error) {
    throw classifyCliError(error);
  } on ChaoxingChallengedException catch (error) {
    throw classifyCliError(error);
  } on ChaoxingPageException {
    throw CliException(CliErrorCode.unavailable, '学习通没有返回可用的$subject数据。');
  } on ChaoxingSessionException {
    throw CliException(CliErrorCode.network, '无法建立学习通会话或读取$subject数据。');
  } on DioException {
    throw CliException(CliErrorCode.network, '学习通$subject请求失败。');
  }
}
