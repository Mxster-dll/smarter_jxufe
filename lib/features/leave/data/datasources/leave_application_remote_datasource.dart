import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';

class LeaveSubmissionUnknownException extends AppException {
  const LeaveSubmissionUnknownException(super.message);
}

/// 原生请假流程模块。
///
/// 外部接口只有 [prepareApplication] 与 [submit]。四段初始化、路由守卫、班主任
/// selector、完整 dataMap 和 BN 签名都封装在实现里，UI 不接触流程引擎常量。
class LeaveApplicationRemoteDataSource {
  LeaveApplicationRemoteDataSource(this._dio, {this.secret});

  final Dio _dio;
  final String? secret;

  static const _interface =
      'https://wxcourse.jxufe.edu.cn/interface/api/interface';
  static const _appid = '1617072114687';
  static const _defId = 'applicationForLeave:1:1298232';
  static const _startNodeId = 'startevent_1';
  static const _callback = 'callback';
  static const _flag = 'weixin';
  static const _headTeacherUrl =
      'https://wxcourse.jxufe.cn/interface/api/interface/getHeadTeacher';

  Future<LeaveApplicationSession> prepareApplication({
    required String guid,
    required String wxUsername,
  }) async {
    final permission = await _postSigned(
      'verifyInitiationPermission',
      guid: guid,
      params: <String, dynamic>{
        'callback': _callback,
        'flag': _flag,
        'jsonpCallback': 'jsonpCallback',
        'forwardUrl': '/management/processLibrary/isHaveProcessPrivilege.htm',
        'wxUsername': wxUsername,
        'defId': _defId,
        'privilegeType': '01',
        'accept': 'accept',
      },
    );
    if (!_truthy(permission['isHave'])) {
      throw const LeaveApiException('当前账号没有发起学生请假的权限');
    }

    final user = await _postSigned(
      'getFlowUserInfo',
      guid: guid,
      params: <String, dynamic>{
        'pageNum': 1,
        'pageSize': 100,
        'wxUsername': wxUsername,
        'callback': _callback,
        'flag': _flag,
        'forwardUrl': '/management/user/personalInfoEdit.htm',
        'jsonpCallback': 'jsonpCallback',
        'accept': 'accept',
      },
    );
    final personal = _map(user['PersonalInfo']);
    final actualUsername = _text(personal['username']);
    final applicantName = _text(personal['cnname']);
    // 真提交对拍：apply_dept_name 来自 organName，不是 departmentName。
    final departmentName = _text(
      personal['organName'],
      fallback: _text(personal['departmentName']),
    );
    if (actualUsername.isEmpty || actualUsername != wxUsername) {
      throw const LeaveApiException('流程账号与当前登录账号不一致，请重新登录后再试');
    }
    if (applicantName.isEmpty || departmentName.isEmpty) {
      throw const LeaveApiException('流程申请人姓名或学院信息缺失，已停止提交');
    }

    final applyNew = await _publicFlow(
      guid: guid,
      dataMap: <String, dynamic>{
        'callback': _callback,
        'flag': _flag,
        'jsonpCallback': 'jsonpCallback',
        'forwardUrl': '/management/workFlow/instance/applyNewInstance.htm',
        'defId': _defId,
        'nodeId': _startNodeId,
        'flowId': '71',
        'wxUsername': wxUsername,
        'pageNum': 1,
        'pageSize': 100,
      },
    );
    final routes = applyNew['nextRouteList'];
    if (routes is! List || routes.length != 1 || routes.first is! Map) {
      throw const LeaveApiException('请假流程路由已变化，已停止提交以避免送错审批节点');
    }
    final route = _map(routes.first);
    final nextOutNodeId = _text(_map(route['sf'])['id']);
    final nextTaskNodeId = _text(_map(route['fn'])['id']);
    if (nextOutNodeId != 'flow_1' || nextTaskNodeId != 'usertask_1') {
      throw const LeaveApiException('请假流程首节点已变化，已停止提交');
    }
    final selectorSpec = _map(route['selectotParaMap']);
    final selectorUrl = _text(selectorSpec['url']);
    if (selectorUrl != _headTeacherUrl) {
      throw const LeaveApiException('请假审批人选择器已变化，已停止提交');
    }

    final selector = await _publicFlow(
      guid: guid,
      dataMap: <String, dynamic>{
        // 真机只读验证：聚合接口凭 BN 签名鉴权，空 JWT 可正常返回班主任。
        'jwtToken': '',
        'accessKey': guid,
        'appid': _appid,
        'callback': _callback,
        'flag': _flag,
        'jsonpCallback': 'jsonpCallback',
        'forwardUrl':
            '/management/workflow/selector/findInterfaceSelectors.htm',
        'wxUsername': wxUsername,
        'selType': _text(selectorSpec['selType'], fallback: 'radio'),
        'url': selectorUrl,
        'instanceId': '',
        'processVarName': _text(
          selectorSpec['processVarName'],
          fallback: 'aaa',
        ),
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'pageNo': 1,
        'pageSize': 20,
      },
    );
    final actorRows = _map(selector['page'])['result'];
    final actors = <LeaveActor>[];
    if (actorRows is List) {
      for (final row in actorRows) {
        if (row is! Map) continue;
        final item = _map(row);
        final username = _text(item['nextUsername']);
        final name = _text(item['nextCnname']);
        if (username.isEmpty || name.isEmpty) continue;
        // 真提交抓包中 nextActorGroup 为明确空串；selector 也只返回账号与姓名。
        actors.add(LeaveActor(username: username, name: name));
      }
    }
    if (actors.isEmpty) {
      throw const LeaveApiException('未查询到班主任，暂时无法发起请假');
    }

    final operatorUserId = _text(
      applyNew['userId'],
      fallback: _text(user['userId']),
    );
    final departmentCode = _text(user['userDeptCode']);
    if (operatorUserId.isEmpty || departmentCode.isEmpty) {
      throw const LeaveApiException('流程身份信息不完整，已停止提交');
    }
    return LeaveApplicationSession(
      username: actualUsername,
      name: applicantName,
      departmentName: departmentName,
      departmentCode: departmentCode,
      mobile: _text(personal['mobile']),
      operatorUserId: operatorUserId,
      nextOutNodeId: nextOutNodeId,
      nextTaskNodeId: nextTaskNodeId,
      actors: List.unmodifiable(actors),
    );
  }

