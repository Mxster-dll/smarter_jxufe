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

  /// 平台 appSecret（不传则使用构建参数 BN_APP_SECRET）。
  ///
  /// 与校历共用同一套 bn 签名和同一个应用级密钥；测试可传入合成值覆盖。
  final String? secret;

  static const String _host = 'https://wxcourse.jxufe.edu.cn';
  static const String _interface = '$_host/interface/api/interface';

  /// 校方电子签章证明 PDF 所在前缀（口径见 [officialProofPath]）。
  static const String _proofPath = '/signPdf/studentLeaveCertificate';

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
    int pageSize = leaveListPageSize,
  }) async => (await fetchListPage(
    guid: guid, wxUsername: wxUsername, pageNo: pageNo, pageSize: pageSize,
  )).records;

  Future<LeaveListPage> fetchListPage({
    required String guid,
    required String wxUsername,
    int pageNo = 1,
    int pageSize = leaveListPageSize,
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
    final page = _mapOrNull(root['page']);
    final rows = page?['result'];
    final totalCount = _pageInt(page?['totalCount']);
    if (rows is! List || _pageInt(page?['pageNo']) != pageNo ||
        _pageInt(page?['pageSize']) != pageSize || totalCount == null || totalCount < 0 ||
        rows.length > pageSize || rows.length > totalCount) {
      throw const LeaveApiException('请假列表分页响应不完整或与请求不符。');
    }
    final totalPages = totalCount == 0 ? 0 : 1 + (totalCount - 1) ~/ pageSize;
    if (pageNo > (totalPages == 0 ? 1 : totalPages)) {
      throw const LeaveApiException('请假列表请求页码超出服务端报告的范围。');
    }
    if (rows.isEmpty == (pageNo <= totalPages)) {
      throw const LeaveApiException('请假列表条数与分页响应不符。');
    }
    final out = <LeaveListRecord>[];
    final ids = <String>{};
    for (final r in rows) {
      final row = _mapOrNull(r);
      if (row == null) throw const LeaveApiException('请假列表记录格式无效。');
      final record = LeaveListRecord.fromJson(row);
      if (record.instanceId.trim().isEmpty || !ids.add(record.instanceId)) {
        throw const LeaveApiException('请假列表记录标识缺失或重复。');
      }
      out.add(record);
    }
    // 进行中的流程优先，其次按开始时间倒序。
    out.sort((a, b) {
      if (a.inProgress != b.inProgress) return a.inProgress ? -1 : 1;
      final at = a.startedAt;
      final bt = b.startedAt;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return LeaveListPage(page: pageNo, pageSize: pageSize,
      totalCount: totalCount, records: out);
  }

  static int? _pageInt(Object? value) => switch (value) {
    int number => number,
    String text => int.tryParse(text, radix: 10),
    _ => null,
  };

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
    if (list is! List || list.any((row) => row is! Map)) {
      throw const LeaveApiException('审批记录响应格式异常');
    }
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

  /// 校方「学生请假证明」PDF 的下载路径（**纯函数**，可对拍）。
  ///
  /// 路径口径逐字逆向自官方查看表单 `formId=199` 的自定义脚本：
  /// ```
  /// signPdf/studentLeaveCertificate/{学号}/{instanceId}/{姓名}{申请日期}申请的学生请假证明.pdf
  /// ```
  /// ⚠ 两个易错点：① `{姓名}` 与 `{申请日期}` 之间**没有**任何分隔符；
  /// ② 官方脚本用的是 `http://`，这里改 `https://` —— Android 明文策略会拦 http，
  /// 而同一台服务器两种协议都通。
  static String officialProofPath({
    required String wxUsername,
    required String instanceId,
    required String name,
    required String applyDate,
  }) {
    final segment = '$name$applyDate申请的学生请假证明.pdf';
    return '$_proofPath/${Uri.encodeComponent(wxUsername)}/'
        '${Uri.encodeComponent(instanceId)}/'
        '${Uri.encodeComponent(segment)}';
  }

  /// 下载校方电子签章证明 PDF 原件。
  ///
  /// 与「查看 / 分享 / 导出」共用同一份字节：**App 不重新排版证明内容**。
  /// 流程刚结束时校方还没盖签章，此处会把非 PDF 响应翻译成可执行的等待提示，
  /// 而不是把一个 HTML 错误页当证明交出去。
  Future<LeaveOfficialProof> fetchOfficialProof({
    required String wxUsername,
    required String instanceId,
    required String name,
    required String applyDate,
  }) async {
    final path = officialProofPath(
      wxUsername: wxUsername,
      instanceId: instanceId,
      name: name,
      applyDate: applyDate,
    );
    final url = '$_host$path';
    final List<int> bytes;
    try {
      final resp = await _dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      bytes = resp.data ?? const <int>[];
    } on DioException catch (error) {
      throw LeaveApiException(_proofHint(error.response?.statusCode));
    }
    if (!_looksLikePdf(bytes)) {
      throw LeaveApiException(_proofHint(null));
    }
    return LeaveOfficialProof(
      bytes: bytes,
      fileName: '$name$applyDate申请的学生请假证明.pdf',
      sourceUrl: url,
    );
  }

  /// 非 PDF 响应（还没盖章 / 无权限）统一给这一句可执行提示。
  String _proofHint(int? statusCode) {
    final suffix = statusCode == null ? '' : '（HTTP $statusCode）';
    return '学校尚未生成电子签章证明$suffix。'
        '请假流程结束约 5 分钟后才会自动盖章，请稍后下拉刷新详情再试。';
  }

  bool _looksLikePdf(List<int> bytes) {
    if (bytes.length < 5) return false;
    // `%PDF-` = 0x25 0x50 0x44 0x46 0x2D
    return bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46;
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
