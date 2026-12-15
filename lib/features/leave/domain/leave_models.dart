/// 「学生请假」域模型（智慧江财小程序 · 金智流程应用）。
///
/// 数据源为 wxcourse.jxufe.edu.cn 平台 interface 接口，鉴权 = 平台 GUID +
/// bn 三参数签名（与校历/网费同款，见 wxcal_remote_datasource.bnSignedBody）。
///
/// 2026-10-15 已用一次真实申请闭环校准列表、详情与审批协议。本文件只放
/// 读取模型；原生发起的流程会话与草稿模型见 `leave_application.dart`。
library;

import 'dart:typed_data';

const leaveListPageSize = 10;
const leaveListEmptyMessage = '暂无请假记录';

/// A single verified page of the caller's workflow history.
class LeaveListPage {
  LeaveListPage({required this.page, required this.pageSize,
    required this.totalCount, required List<LeaveListRecord> records})
    : records = List.unmodifiable(records);

  final int page;
  final int pageSize;
  final int totalCount;
  final List<LeaveListRecord> records;

  int get totalPages => totalCount == 0 ? 0 : 1 + (totalCount - 1) ~/ pageSize;
  bool get hasNext => page < totalPages;
}

/// 请假列表行（getCurrentActHandProcessFlow · 我参与的流程）。
class LeaveListRecord {
  const LeaveListRecord({
    required this.instanceId,
    required this.statusFlag,
    required this.defDescription,
    required this.sequenceName,
    required this.formTitle,
    required this.curTaskName,
    required this.startedByName,
    required this.startedByDept,
    required this.startedByGroup,
    this.startedAt,
    this.endedAt,
  });

  /// 实例 id（详情/审批查询参数）。
  final String instanceId;

  /// 0 = 流转中；100 = 已结束。
  final int statusFlag;

  /// 流程定义描述，如「学生请假申请流程」。
  final String defDescription;

  /// 当前（或最后完成）节点名，如「班主任审核」。
  final String sequenceName;

  /// 标题 = form_keys 去掉「姓名-」前缀后的内容（请假事由）。
  final String formTitle;

  /// 节点状态描述（cur_task_name：进行中含节点名，已结束为「流程已结束」）。
  final String curTaskName;

  /// 发起人姓名。
  final String startedByName;

  /// 发起人部门（学院）。
  final String startedByDept;

  /// 发起人分组（本科生等）。
  final String startedByGroup;

  final DateTime? startedAt;
  final DateTime? endedAt;

  bool get inProgress => statusFlag == 0;

  /// Shared text for the GUI record card and the CLI list.
  String get displayTitle => formTitle.isEmpty ? defDescription : formTitle;
  String get displayStatus => inProgress ? '审批中' : '已结束';
  String get displaySubtitle => [
    if (startedAt case final time?) _listTimeText(time),
    if (sequenceName.isNotEmpty) '当前：$sequenceName',
  ].join(' · ');

  static String _listTimeText(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  factory LeaveListRecord.fromJson(Map<String, dynamic> json) {
    return LeaveListRecord(
      instanceId: '${json['instance_id'] ?? json['id'] ?? ''}',
      statusFlag: _toInt(json['status_flag']) ?? 100,
      defDescription: json['def_description']?.toString() ?? '',
      sequenceName: json['sequence_name']?.toString() ?? '',
      formTitle: _stripNamePrefix(
        json['form_keys']?.toString() ?? '',
        json['startor_realname']?.toString() ?? '',
      ),
      curTaskName: json['cur_task_name']?.toString() ?? '',
      startedByName: json['startor_realname']?.toString() ?? '',
      startedByDept: json['startor_dept_name']?.toString() ?? '',
      startedByGroup: json['startor_group_name']?.toString() ?? '',
      startedAt: _fromMs(json['start_time']),
      endedAt: _fromMs(json['end_time']),
    );
  }
}

/// 请假单详情（getApplicationForLeaveInfo 单条）。
class LeaveDetailInfo {
  const LeaveDetailInfo({
    required this.instanceId,
    required this.statusName,
    required this.leaveType,
    required this.reason,
    required this.leaveStart,
    required this.leaveEnd,
    required this.leaveDays,
    required this.appliedByName,
    required this.appliedByUsername,
    required this.deptName,
    required this.className,
    required this.buildingDormitory,
    required this.leaveNanchang,
    required this.classHours,
    required this.myPhone,
    required this.parentPhone,
    required this.leaveFile,
    required this.applyDate,
    required this.sex,
    this.id,
  });