  Future<LeaveSubmissionReceipt> submit({
    required String guid,
    required LeaveApplicationSession session,
    required LeaveDraft draft,
    required LeaveActor actor,
  }) async {
    final errors = draft.validate();
    if (errors.isNotEmpty) throw LeaveApiException(errors.first);
    final currentActor = session.actors.any(
      (candidate) =>
          candidate.username == actor.username && candidate.name == actor.name,
    );
    if (!currentActor) {
      throw const LeaveApiException('所选班主任不属于本次流程准备结果，请重新加载');
    }

    final inner = <String, dynamic>{
      'wxUsername': session.username,
      'navTabId': '',
      'routeCheck': 'on',
      'actorLookup.nextActorUsername': actor.username,
      'actorLookup.nextActorCnname': actor.name,
      'actorLookup.nextActorGroup': actor.group,
      'flowId': '96',
      'operUserId': session.operatorUserId,
      'curOperUserName': session.username,
      'nextOutNodeId': session.nextOutNodeId,
      'nextTaskNodeId': session.nextTaskNodeId,
      'curTaskNodeId': _startNodeId,
      'instanceId': '',
      'recordId': '',
      'jwtToken': '',
      'accessKey': guid,
      'appid': _appid,
      'callback': _callback,
      'flag': _flag,
      'forwardUrl': '/management/workFlow/instance/submitInstance.htm',
      'jsonpCallback': 'jsonpCallback',
      'defId': _defId,
      'accept': 'accept',
      'apply_username': session.username,
      'apply_cnname': session.name,
      'sex': draft.sex.trim(),
      'apply_dept_name': session.departmentName,
      'class_name': draft.className.trim(),
      'building_dormitory': draft.dormitory.trim(),
      'my_phone': draft.phone.trim(),
      'parent_phone': draft.parentPhone.trim(),
      'leave_type': draft.type.label,
      'class_hours': draft.type == LeaveApplicationType.classLeave
          ? draft.classHours.trim()
          : '',
      'classHoursName': draft.type == LeaveApplicationType.classLeave
          ? (draft.classHoursName.trim().isEmpty
                ? draft.classHours.trim()
                : draft.classHoursName.trim())
          : '',
      'leave_file': '',
      'leave_nanchang': draft.leavesNanchang ? '是' : '否',
      'leave_start': _formatDate(draft.start),
      'leave_end': _formatDate(draft.end),
      'leave_days': draft.days.toString(),
      'leave_reason': draft.reason.trim(),
      'applyDeptCode': session.departmentCode,
      'leave_promise': '1',
    };

    Map<String, dynamic> result;
    try {
      result = await _publicFlow(guid: guid, dataMap: inner);
    } on DioException catch (_) {
      throw const LeaveSubmissionUnknownException(
        '提交后网络中断，结果未知。请勿重复提交，先返回列表刷新核对。',
      );
    }
    final statusCode = result['statusCode'];
    final message = _text(result['message']);
    if ((statusCode != 200 && statusCode != '200') || message != '操作成功') {
      throw LeaveApiException(
        message.isEmpty ? '请假提交失败：statusCode $statusCode' : message,
      );
    }
    return LeaveSubmissionReceipt(message: message);
  }

  Future<Map<String, dynamic>> _publicFlow({
    required String guid,
    required Map<String, dynamic> dataMap,
  }) {
    return _postSigned(
      'publicInterfaceFlow',
      guid: guid,
      params: <String, dynamic>{'dataMap': jsonEncode(dataMap)},
    );
  }

  Future<Map<String, dynamic>> _postSigned(
    String endpoint, {
    required String guid,
    required Map<String, dynamic> params,
  }) async {
    final body = bnSignedBody(
      guid: guid,
      appid: _appid,
      params: params,
      secret: secret,
    );
    final response = await _dio.post<dynamic>(
      '$_interface/$endpoint',
      data: body,
    );
    final data = _decode(response.data);
    final code = data['code'];
    if (code != 1 && code != '1') {
      throw LeaveApiException(
        _text(data['message'], fallback: '请假流程接口返回 code $code'),
      );
    }
    final result = _map(data['result']);
    final statusCode = result['statusCode'];
    if (statusCode != null && statusCode != 200 && statusCode != '200') {
      throw LeaveApiException(
        _text(result['message'], fallback: '请假流程返回 statusCode $statusCode'),
      );
    }
    return result;
  }

  Map<String, dynamic> _decode(dynamic data) {
    if (data is Map) return _map(data);
    if (data is String) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return _map(decoded);
    }
    throw const LeaveApiException('请假流程响应格式异常');
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map((key, item) => MapEntry(key.toString(), item));
  }

  String _text(dynamic value, {String fallback = ''}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty || text == 'null' ? fallback : text;
  }

  bool _truthy(dynamic value) => value == true || value == 1 || value == '1';

  String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }
}
