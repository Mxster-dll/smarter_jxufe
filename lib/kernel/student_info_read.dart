import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';

enum StudentInfoReadStatus { loaded, cacheMiss, accountMismatch, failed }

class StudentInfoReadResult {
  const StudentInfoReadResult._({
    required this.status,
    this.info,
    this.source,
    this.failureMessage,
  });

  const StudentInfoReadResult.loaded(StudentInfo info, String source)
    : this._(status: StudentInfoReadStatus.loaded, info: info, source: source);

  const StudentInfoReadResult.cacheMiss()
    : this._(status: StudentInfoReadStatus.cacheMiss);

  const StudentInfoReadResult.accountMismatch()
    : this._(status: StudentInfoReadStatus.accountMismatch);

  const StudentInfoReadResult.failed(String message)
    : this._(status: StudentInfoReadStatus.failed, failureMessage: message);

  final StudentInfoReadStatus status;
  final StudentInfo? info;
  final String? source;
  final String? failureMessage;
}

typedef StudentProfileSourceData = ({
  Map<String, String> basicInfo,
  Map<String, String> myFields,
});
