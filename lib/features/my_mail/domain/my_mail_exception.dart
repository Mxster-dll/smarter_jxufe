import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// 未配置平台标识（GUID）时的固定文案。
const String kMyMailNeedGuid = '未配置微信平台标识（GUID），无法读取邮箱账号';

/// 邮箱用例的稳定错误契约，供 GUI 与 CLI 分别映射为各自的呈现。
class MyMailApiException extends AppException {
  const MyMailApiException(super.message);
}

class MyMailGuidRequiredException extends MyMailApiException {
  const MyMailGuidRequiredException() : super(kMyMailNeedGuid);
}

class MyMailAccountMismatchException extends MyMailApiException {
  const MyMailAccountMismatchException()
    : super('平台标识返回的学生邮箱与当前账号不一致，未显示账号或初始密码。');
}
