import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/school_calendar/data/datasources/wxcal_remote_datasource.dart';

/// 请假接口异常（message 面向 UI 直显）。
class LeaveApiException extends AppException {

  const LeaveApiException(super.message);
}

/// 「学生请假」记录数据源（智慧江财小程序 · 金智流程应用）。
///
/// 实测链路（2026-10-15）：只读查询全部走
/// https://wxcourse.jxufe.edu.cn 的 `/interface/api/interface/*` 聚合接口，
/// 请求体 = 业务参数 + 平台注入的 username=平台 GUID +
/// bn_timestamp/bn_nonce/bn_sign（复用 [bnSignedBody]）。
///
/// 这里刻意只实现读取。真实发起写接口还需要智慧江财小程序 JWT、动态流程路由
/// 与下一处理人；这些值不能从现有 App 登录态可靠推导。
///
/// 调用方：
/// - 列表：getCurrentActHandProcessFlow（我参与的流程，type 1 + 空 id/code）
/// - 详情：getApplicationForLeaveInfo（按 instanceId 取单条）
/// - 审批：getHiProcessCommentsFlow（按 instanceId 取审批历史）
class LeaveRemoteDataSource {
  LeaveRemoteDataSource(this._dio, {this.secret});

  final Dio _dio;

  /// 平台 appSecret（不传则用构建参数 `BN_APP_SECRET`，见校历数据源文件头）。
  ///
  /// 与校历共用同一套 bn 签名，因此**同一个密钥**；它不再硬编码在仓库里，
  /// 缺了就会在 [bnSignedBody] 当场抛错（调用方应据此回退/提示）。
  final String? secret;

  static const String _host = 'https://wxcourse.jxufe.edu.cn';
  static const String _interface = '$_host/interface/api/interface';

  /// 「我的申请」应用 appid（processParticipate 学生请假）。
  static const String _appid = '1590716335264';

  static const String _defId = 'applicationForLeave:1:1298232';

  static const String _flagCommon = 'weixin';
  static const String _callback = 'callback';

  /// 请假记录列表（我参与的流程，含全部状态）。
  Future<List<LeaveListRecord>> fetchList({
    required String guid,
    required String wxUsername,
    int pageNo = 1,
    int pageSize = 10,
  }) async {
    final body = bnSignedBody(
      guid: guid,
      appid: _appid,
      secret: secret,
      params: <String, dynamic>{
        'callback': _callback,
        'flag': _flagCommon,
        'jsonpCallback': 'callback',
        'forwardUrl': '/management/workFlow/myParticipantFlows/list.htm',
        'wxUsername': wxUsername,
        'pageNo': pageNo,
        'pageSize': pageSize,
        'formKeys': '',
        'startTime': '',
        'endTime': '',
        'statusFlag': '',
        'type': 1,
        // 2026-10-15 真抓包：列表入口不预选 flowListGroup，二者均为空。
        // 写成旧静态勘察值 120/01 会改变服务端筛选语义。
        'id': '',
        'code': '',
      },
    );
    final resp = await _dio.post<dynamic>(
      '$_interface/getCurrentActHandProcessFlow',
      data: body,
    );
    final root = _unwrap(resp);
    final page = root['page'];
    final rows = (page is Map ? page['result'] : null);
    if (rows is! List) return const [];
    final out = <LeaveListRecord>[];
    for (final r in rows) {
      if (r is Map) {
        out.add(
          LeaveListRecord.fromJson(r.map((k, v) => MapEntry(k.toString(), v))),
        );
      }
    }
    // 进行中的流程优先，其次按开始时间倒序。
    out.sort((a, b) {
      if (a.inProgress != b.inProgress) return a.inProgress ? -1 : 1;
      final at = a.startedAt;
      final bt = b.startedAt;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return out;
  }

  /// 单条请假详情。
  Future<LeaveDetailInfo> fetchDetail({
    required String guid,
    required String wxUsername,
    required String instanceId,
  }) async {
    final body = bnSignedBody(
      guid: guid,
      appid: _appid,
      secret: secret,
      params: <String, dynamic>{
        'defId': _defId,
        'instanceId': instanceId,
        'wxUsername': wxUsername,
        'pageNum': 1,
        'pageSize': 20,
      },
    );
    final resp = await _dio.post<dynamic>(
      '$_interface/getApplicationForLeaveInfo',
      data: body,
    );
    final root = _unwrap(resp, operation: '请假详情查询');
    // 三重嵌套：响应.result.result.result[0]；_unwrap 已拆掉第一层。
    final inner = _mapOrNull(root['result']);
    final rows = inner?['result'];
    if (rows is! List || rows.isEmpty) {
      throw const LeaveApiException('请假详情为空（记录不存在或无权查看）');
    }
    final row = rows.first;
    if (row is! Map) {
      throw const LeaveApiException('请假详情响应格式异常');
    }
    return LeaveDetailInfo.fromJson(
      row.map((k, v) => MapEntry(k.toString(), v)),
    );
  }

  /// 审批历史。
  Future<List<LeaveApprovalStep>> fetchApprovals({
    required String guid,
    required String wxUsername,
    required String instanceId,
  }) async {
    final body = bnSignedBody(
      guid: guid,
      appid: _appid,
      secret: secret,
      params: <String, dynamic>{
        'callback': _callback,
        'flag': _flagCommon,
        'jsonpCallback': 'callback',
        'forwardUrl': '/management/workFlow/pageModule/dispActHistInfo.htm',
        'defId': _defId,
        'wxUsername': wxUsername,
        'instanceId': instanceId,
      },
    );
    final resp = await _dio.post<dynamic>(
      '$_interface/getHiProcessCommentsFlow',
      data: body,
    );
    final root = _unwrap(resp, operation: '审批记录查询');
    final list = root['hiList'];
    if (list is! List) return const [];
    final out = <LeaveApprovalStep>[];
    for (final r in list) {
      if (r is Map) {
        out.add(
          LeaveApprovalStep.fromJson(
            r.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
      }
    }
    out.sort((a, b) {
      final at = a.operTime;
      final bt = b.operTime;
      if (at == null || bt == null) return 0;
      return at.compareTo(bt);
    });
    return out;
  }

  /// 校验外层 code==1 与内层 statusCode==200，并返回第一层 result。
  Map<String, dynamic> _unwrap(
    Response<dynamic> resp, {
    String operation = '请假接口',
  }) {
    final data = _asMap(resp.data);
    final code = data['code'];
    if (code != 1 && code != '1') {
      throw LeaveApiException('$operation失败：${_msg(data, 'code $code')}');
    }
    final result = _mapOrNull(data['result']);
    if (result == null) {
      throw LeaveApiException('$operation失败：响应缺少 result');
    }
    final statusCode = result['statusCode'];
    if (statusCode != null && statusCode != 200 && statusCode != '200') {
      throw LeaveApiException('$operation失败：statusCode $statusCode');
    }
    return result;
  }

  Map<String, dynamic>? _mapOrNull(dynamic data) {
    if (data is! Map) return null;
    return data.map((k, v) => MapEntry(k.toString(), v));
  }

  Map<String, dynamic> _asMap(dynamic data) {
    final mapped = _mapOrNull(data);
    if (mapped != null) return mapped;
    if (data is String && data.isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {
        // fallthrough
      }
    }
    throw const LeaveApiException('请假接口响应格式异常');
  }

  String _msg(Map<String, dynamic> data, String fallback) {
    final msg = data['message']?.toString() ?? '';
    return msg.isEmpty ? fallback : msg;
  }
}
