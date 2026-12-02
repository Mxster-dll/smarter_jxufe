import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';

class LeaveSubmissionUnknownException extends AppException {
  const LeaveSubmissionUnknownException(super.message);
}

const _submissionUnknown = LeaveSubmissionUnknownException(
  '未收到明确的提交结果。请勿重复提交，先返回列表刷新核对。',
);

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
  static const _platformBase =
      'https://wxcourse.jxufe.edu.cn/platForm/api/littleProgram';
  static const _formBase =
      'https://wxcourse.jxufe.edu.cn/universal_form_4/api/newVersion/formInfo';
  static const _uploadUrl =
      'https://wxcourse.jxufe.edu.cn/ftp_image/fileUpload/api/file/upload';
  static const _wrapperAppid = '1617076082728';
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
    final officialForm = await _loadOfficialForm(
      guid: guid,
      wxUsername: actualUsername,
      flowName: applicantName,
    );
    if (officialForm.username != actualUsername ||
        officialForm.name != applicantName) {
      throw const LeaveApiException('官方表单默认身份与流程身份不一致，已停止提交');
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
      departmentName: officialForm.departmentName,
      departmentCode: departmentCode,
      sex: officialForm.sex,
      className: officialForm.className,
      dormitory: officialForm.dormitory,
      mobile: officialForm.phone,
      parentPhone: officialForm.parentPhone,
      operatorUserId: operatorUserId,
      nextOutNodeId: nextOutNodeId,
      nextTaskNodeId: nextTaskNodeId,
      actors: List.unmodifiable(actors),
      uploadPolicy: officialForm.uploadPolicy,
    );
  }

  Future<LeaveMaterial> uploadMaterial({
    required LeaveApplicationSession session,
    required String fileName,
    required List<int> bytes,
  }) async {
    final extension = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    if (!session.uploadPolicy.extensions.contains(extension)) {
      throw LeaveApiException(
        '材料格式不支持，请选择 ${session.uploadPolicy.extensions.join('/')} 图片',
      );
    }
    if (bytes.isEmpty) throw const LeaveApiException('所选材料文件为空');
    if (bytes.length > session.uploadPolicy.maxBytes) {
      final maxMb = session.uploadPolicy.maxBytes ~/ (1024 * 1024);
      throw LeaveApiException('请假材料不能超过 $maxMb MB');
    }
    final form = FormData.fromMap(<String, dynamic>{
      'file': MultipartFile.fromBytes(bytes, filename: fileName),
      'username': session.username,
      'accessKey': session.uploadPolicy.accessKey,
      'path': '174',
      'type': '',
    });
    final response = await _dio.post<dynamic>(_uploadUrl, data: form);
    final data = _decode(response.data);
    if ((data['code'] != 1 && data['code'] != '1') || data['success'] != true) {
      throw LeaveApiException(_text(data['message'], fallback: '请假材料上传失败'));
    }
    final result = _map(data['result']);
    final filePath = _text(result['filePath']);
    if (filePath.isEmpty || filePath.split('|').length != 3) {
      throw const LeaveApiException('请假材料上传响应缺少有效 filePath');
    }
    return LeaveMaterial(
      fileName: _text(result['oldName'], fallback: fileName),
      filePath: filePath,
      sizeBytes: bytes.length,
    );
  }

  Future<List<int>> fetchMaterialPreview({
    required LeaveApplicationSession session,
    required LeaveMaterial material,
  }) async {
    final filePath = material.filePath.split('|').first;
    final response = await _dio.get<List<int>>(
      'https://wxcourse.jxufe.edu.cn/ftp_image/fileUpload/api/file/getImage',
      queryParameters: <String, dynamic>{
        'filePath': filePath,
        'accessKey': session.uploadPolicy.accessKey,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data;
    if (response.statusCode != 200 || bytes == null || bytes.isEmpty) {
      throw const LeaveApiException('请假材料预览加载失败');
    }
    return bytes;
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
      'leave_file': draft.material?.filePath ?? '',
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
      result = await _publicFlow(guid: guid, dataMap: inner, submitting: true);
    } on DioException catch (_) {
      throw _submissionUnknown;
    }
    final statusCode = result['statusCode'];
    final message = _text(result['message']);
    if (statusCode == null || message.isEmpty) throw _submissionUnknown;
    if ((statusCode != 200 && statusCode != '200') || message != '操作成功') {
      throw LeaveApiException(
        message.isEmpty ? '请假提交失败：statusCode $statusCode' : message,
      );
    }
    return LeaveSubmissionReceipt(message: message);
  }

  Future<_OfficialLeaveForm> _loadOfficialForm({
    required String guid,
    required String wxUsername,
    required String flowName,
  }) async {
    final profileResponse = await _dio.get<dynamic>(
      '$_platformBase/organizationUser/getUserInfoData',
      queryParameters: <String, dynamic>{'platformUsername': guid},
    );
    final profileRoot = _decode(profileResponse.data);
    if (profileRoot['code'] != 1 && profileRoot['code'] != '1') {
      throw const LeaveApiException('无法读取智慧江财申请人资料');
    }
    final profile = _map(profileRoot['result']);
    if (_text(profile['user_id']) != wxUsername) {
      throw const LeaveApiException('智慧江财资料账号与当前登录账号不一致');
    }

    final authResponse = await _dio.get<dynamic>(
      '$_platformBase/application/checkAppAuth',
      queryParameters: <String, dynamic>{
        'appid': _wrapperAppid,
        'platformUsername': guid,
      },
    );
    final authRoot = _decode(authResponse.data);
    if (authRoot['code'] != 200 && authRoot['code'] != '200') {
      throw const LeaveApiException('无法获取智慧江财表单身份');
    }
    final encryptedUsername = _text(_map(authRoot['result'])['username']);
    if (encryptedUsername.isEmpty) {
      throw const LeaveApiException('智慧江财未返回表单加密账号');
    }

    final parameterMap = <String, dynamic>{
      'formId': 174,
      'realName': _text(profile['cnname'], fallback: flowName),
      'isChangeDomain': 2,
      'newDeptCode': profile['dept_id'],
      'domain': null,
      'classNo': profile['classNo'],
      'enUsername': encryptedUsername,
      'jumpFormPageFlag': 'flowIframe',
      'deptCode': profile['dept_id'],
      'labelCode': '0',
      'username': wxUsername,
    };
    final formOptions = Options(contentType: Headers.formUrlEncodedContentType);
    final encodedParameters = jsonEncode(parameterMap);
    final defaultsResponse = await _dio.post<dynamic>(
      '$_formBase/getRespData',
      data: <String, dynamic>{
        'paramMap': encodedParameters,
        'respIds': 'NzEsNzMsOTgsOTksMTA2LDEyMSwxMjMsMTIy',
      },
      options: formOptions,
    );
    final defaultsRoot = _decode(defaultsResponse.data);
    final defaultsResult = _map(defaultsRoot['result']);
    if ((defaultsRoot['code'] != 1 && defaultsRoot['code'] != '1') ||
        (defaultsResult['code'] != 1 && defaultsResult['code'] != '1')) {
      throw const LeaveApiException('智慧江财申请人默认信息读取失败');
    }
    final defaults = _map(defaultsResult['result']);
    const ids = <String, String>{
      'username': '71',
      'name': '73',
      'sex': '98',
      'departmentName': '99',
      'className': '106',
      'dormitory': '121',
      'phone': '123',
      'parentPhone': '122',
    };
    for (final entry in ids.entries) {
      if (_text(defaults[entry.value]).isEmpty) {
        throw LeaveApiException('智慧江财未返回完整申请人信息：${entry.key}');
      }
    }

    final schemaResponse = await _dio.post<dynamic>(
      '$_formBase/getForm',
      data: <String, dynamic>{'paramMap': encodedParameters},
      options: formOptions,
    );
    final schemaRoot = _decode(schemaResponse.data);
    final policy = _findUploadPolicy(schemaRoot);
    if (policy == null) {
      throw const LeaveApiException('智慧江财表单缺少请假材料上传配置');
    }
    return _OfficialLeaveForm(
      username: _text(defaults[ids['username']]),
      name: _text(defaults[ids['name']]),
      sex: _text(defaults[ids['sex']]),
      departmentName: _text(defaults[ids['departmentName']]),
      className: _text(defaults[ids['className']]),
      dormitory: _text(defaults[ids['dormitory']]),
      phone: _text(defaults[ids['phone']]),
      parentPhone: _text(defaults[ids['parentPhone']]),
      uploadPolicy: policy,
    );
  }

  LeaveUploadPolicy? _findUploadPolicy(dynamic value) {
    if (value is Map) {
      final mapped = _map(value);
      if (mapped['attrName'] == 'leave_file') {
        final rawConfig = mapped['attributeConfig'];
        final config = rawConfig is String
            ? _decode(rawConfig)
            : _map(rawConfig);
        final module = _map(config['module']);
        final accessKey = _text(config['ftpAccessKey']);
        final extensions = _text(module['fileExt'])
            .split('|')
            .map((item) => item.trim().toLowerCase())
            .where((item) => item.isNotEmpty)
            .toList();
        final maxMb = int.tryParse(_text(module['fileSize'])) ?? 0;
        final maxFiles = int.tryParse(_text(module['maxNum'])) ?? 0;
        if (accessKey.isNotEmpty &&
            extensions.isNotEmpty &&
            maxMb > 0 &&
            maxFiles > 0) {
          return LeaveUploadPolicy(
            accessKey: accessKey,
            extensions: List.unmodifiable(extensions),
            maxBytes: maxMb * 1024 * 1024,
            maxFiles: maxFiles,
          );
        }
      }
      for (final child in mapped.values) {
        final found = _findUploadPolicy(child);
        if (found != null) return found;
      }
    } else if (value is List) {
      for (final child in value) {
        final found = _findUploadPolicy(child);
        if (found != null) return found;
      }
    } else if (value is String &&
        (value.trimLeft().startsWith('{') ||
            value.trimLeft().startsWith('['))) {
      try {
        return _findUploadPolicy(jsonDecode(value));
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _publicFlow({
    required String guid,
    required Map<String, dynamic> dataMap,
    bool submitting = false,
  }) {
    return _postSigned(
      'publicInterfaceFlow',
      guid: guid,
      params: <String, dynamic>{'dataMap': jsonEncode(dataMap)},
      submitting: submitting,
    );
  }

  Future<Map<String, dynamic>> _postSigned(
    String endpoint, {
    required String guid,
    required Map<String, dynamic> params,
    bool submitting = false,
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
    if (submitting && response.statusCode != 200) throw _submissionUnknown;
    final Map<String, dynamic> data;
    try {
      data = _decode(response.data);
    } on FormatException {
      if (submitting) throw _submissionUnknown;
      rethrow;
    } on LeaveApiException {
      if (submitting) throw _submissionUnknown;
      rethrow;
    }
    final code = data['code'];
    if (submitting && int.tryParse(code.toString()) == null) {
      throw _submissionUnknown;
    }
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

class _OfficialLeaveForm {
  const _OfficialLeaveForm({
    required this.username,
    required this.name,
    required this.sex,
    required this.departmentName,
    required this.className,
    required this.dormitory,
    required this.phone,
    required this.parentPhone,
    required this.uploadPolicy,
  });

  final String username;
  final String name;
  final String sex;
  final String departmentName;
  final String className;
  final String dormitory;
  final String phone;
  final String parentPhone;
  final LeaveUploadPolicy uploadPolicy;
}
