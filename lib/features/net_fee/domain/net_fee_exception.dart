import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// 网费业务操作失败；message 可供 GUI 与 CLI 的用户提示使用。
class NetFeeApiException extends AppException {
  const NetFeeApiException(super.message);
}
