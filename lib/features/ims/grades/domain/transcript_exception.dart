import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// 本科生成绩单领域操作失败，供 GUI 与 CLI 共用。
class TranscriptApiException extends AppException {
  const TranscriptApiException(super.message);
}

/// 投递请求可能已被受理，但没有可信回执；不可据此重发。
class TranscriptDeliveryOutcomeUnknownException extends TranscriptApiException {
  const TranscriptDeliveryOutcomeUnknownException()
    : super('成绩单可能已提交投递，但未收到明确回执。请先查收目标邮箱，不要直接重试。');
}