  final String instanceId;
  final String? id;

  /// 审批状态（同意 / 待审核…）。
  final String statusName;

  /// 请假类型（事假 / 病假 / 课假）。
  final String leaveType;

  /// 请假事由。
  final String reason;

  /// 起止日期 yyyy-MM-dd。
  final String leaveStart;
  final String leaveEnd;
  final String leaveDays;

  final String appliedByName;
  final String appliedByUsername;
  final String deptName;
  final String className;
  final String buildingDormitory;

  /// 是否离昌（是 / 否）。
  final String leaveNanchang;

  /// 课假节次（课假时如「1,2,3」）。
  final String classHours;

  final String myPhone;
  final String parentPhone;
  final String leaveFile;

  /// Whether the form reports an uploaded supporting document.
  bool get hasMaterial => leaveFile.trim().isNotEmpty;

  /// 创建时间（如 2026年05月19日）。
  final String applyDate;

  final String sex;

  /// 审批结论是否为「同意」。
  ///
  /// ⚠ 官方口径是**整串相等**（`formId=199` 的脚本写的是
  /// `leave_status_name == '同意'`），不是 `contains`：`不同意` 里含「同意」二字，
  /// 用包含判定会把**被驳回**的申请也算成已批准（本仓被守卫当场抓过一次）。
  bool get isApproved => statusName.trim() == '同意';

  String get displayStatus => statusName.isEmpty ? '办理中' : statusName;

  /// 校方是否已经出具电子签章证明 = 审批通过。
  ///
  /// 口径照抄官方查看表单 `formId=199` 的自定义脚本：只有
  /// `leave_status_name == '同意'` 时才显示「查看请假证明」控件。审批未通过 /
  /// 仍在流转时不显示入口，而不是显示一个必然取不到的按钮。
  bool get hasOfficialProof => isApproved;

  factory LeaveDetailInfo.fromJson(Map<String, dynamic> json) {
    return LeaveDetailInfo(
      instanceId: '${json['instanceId'] ?? ''}',
      id: json['id']?.toString(),
      statusName: json['leave_status_name']?.toString() ?? '',
      leaveType: json['leave_type']?.toString() ?? '',
      reason: json['leave_reason']?.toString() ?? '',
      leaveStart: json['leave_start']?.toString() ?? '',
      leaveEnd: json['leave_end']?.toString() ?? '',
      leaveDays: json['leave_days']?.toString() ?? '',
      appliedByName: json['apply_cnname']?.toString() ?? '',
      appliedByUsername: json['apply_username']?.toString() ?? '',
      deptName: json['apply_dept_name']?.toString() ?? '',
      className: json['class_name']?.toString() ?? '',
      buildingDormitory: json['building_dormitory']?.toString() ?? '',
      leaveNanchang: json['leave_nanchang']?.toString() ?? '',
      classHours: json['class_hours']?.toString() ?? '',
      myPhone: json['my_phone']?.toString() ?? '',
      parentPhone: json['parent_phone']?.toString() ?? '',
      leaveFile: json['leave_file']?.toString() ?? '',
      applyDate: json['create_date']?.toString() ?? '',
      sex: json['sex']?.toString() ?? '',
    );
  }
}

/// 审批节点（getHiProcessCommentsFlow 历史）。
class LeaveApprovalStep {
  const LeaveApprovalStep({
    required this.actName,
    required this.sequenceName,
    required this.comment,
    required this.assignName,
    required this.assignDept,
    required this.operTime,
  });

  /// 节点名（学生申请请假 / 班主任审核 / 学院分团委审核 / 学院党委副书记审核）。
  final String actName;

