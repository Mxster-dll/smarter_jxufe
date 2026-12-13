/// 原生请假申请领域模型。
library;

import 'package:smarter_jxufe/core/errors/app_exception.dart';

class LeaveApiException extends AppException {
  const LeaveApiException(super.message);
}

enum LeaveApplicationType {
  personal('事假'),
  sick('病假'),
  classLeave('课假'),
  epidemicArea('疫情地区');

  const LeaveApplicationType(this.label);

  final String label;
}

class LeaveUploadPolicy {
  const LeaveUploadPolicy({
    required this.accessKey,
    required this.extensions,
    required this.maxBytes,
    required this.maxFiles,
  });

  final String accessKey;
  final List<String> extensions;
  final int maxBytes;
  final int maxFiles;
}

class LeaveMaterial {
  const LeaveMaterial({
    required this.fileName,
    required this.filePath,
    required this.sizeBytes,
  });

  final String fileName;
  final String filePath;
  final int sizeBytes;
}

class LeaveActor {
  const LeaveActor({
    required this.username,
    required this.name,
    this.group = '',
  });

  final String username;
  final String name;
  final String group;
}

/// 一次流程准备产生的上下文。
///
/// 路由、流程用户与班主任候选必须来自同一次 [prepareApplication]，提交时不从
/// UI 接受这些底层参数，避免旧缓存或用户输入把不可撤回申请送错节点。
class LeaveApplicationSession {
  const LeaveApplicationSession({
    required this.username,
    required this.name,
    required this.departmentName,
    required this.departmentCode,
    required this.sex,
    required this.className,
    required this.dormitory,
    required this.mobile,
    required this.parentPhone,
    required this.operatorUserId,
    required this.nextOutNodeId,
    required this.nextTaskNodeId,
    required this.actors,
    required this.uploadPolicy,
  });

  final String username;
  final String name;
  final String departmentName;
  final String departmentCode;
  final String sex;
  final String className;
  final String dormitory;
  final String mobile;
  final String parentPhone;
  final String operatorUserId;
  final String nextOutNodeId;
  final String nextTaskNodeId;
  final List<LeaveActor> actors;
  final LeaveUploadPolicy uploadPolicy;
}

class LeaveDraftPrefill {
  const LeaveDraftPrefill({
    this.sex = '',
    this.className = '',
    this.dormitory = '',
    this.phone = '',
    this.parentPhone = '',
  });

  final String sex;
  final String className;
  final String dormitory;
  final String phone;
  final String parentPhone;
}

class LeaveApplicationContext {
  const LeaveApplicationContext({required this.session, required this.prefill});

  final LeaveApplicationSession session;
  final LeaveDraftPrefill prefill;
}

class LeaveDraft {
  const LeaveDraft({
    required this.type,
    required this.sex,
    required this.className,
    required this.dormitory,
    required this.phone,
    required this.parentPhone,
    required this.leavesNanchang,
    required this.start,
    required this.end,
    required this.reason,
    required this.promised,
    this.classHours = '',
    this.classHoursName = '',
    this.material,
  });

  final LeaveApplicationType type;
  final String sex;
  final String className;
  final String dormitory;
  final String phone;
  final String parentPhone;
  final bool leavesNanchang;
  final DateTime start;
  final DateTime end;
  final String reason;
  final bool promised;
  final String classHours;
  final String classHoursName;
  final LeaveMaterial? material;

  int get days {
    final startDay = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(end.year, end.month, end.day);
    return endDay.difference(startDay).inDays + 1;
  }

  List<String> validate() {
    final errors = <String>[];
    if (sex.trim().isEmpty) errors.add('请选择性别');
    if (className.trim().isEmpty) errors.add('请填写班级');
    if (dormitory.trim().isEmpty) errors.add('请填写宿舍');
    if (!_phonePattern.hasMatch(phone.trim())) errors.add('请填写正确的本人手机号');
    // 官方表单可能返回“联系人+手机号 / 联系人+手机号”的组合串；至少含一枚
    // 合法手机号即可，提交时保留原串，不能为了校验丢掉第二联系人。
    if (!_phonePattern.hasMatch(parentPhone.trim())) {
      errors.add('请填写正确的家长联系电话');
    }
    if (end.isBefore(DateTime(start.year, start.month, start.day))) {
      errors.add('结束日期不能早于开始日期');
    }
    if (reason.trim().isEmpty) errors.add('请填写请假事由');
    if (reason.trim().length > 500) errors.add('请假事由不能超过 500 字');
    if (type == LeaveApplicationType.classLeave && classHours.trim().isEmpty) {
      errors.add('课假必须填写请假节次');
    }
    if (type == LeaveApplicationType.sick && material == null) {
      errors.add('病假需要上传请假材料');
    }
    if (!promised) errors.add('请阅读并勾选请假承诺');
    return errors;
  }
}

class LeaveSubmissionReceipt {
  const LeaveSubmissionReceipt({required this.message});

  final String message;
}

final RegExp _phonePattern = RegExp(r'1[3-9]\d{9}');
