import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// 选修要求分区的稳定状态；不可用时不影响其他分区。
enum GraduationRequirementsStatus {
  available('available'),
  empty('empty'),
  fetchFailed('fetch_failed', '请检查教务会话是否有效，或稍后重试。'),
  cacheMiss('cache_miss', '本账号没有毕业学分要求快照，请联网读取。'),
  cacheUnreadable('cache_unreadable', '本账号的毕业学分要求快照无法读取，请联网重新获取。');

  const GraduationRequirementsStatus(this.code, [this.failureMessage]);

  final String code;
  final String? failureMessage;

  GraduationRequirementsNotice? get notice {
    if (this == available) return null;
    if (this == empty) {
      return const GraduationRequirementsNotice(
        isError: false,
        title: null,
        message: '教务未返回毕业学分要求数据，可稍后重试。',
      );
    }
    return GraduationRequirementsNotice(
      isError: true,
      title: this == fetchFailed
          ? '教务「毕业学分要求」表读取失败'
          : '本地「毕业学分要求」不可用',
      message: failureMessage!,
    );
  }
}

/// User-facing explanation for the independently loaded elective requirements section.
class GraduationRequirementsNotice {
  const GraduationRequirementsNotice({
    required this.isError,
    required this.title,
    required this.message,
  });

  final bool isError;
  final String? title;
  final String message;

  Map<String, Object?> toJson() => {
    'severity': isError ? 'error' : 'informational',
    'title': title,
    'message': message,
  };
}

class GraduationRequirementsReadException extends AppException {
  const GraduationRequirementsReadException.fetchFailed()
    : status = GraduationRequirementsStatus.fetchFailed,
      super('教务「毕业学分要求」表读取失败');

  const GraduationRequirementsReadException.cacheMiss()
    : status = GraduationRequirementsStatus.cacheMiss,
      super('本账号没有毕业学分要求快照');

  const GraduationRequirementsReadException.cacheUnreadable()
    : status = GraduationRequirementsStatus.cacheUnreadable,
      super('本账号的毕业学分要求快照无法读取');

  final GraduationRequirementsStatus status;
}

/// 毕业学分要求条目。
class GraduationRequirement {
  /// 序号
  final int index;

  /// 项目名称，如 "2024公共外语选修课"
  final String item;

  /// 学分
  final double credit;

  /// 是否为合计行
  final bool isTotal;

  const GraduationRequirement({
    required this.index,
    required this.item,
    required this.credit,
    this.isTotal = false,
  });

  Map<String, Object> toJson() => {
    'index': index,
    'item': item,
    'credit': credit,
    'isTotal': isTotal,
  };

  static GraduationRequirement fromJson(Object? json) {
    if (json case {
      'index': int index,
      'item': String item,
      'credit': num credit,
      'isTotal': bool isTotal,
    } when item.trim().isNotEmpty && credit.isFinite && credit >= 0) {
      return GraduationRequirement(
        index: index, item: item, credit: credit.toDouble(), isTotal: isTotal,
      );
    }
    throw const FormatException('无效的毕业学分要求条目');
  }
}