  /// 流转名称（交班主任审核…）。
  final String sequenceName;

  /// 审批意见。
  final String comment;

  /// 处理人姓名。
  final String assignName;

  final String assignDept;
  final DateTime? operTime;

  String get displayActName => actName.isEmpty ? '审批节点' : actName;

  factory LeaveApprovalStep.fromJson(Map<String, dynamic> json) {
    return LeaveApprovalStep(
      actName: json['act_name']?.toString() ?? '',
      sequenceName: json['sequence_name']?.toString() ?? '',
      comment: json['comment']?.toString() ?? '',
      assignName: json['assign_cnname']?.toString() ?? '',
      assignDept: json['assign_dept_name']?.toString() ?? '',
      operTime: _fromMs(json['oper_time']),
    );
  }
}

/// 校方「学生请假证明」PDF（电子签章原件）。
///
/// [bytes] 是校方 `signPdf/studentLeaveCertificate/...` 直接返回的 PDF 字节，
/// **不是** App 自己排版的图片：查看、分享、导出三处共用这一份原件。
class LeaveOfficialProof {
  const LeaveOfficialProof({
    required this.bytes,
    required this.fileName,
    required this.sourceUrl,
  });

  final List<int> bytes;

  /// 官方文件名（`{姓名}{申请日期}申请的学生请假证明.pdf`）。
  final String fileName;

  /// 官方下载地址（供「复制下载地址」用）。
  final String sourceUrl;
}

/// PDF 是校方原件，PNG 是从同一份原件渲染的图片。
enum LeaveProofFormat {
  pdf('application/pdf'),
  png('image/png');

  const LeaveProofFormat(this.mimeType);

  final String mimeType;
}

typedef LeaveProofExport = ({Uint8List bytes, String fileName, String mimeType});

enum LeaveApprovalStatus { available, empty, unavailable }

enum LeaveApprovalTransitionKind {
  next('下一步'),
  ended('流程已结束');

  const LeaveApprovalTransitionKind(this.title);
  final String title;
}

typedef LeaveApprovalTransition = ({
  LeaveApprovalTransitionKind kind,
  String operation,
});

/// 已读取的审批记录与最后一个操作所显示的流程去向。
class LeaveApprovalTimeline {
  LeaveApprovalTimeline.loaded(List<LeaveApprovalStep> records)
    : records = List.unmodifiable(records),
      status = records.isEmpty
          ? LeaveApprovalStatus.empty
          : LeaveApprovalStatus.available;

  const LeaveApprovalTimeline.unavailable()
    : records = const [], status = LeaveApprovalStatus.unavailable;

  final List<LeaveApprovalStep> records;
  final LeaveApprovalStatus status;

  String? get emptyText => switch (status) {
    LeaveApprovalStatus.available => null,
    LeaveApprovalStatus.empty => '暂未返回审批记录',
    LeaveApprovalStatus.unavailable => '未能读取审批记录',
  };

  /// 照实显示最后一条记录的操作，不预测审批人或下一条记录。
  LeaveApprovalTransition? get trailingNode {
    final operation = records.lastOrNull?.sequenceName.trim();
    if (operation == null || operation.isEmpty) return null;
    final kind = operation.contains('结束')
        ? LeaveApprovalTransitionKind.ended
        : LeaveApprovalTransitionKind.next;
    return (kind: kind, operation: operation);
  }
}

/// 详情页汇总（单条请假 + 审批时间线）。
class LeaveDetailBundle {
  const LeaveDetailBundle({required this.info, required this.timeline});

  final LeaveDetailInfo info;
  final LeaveApprovalTimeline timeline;
}

int? _toInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _fromMs(dynamic v) {
  final ms = _toInt(v);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

/// form_keys 形如「某同学-赴广西…」，去掉发起人姓名前缀得事由。
String _stripNamePrefix(String raw, String name) {
  if (name.isEmpty) return raw;
  final prefix = '$name-';
  if (raw.startsWith(prefix)) return raw.substring(prefix.length);
  return raw;
}
