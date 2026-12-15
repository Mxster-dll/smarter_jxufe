import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:smarter_jxufe/features/network_service/domain/network_reopen_date_window.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_failures.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';

export 'package:smarter_jxufe/features/network_service/domain/network_service_failures.dart';

/// 「网络服务」（智慧江财「生活 > 网络服务」）远程数据源。
///
/// 服务本体 = 广州热点 Dr.COM「用户自助服务系统」（H5，挂在
/// `https://wxcourse.jxufe.cn/1575336885141/`，与小程序同一套）。
///
/// **自动登录链（2026-09-16 打通，实测有效）**：
/// 1. `checkAppAuth(appid=1575336885141, platformUsername=<GUID>)` → `result.username`
///    （加密学号 enc）与 `result.pageUrl`（带 cardinfo / openId 的签名登录地址）；
/// 2. `GET <pageUrl>&userId=<urlencode(enc)>` → **302** 且 `Set-Cookie: JSESSIONID=…`；
///    ⚠ 关键就是补上 `userId`：小程序 `pages/modules/app/detail/view` 会追加
///    `userId/jwtToken/accessKey/colleageCode/jssdk_url/appid/v`，其中**只有 `userId`
///    是登录必需的**（实测：少了它一律 302 回 `/login/`）。
/// 3. 之后所有业务请求带 `Cookie: JSESSIONID=…` 即可（服务端也做 `;jsessionid=`
///    路径重写，但只靠 Cookie 就够，Dart 侧无需处理 URL 重写）。
///
/// **会话失效判定**：会话过期时业务请求会 302 到登录页 —— 只要响应里有
/// 「用户自助服务系统」且带 `name="password"` 即视为失效，自动重登一次并重试。
///
/// **CSRF**：写操作要求每页现取的 token（`AJAXCSRFTOKEN = '…'` 或隐藏域
/// `name="csrftoken" value="…"`），故写操作一律**先 GET 页面取 token 再 POST**。
class NetworkServiceRemoteDataSource {
  NetworkServiceRemoteDataSource(this._dio);

  final Dio _dio;

  /// 平台应用 id（「网络服务」H5）。
  static const String appId = '1575336885141';

  /// checkAppAuth 在平台管理域（绝对 URL）。
  static const String checkAppAuthUrl =
      'https://wxcourse.jxufe.cn/platForm/api/littleProgram/application/checkAppAuth';

  /// 自助服务系统根路径。
  static const String serviceRoot = 'https://wxcourse.jxufe.cn/1575336885141';

  /// 登录页特征（用于判定会话失效）。
  static const String _loginPageTitle = '用户自助服务系统';
  static const String _loginPageMarker = 'name="password"';

  /// 当前会话（Cookie）与所属 GUID；登录一次后复用。
  String? _jsessionId;
  String? _sessionGuid;

  /// 是否有可用会话（测试与 UI 调试用）。
  bool get hasSession => _jsessionId != null;

  /// 会话是否属于该 GUID。
  bool sessionMatches(String guid) =>
      _jsessionId != null && _sessionGuid == guid;

  /// 丢弃会话（切换账号 / 手动重登时调用）。
  void resetSession() {
    _jsessionId = null;
    _sessionGuid = null;
  }

  // ---------- 会话 ----------

  /// 确保存在可用会话（已登录则直接返回）。
  Future<void> ensureSession(String guid) async {
    if (sessionMatches(guid)) return;
    await login(guid);
  }

  /// 登录一次：checkAppAuth 换签名地址 → 带 `userId` 换取 JSESSIONID。
  Future<void> login(String guid) async {
    final trimmed = guid.trim();
    if (trimmed.isEmpty) {
      throw const NetworkServiceException('未配置微信平台标识（GUID）', needGuid: true);
    }
    final Map<String, dynamic> result;
    try {
      final resp = await _dio.get<dynamic>(
        checkAppAuthUrl,
        queryParameters: <String, dynamic>{
          'appid': appId,
          'platformUsername': trimmed,
        },
      );
      result = networkMap(_jsonOf(resp)['result']);
    } on DioException catch (e) {
      throw NetworkServiceException('网络服务登录失败：${_dioText(e)}');
    }
    final enc = networkStr(result['username']);
    final pageUrl = networkStr(result['pageUrl']);
    if (enc.isEmpty || pageUrl.isEmpty) {
      throw const NetworkServiceException('网络服务登录失败：平台未返回签名地址');
    }
    final loginUrl =
        '$pageUrl${pageUrl.contains('?') ? '&' : '?'}userId=${Uri.encodeComponent(enc)}';
    final Response<dynamic> resp;
    try {
      resp = await _dio.get<dynamic>(
        loginUrl,
        options: Options(followRedirects: false, validateStatus: (_) => true),
      );
    } on DioException catch (e) {
      throw NetworkServiceException('网络服务登录失败：${_dioText(e)}');
    }
    final jsid = _readJsessionId(resp.headers);
    if (jsid == null) {
      throw const NetworkServiceException('网络服务登录失败：未取得会话（可能平台标识已失效）');
    }
    _jsessionId = jsid;
    _sessionGuid = trimmed;
  }

  /// 从响应头里取 JSESSIONID（`set-cookie` 可能是多值列表）。
  String? _readJsessionId(Headers headers) {
    final raw = headers['set-cookie'];
    final candidates = <String>[
      if (raw != null) ...raw,
      if (headers.value('Set-Cookie') != null) headers.value('Set-Cookie')!,
    ];
    for (final line in candidates) {
      final match = RegExp(
        r'JSESSIONID=([^;,\s]+)',
        caseSensitive: false,
      ).firstMatch(line);
      if (match != null) return match.group(1);
    }
    return null;
  }

  // ---------- 通用请求 ----------

  /// 业务 GET（JSON / 数组 / 对象都原样返回）。
  ///
  /// 会话失效（被踢回登录页）时自动重登一次并重试。
  Future<dynamic> _getJson(
    String guid,
    String path, {
    Map<String, dynamic>? query,
    bool requireSuccess = false,
  }) async {
    await ensureSession(guid);
    var resp = await _rawGet(path, query);
    if (_isLoginPage(resp)) {
      resetSession();
      await login(guid);
      resp = await _rawGet(path, query);
      if (_isLoginPage(resp)) {
        throw const NetworkServiceException('网络服务会话已失效，请稍后重试');
      }
    }
    final status = resp.statusCode;
    if (requireSuccess && (status == null || status < 200 || status >= 300)) {
      throw const NetworkServiceException('校园网服务请求失败，请稍后重试');
    }
    return _decodeJson(resp.data);
  }

  /// 业务 GET（要页面 HTML 原文）。
  Future<String> _getHtml(
    String guid,
    String path, {
    Map<String, dynamic>? query,
  }) async {
    await ensureSession(guid);
    var resp = await _rawGet(path, query, acceptJson: false);
    if (_isLoginPage(resp)) {
      resetSession();
      await login(guid);
      resp = await _rawGet(path, query, acceptJson: false);
      if (_isLoginPage(resp)) {
        throw const NetworkServiceException('网络服务会话已失效，请稍后重试');
      }
    }
    return resp.data?.toString() ?? '';
  }

  Future<Response<dynamic>> _rawGet(
    String path,
    Map<String, dynamic>? query, {
    bool acceptJson = true,
  }) async {
    final url = path.startsWith('http') ? path : '$serviceRoot/$path';
    try {
      return await _dio.get<dynamic>(
        url,
        queryParameters: query,
        options: Options(
          followRedirects: false,
          validateStatus: (_) => true,
          // ⚠ 统一按纯文本拿：这套服务端有接口**不回 Content-Type**（见 [_decodeJson]），
          // 交给 Dio 自动判定会漏解析成 String。
          responseType: ResponseType.plain,
          headers: <String, dynamic>{
            if (_jsessionId != null) 'Cookie': 'JSESSIONID=$_jsessionId',
            if (acceptJson) 'X-Requested-With': 'XMLHttpRequest',
            'Referer': '$serviceRoot/dashboard',
          },
        ),
      );
    } on DioException catch (e) {
      throw NetworkServiceException('网络服务请求失败：${_dioText(e)}');
    }
  }

  /// 业务 POST（表单）。
  Future<dynamic> _postForm(
    String guid,
    String path,
    Map<String, dynamic> form,
    {void Function()? beforeWrite, bool retryAfterLogin = true,}
  ) async {
    await ensureSession(guid);
    beforeWrite?.call();
    var resp = await _rawPost(path, form);
    if (_isLoginPage(resp)) {
      if (!retryAfterLogin) return null;
      resetSession();
      await login(guid);
      beforeWrite?.call();
      resp = await _rawPost(path, form);
      if (_isLoginPage(resp)) {
        throw const NetworkServiceException('网络服务会话已失效，请稍后重试');
      }
    }
    return _decodeJson(resp.data);
  }

  /// ⚠ **必须自己解码**：这套服务端有一半接口**不回 `Content-Type`**  /// （实测 `dashboard/getLoginHistory`、`bill/getMonthPay`、`bill/getPayMent`、
  /// `bill/getOperatorLog` 都没有），Dio 便不会做 JSON 解码 → 拿到 String，
  /// 于是 `networkList(String)` 静默变成空列表 —— 界面显示「暂无记录」，但服务端其实有数据
  /// （2026-09-16 真机验收时踩到：近期上网记录显示空态，python 直取却有 5 条）。
  /// 所以全链路走 `ResponseType.plain`，这里按正文首字符判 JSON。
  static dynamic _decodeJson(dynamic data) {
    if (data is Map || data is List) return data;
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          return jsonDecode(trimmed);
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  Future<Response<dynamic>> _rawPost(
    String path,
    Map<String, dynamic> form,
  ) async {
    final url = path.startsWith('http') ? path : '$serviceRoot/$path';
    try {
      return await _dio.post<dynamic>(
        url,
        data: form,
        options: Options(
          followRedirects: false,
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          headers: <String, dynamic>{
            if (_jsessionId != null) 'Cookie': 'JSESSIONID=$_jsessionId',
            'X-Requested-With': 'XMLHttpRequest',
            'Referer': '$serviceRoot/dashboard',
          },
        ),
      );
    } on DioException catch (e) {
      throw NetworkServiceException('网络服务请求失败：${_dioText(e)}');
    }
  }

  bool _isLoginPage(Response<dynamic> resp) {
    final body = resp.data?.toString() ?? '';
    return body.contains(_loginPageTitle) && body.contains(_loginPageMarker);
  }

  // ---------- 读：账号 / 在线 / 记录 ----------

  /// 账号概览（`/dashboard` 页内嵌 `window.user`）+ 该页 csrftoken。
  Future<NetworkAccount> fetchAccount(String guid) async {
    final html = await _getHtml(guid, 'dashboard');
    return _parseAccount(html);
  }

  NetworkAccount _parseAccount(String html) {
    final json = extractUserJson(html);
    if (json == null) {
      throw const NetworkServiceException('网络服务页面结构异常：未找到账号信息');
    }
    return NetworkAccount.fromUserJson(json);
  }

  /// A platform GUID is global; do not return another account's overview after a switch.
  Future<NetworkAccount> fetchAccountFor(String guid, String account) async {
    final overview = await fetchAccount(guid);
    _checkAccount(overview, account);
    return overview;
  }

  void _checkAccount(NetworkAccount overview, String account) {
    final expected = account.trim();
    if (expected.isEmpty || overview.userName.trim() != expected) {
      throw const NetworkServiceException(
        '校园网账号与当前登录账号不一致。', accountMismatch: true,
      );
    }
  }

  /// 当前在线会话（可强制下线）。
  Future<List<NetworkOnlineSession>> fetchOnlineSessions(String guid) async {
    final data = await _getJson(guid, 'dashboard/getOnlineList', requireSuccess: true);
    if (data is! List || data.any((item) => item is! Map || item.isEmpty)) {
      throw const NetworkServiceException('校园网在线会话响应格式异常');
    }
    return [
      for (final item in data) NetworkOnlineSession.fromJson(networkMap(item)),
    ];
  }

  /// 近期上网记录（首页表，最多 5 条）。
  Future<List<NetworkLoginRecord>> fetchLoginHistory(String guid) async {
    final data = await _getJson(guid, 'dashboard/getLoginHistory', requireSuccess: true);
    const invalid = NetworkServiceException('校园网近期上网记录响应格式异常');
    if (data is! List) throw invalid;
    final records = <NetworkLoginRecord>[];
    for (final row in data) {
      // The dashboard uses columns 0..9. Extra columns are allowed.
      if (row is! List || row.length < 10) throw invalid;
      try {
        final record = NetworkLoginRecord.fromRow(row);
        if (record.loginAt == null ||
            (record.online && !const {null, '', 0, '0'}.contains(row[1]))) {
          throw invalid;
        }
        records.add(record);
      } on RangeError {
        throw invalid;
      } on UnsupportedError {
        throw invalid;
      }
    }
    return records;
  }

  /// 上网记录明细（**必须带日期范围**，否则服务端返回空）。
  Future<List<NetworkUsageRecord>> fetchUsageRecords(
    String guid, {
    required DateTime from,
    required DateTime to,
  }) async {
    final data = await _getJson(
      guid,
      'bill/getUserOnlineLog',
      requireSuccess: true,
      query: <String, dynamic>{
        'startTime': formatDate(from),
        'endTime': formatDate(to),
      },
    );
    final rows = networkMap(data)['rows'];
    if (rows is! List || rows.any((row) => row is! Map || row.isEmpty)) {
      throw const NetworkServiceException('校园网上网记录响应格式异常');
    }
    return [
      for (final row in rows) NetworkUsageRecord.fromJson(networkMap(row)),
    ];
  }

  /// 历史账单（**必须带年份**，否则返回空对象）。
  Future<NetworkMonthBills> fetchMonthBills(String guid, int year) async {
    final data = networkMap(
      await _getJson(
        guid,
        'bill/getMonthPay',
        requireSuccess: true,
        query: <String, dynamic>{'year': year},
      ),
    );
    final rows = data['rows'];
    final total = int.tryParse(networkStr(data['total']));
    if (rows is! List || rows.any((row) => row is! List || row.length < 8) ||
        (rows.isEmpty && total != null && total > 0)) {
      throw const NetworkServiceException('校园网历史账单响应格式异常');
    }
    return NetworkMonthBills(
      year: year,
      items: [
        for (final row in rows) NetworkMonthBill.fromRow(row as List),
      ],
      summary: NetworkMonthBillSummary.fromJson(networkMap(data['summary'])),
    );
  }

  /// 充值明细（`bill/getPayMent`，列 = 时间 / 类型 / 金额 / 受理终端 / 备注）。
  Future<List<NetworkPayment>> fetchPayments(String guid) async {
    final rows = await _fetchBillRows(
      guid, 'bill/getPayMent', minColumns: 3, label: '充值明细',
    );
    return [for (final row in rows) NetworkPayment.fromRow(row)];
  }

  /// 业务办理记录（`bill/getOperatorLog`）。
  Future<List<NetworkOperatorLog>> fetchOperatorLogs(String guid) async {
    final rows = await _fetchBillRows(
      guid, 'bill/getOperatorLog', minColumns: 2, label: '业务办理记录',
    );
    return [for (final row in rows) NetworkOperatorLog.fromRow(row)];
  }

  Future<List<List<dynamic>>> _fetchBillRows(
    String guid,
    String path, {
    required int minColumns,
    required String label,
  }) async {
    final data = networkMap(await _getJson(guid, path, requireSuccess: true));
    final rows = data['rows'];
    final invalid = NetworkServiceException('校园网$label响应格式异常');
    if (rows is! List) throw invalid;
    if (data.containsKey('total')) {
      final total = int.tryParse(networkStr(data['total']));
      if (total == null || total < rows.length || (rows.isEmpty && total > 0)) {
        throw invalid;
      }
    }
    final records = <List<dynamic>>[];
    for (final row in rows) {
      if (row is! List || row.length < minColumns) throw invalid;
      records.add(row);
    }
    return records;
  }

  /// 我的设备（`service/getMacList`）。
  Future<List<NetworkDevice>> fetchDevices(String guid) async {
    final data = await _getJson(
      guid,
      'service/getMacList',
      requireSuccess: true,
      query: <String, dynamic>{'pageSize': 100, 'pageNumber': 1},
    );
    final rows = networkMap(data)['rows'];
    final total = int.tryParse(networkStr(networkMap(data)['total']));
    if (rows is! List || rows.any((row) => row is! List || row.length < 2) ||
        (rows.isEmpty && total != null && total > 0)) {
      throw const NetworkServiceException('校园网绑定设备响应格式异常');
    }
    return [for (final row in rows) NetworkDevice.fromRow(row as List)];
  }

  /// 资费介绍（`service/getUserGroups`）。
  Future<List<NetworkPlan>> fetchPlans(String guid) async {
    final data = networkMap(await _getJson(
      guid, 'service/getUserGroups', requireSuccess: true,
    ));
    const invalid = NetworkServiceException('校园网资费响应格式异常');
    final rows = data['rows'];
    if (rows is! List) throw invalid;
    if (data.containsKey('total')) {
      final total = int.tryParse(networkStr(data['total']));
      if (total == null || total < rows.length || (rows.isEmpty && total > 0)) {
        throw invalid;
      }
    }
    final plans = <NetworkPlan>[];
    for (final item in rows) {
      final row = networkMap(item);
      final name = row['defaultName'];
      final description = row['extend'];
      final id = row['id'];
      if (name is! String || name.trim().isEmpty ||
          (description != null && description is! String) ||
          (id != null && id is! int && id is! String)) {
        throw invalid;
      }
      plans.add(NetworkPlan.fromJson(row));
    }
    return plans;
  }

  /// 报停记录。
  Future<List<NetworkOperationLog>> fetchStopLogs(String guid) async =>
      _fetchOperationLogs(guid, 'service/getStopLog');

  /// 复通记录。
  Future<List<NetworkOperationLog>> fetchReopenLogs(String guid) async =>
      _fetchOperationLogs(guid, 'service/goReopenLog');

  Future<List<NetworkOperationLog>> _fetchOperationLogs(
    String guid,
    String path,
  ) async {
    final data = await _getJson(
      guid,
      path,
      requireSuccess: true,
      query: _serviceLogPage,
    );
    return [
      for (final row in _serviceLogRows(
        data, const {'fldoperatedate', 'fldmemo', 'fldoldvalue', 'fldnewvalue'},
        '无法读取报停或复通记录。',
      ))
        NetworkOperationLog.fromJson(row),
    ];
  }

  /// 预约套餐日志。
  Future<List<NetworkPackageLog>> fetchPackageLogs(String guid) async {
    return _parsePackageLogs(await _getJson(
      guid, 'service/packageLog', requireSuccess: true, query: _serviceLogPage,
    ));
  }

  static const _serviceLogPage = {'pageSize': 50, 'pageNumber': 1};

  static List<Map<String, dynamic>> _serviceLogRows(
    dynamic data, Set<String> rowFields, String errorMessage,
  ) {
    final page = networkMap(data);
    final rows = page['rows'];
    final total = int.tryParse(networkStr(page['total']));
    // First page only: total can exceed the page size, but not for an empty page.
    if (rows is! List || (rows.isEmpty && total != null && total > 0)) {
      throw NetworkServiceException(errorMessage);
    }
    final records = <Map<String, dynamic>>[];
    for (final row in rows) {
      final record = networkMap(row);
      if (!record.keys.any(rowFields.contains)) {
        throw NetworkServiceException(errorMessage);
      }
      records.add(record);
    }
    return records;
  }

  List<NetworkPackageLog> _parsePackageLogs(dynamic data) => [
    for (final row in _serviceLogRows(
      data, const {'fldchangedate', 'fldexcutedate', 'flddefaultname1',
        'flddefaultname2', 'fldstate', 'fldextend'},
      '无法读取套餐变更记录。',
    ))
      NetworkPackageLog.fromJson(row),
  ];

  /// 预约套餐页可选套餐 + 下单 csrftoken（页面卡片是**唯一权威的可选项**）。
  Future<NetworkPackageOptions> fetchPackageOptions(String guid) async {
    final html = await _getHtml(guid, 'service/package');
    return NetworkPackageOptions(
      options: extractPackageOptions(html),
      csrfToken: extractCsrfToken(html),
    );
  }

  Future<List<NetworkPackageChoice>> fetchPackageChoicesFor(String guid, String account) async {
    await fetchAccountFor(guid, account);
    final plans = (await fetchPackageOptions(guid)).options;
    final refs = _packageRefs(guid, account, plans);
    return [
      for (final plan in plans) NetworkPackageChoice(
        name: plan.name, description: plan.description, planRef: refs[plan],
      ),
    ];
  }

  static Map<NetworkPlan, String> _packageRefs(
    String guid, String account, List<NetworkPlan> plans,
  ) {
    final names = <String, int>{};
    final ids = <String, int>{};
    for (final plan in plans) {
      names.update(plan.name, (count) => count + 1, ifAbsent: () => 1);
      ids.update(plan.id, (count) => count + 1, ifAbsent: () => 1);
    }
    return {
      for (final plan in plans)
        if (plan.name.isNotEmpty && names[plan.name] == 1 && ids[plan.id] == 1)
          plan: _scopedReference('plan', account, guid, [plan.id, plan.name, plan.description]),
    };
  }

  // ---------- 写操作 ----------

  static String? sessionKey(String account, String guid, NetworkOnlineSession row) {
    if (row.sessionId.trim().isEmpty || row.loginAt == null) return null;
    return _scopedReference('session', account, guid, [row.sessionId, row.loginAtText]);
  }

  static String? deviceKey(String account, String guid, NetworkDevice row) {
    final mac = _macIdentity(row.mac);
    return mac == null ? null : _scopedReference('device', account, guid, [mac]);
  }

  static String _scopedReference(String kind, String account, String guid, List<String> identity) {
    final digest = sha256.convert(utf8.encode(jsonEncode([kind, account.trim(), guid, ...identity])));
    return '${kind}_$digest';
  }

  static String? _macIdentity(String raw) {
    final value = raw.trim().replaceAll(RegExp('[:-]'), '').toLowerCase();
    return RegExp(r'^[0-9a-f]{12}$').hasMatch(value) ? value : null;
  }

  /// Verify a target without acquiring a form token or dispatching a write.
  Future<NetworkDeviceActionPreview> previewDeviceTargetFor(
    String guid, String account, NetworkDeviceAction action, String key,
  ) async {
    final (session, _) = await _openVerifiedWriteSession(guid, account);
    switch (action) {
      case NetworkDeviceAction.disconnect:
        final row = await session._resolveDisconnectTarget(guid, account, key);
        return (terminalType: row.terminalLabel, loginAtText: row.loginAtText);
      case NetworkDeviceAction.unbind:
        final row = await session._resolveUnbindTarget(guid, account, key);
        return (terminalType: row.terminalLabel, loginAtText: row.lastLoginText);
    }
  }

  /// A selector is not an upstream parameter. Resolve it in the verified session,
  /// send one request, then require a complete list that no longer contains it.
  Future<void> removeDeviceTargetFor(
    String guid, String account, NetworkDeviceAction action, String key, {
    void Function()? beforeWrite,
  }) async {
    final (session, _) = await _openVerifiedWriteSession(guid, account);
    final String path;
    final Map<String, dynamic> query;
    final Future<bool> Function() stillPresent;
    if (action == NetworkDeviceAction.disconnect) {
      final target = await session._resolveDisconnectTarget(guid, account, key);
      final id = target.sessionId;
      path = 'dashboard/tooffline';
      query = {'sessionid': id};
      stillPresent = () async => (await session._verifiedOnlineSessions())
          .any((row) => row.sessionId == id);
    } else {
      final page = await session._verifiedWritePage('service/myMac', acceptJson: false);
      final token = extractAjaxCsrfToken(page).trim();
      if (token.isEmpty) {
        throw const NetworkServiceException('无法获取解绑设备的办理凭据。');
      }
      final target = await session._resolveUnbindTarget(guid, account, key);
      final mac = target.mac;
      path = 'service/unbindmac';
      query = {'mac': mac, 'ajaxCsrfToken': token};
      stillPresent = () async => (await session._verifiedBoundDevices())
          .any((row) => _macIdentity(row.mac) == _macIdentity(mac));
    }
    beforeWrite?.call();
    const uncertain = NetworkDeviceWriteException(
      NetworkDeviceWriteFailure.outcomeUnknown,
      '办理结果未确认。请先重新查看在线会话或绑定设备，不要重复提交。',
    );
    try {
      await session._verifiedWritePage(path, query: query);
      if (await stillPresent()) throw uncertain;
    } on NetworkServiceException {
      throw uncertain;
    } on UnsupportedError {
      throw uncertain;
    }
  }

  Future<NetworkOnlineSession> _resolveDisconnectTarget(
    String guid, String account, String key,
  ) async {
    final rows = await _verifiedOnlineSessions();
    final targets = rows.where((row) => sessionKey(account, guid, row) == key);
    if (targets.length != 1) throw _deviceTargetUnavailable;
    final target = targets.single;
    // The upstream write uses only session ID, not the key's login time.
    if (rows.where((row) => row.sessionId == target.sessionId).length != 1) {
      throw _deviceTargetUnavailable;
    }
    return target;
  }

  Future<NetworkDevice> _resolveUnbindTarget(
    String guid, String account, String key,
  ) async {
    final targets = (await _verifiedBoundDevices())
        .where((row) => deviceKey(account, guid, row) == key);
    if (targets.length != 1) throw _deviceTargetUnavailable;
    return targets.single;
  }

  static const _deviceTargetUnavailable = NetworkDeviceWriteException(
    NetworkDeviceWriteFailure.targetUnavailable,
    '目标已变化或无法唯一确认，请重新查看列表。',
  );

  Future<List<NetworkOnlineSession>> _verifiedOnlineSessions() async {
    final data = _decodeJson(await _verifiedWritePage('dashboard/getOnlineList'));
    const invalid = NetworkServiceException('无法核验在线会话列表。');
    if (data is! List) throw invalid;
    return data.map((item) {
      if (item is! Map || (item['sessionId'] is! String && item['sessionId'] is! int) ||
          item['loginTime'] is! String) {
        throw invalid;
      }
      final row = NetworkOnlineSession.fromJson(networkMap(item));
      if (row.sessionId.trim().isEmpty || row.loginAt == null) throw invalid;
      return row;
    }).toList();
  }

  Future<List<NetworkDevice>> _verifiedBoundDevices() async {
    final data = _decodeJson(await _verifiedWritePage(
      'service/getMacList', query: {'pageSize': 100, 'pageNumber': 1},
    ));
    const invalid = NetworkServiceException('无法核验完整的绑定设备列表。');
    if (data is! Map || data['rows'] is! List) throw invalid;
    final rows = data['rows'] as List;
    // Never infer absence from a truncated page or a malformed response.
    final total = int.tryParse(networkStr(data['total']));
    if (total != rows.length) throw invalid;
    return rows.map((item) {
      if (item is! List || item.length < 2 || item[1] is! String) throw invalid;
      final row = NetworkDevice.fromRow(item);
      if (_macIdentity(row.mac) == null) throw invalid;
      return row;
    }).toList();
  }

  /// 同一会话核验账号并办理报停或复通。立即操作确认状态已变更，预约确认受理。
  Future<void> changeAccountStatusFor(
    String guid,
    String account,
    NetworkStatusAction action, {
    required bool immediate,
    DateTime? date,
    DateTime? now,
    void Function()? beforeWrite,
  }) async {
    final reopen = action == NetworkStatusAction.reopen;
    if (reopen && !immediate
        ? date == null || !NetworkReopenDateWindow(now ?? DateTime.now()).contains(date)
        : date != null) {
      throw const NetworkServiceException('只有预约复通需要日期，且必须在明天至未来第 90 天之间。');
    }
    final (session, dashboard) = await _openVerifiedWriteSession(guid, account);
    if (immediate && _readExplicitActive(dashboard) == reopen) {
      throw NetworkStatusWriteException(
        NetworkStatusWriteFailure.alreadyEffective,
        reopen ? '该账号已处于正常状态，未重复提交。' : '该账号已停机，未重复提交。',
      );
    }
    final page = await session._verifiedWritePage(
      reopen ? 'service/goReopen' : 'service/goStop', acceptJson: false,
    );
    final token = extractAjaxCsrfToken(page).trim();
    if (token.isEmpty) {
      throw const NetworkServiceException('校园网办理页面缺少凭据，未提交。');
    }

    final state = await session._submitServiceFormOnce(
      reopen ? 'service/reOpen' : 'service/stop', {
        'flag': immediate ? '1' : '2',
        if (date != null) 'date': formatDate(date),
        'ajaxCsrfToken': token,
      }, beforeWrite: beforeWrite,
    );
    final label = reopen ? '复通' : '报停';
    if (state == 'fail' || state == 'error') {
      throw NetworkStatusWriteException(
        NetworkStatusWriteFailure.rejected, '校园网服务拒绝了$label。',
      );
    }
    if (!immediate && state == 'success') return;
    if (immediate) {
      try {
        final after = await session._verifiedWritePage('dashboard', acceptJson: false);
        session._checkAccount(session._parseAccount(after), account);
        if (_readExplicitActive(after) == reopen) return;
      } on NetworkServiceException {
        // Lost identity or inaccessible dashboard cannot confirm the change.
      } on FormatException {
        // Invalid dashboard values cannot confirm the change.
      } on UnsupportedError {
        // Invalid numeric fields cannot confirm the change.
      }
    }
    throw NetworkStatusWriteException(
      NetworkStatusWriteFailure.outcomeUnknown,
      '$label结果未确认，请先查看账号状态和办理记录，不要重复提交。',
    );
  }

  static bool _readExplicitActive(String dashboard) {
    return switch (extractUserJson(dashboard)?['useFlag']) {
      0 || '0' => false,
      1 || '1' => true,
      _ => throw const NetworkServiceException('校园网状态不可验证。'),
    };
  }

  /// 取消预约报停。
  Future<NetworkActionResult> cancelPendingStop(String guid) async {
    final token = extractAjaxCsrfToken(await _getHtml(guid, 'service/goStop'));
    final data = await _postForm(guid, 'service/undoStop', <String, dynamic>{
      'ajaxCsrfToken': token,
    });
    return _actionResult(data, '已取消预约报停');
  }

  /// 取消预约复通。
  Future<NetworkActionResult> cancelPendingReopen(String guid) async {
    final token = extractAjaxCsrfToken(
      await _getHtml(guid, 'service/goReopen'),
    );
    final data = await _postForm(guid, 'service/undoReOpen', <String, dynamic>{
      'ajaxCsrfToken': token,
    });
    return _actionResult(data, '已取消预约复通');
  }

  /// 在同一已核验的会话上发一次请求；只有新出现的匹配记录才算确认。
  Future<NetworkPackageLog> reservePackageFor(
    String guid,
    String account,
    String planName, {
    required String planRef,
    void Function()? beforeWrite,
  }) async {
    final (session, _) = await _openVerifiedWriteSession(guid, account);
    final before = await session._reservationLogs();
    final packagePage = await session._verifiedWritePage('service/package', acceptJson: false);
    final name = planName.trim();
    final refs = _packageRefs(guid, account, extractPackageOptions(packagePage));
    final matches = refs.entries.where((entry) => entry.key.name == name && entry.value == planRef);
    if (matches.length != 1) {
      throw const NetworkPackageWriteException(
        NetworkPackageWriteFailure.choiceUnavailable, '套餐已变更、不可选或无法唯一核对，请重新查看可选套餐。',
      );
    }
    final token = extractCsrfToken(packagePage).trim();
    if (token.isEmpty) {
      throw const NetworkServiceException('套餐页面缺少预约凭据，未发送预约。');
    }
    final state = await session._submitServiceFormOnce('service/doPackage', {
      'csrftoken': token,
      'serid': matches.single.key.id,
    }, beforeWrite: beforeWrite);
    if (state == 'fail' || state == 'error') {
      throw const NetworkPackageWriteException(
        NetworkPackageWriteFailure.rejected, '校园网服务拒绝了套餐预约。',
      );
    }
    try {
      final known = before.map(_packageLogIdentity).toSet();
      final newRecords = (await session._reservationLogs()).where((log) =>
          log.toPlan.trim() == name && log.changedAt != null &&
          const {'预约中', '已生效'}.contains(log.state.trim()) &&
          !known.contains(_packageLogIdentity(log))).toList();
      if (newRecords.length == 1) return newRecords.single;
    } on NetworkServiceException {
      // A failed read-back does not prove that the write failed.
    } on FormatException {
      // A malformed read-back is equally inconclusive.
    } on UnsupportedError {
      // Invalid numeric fields in a receipt must not be used as evidence.
    }
    throw const NetworkPackageWriteException(
      NetworkPackageWriteFailure.outcomeUnknown, '套餐预约结果未确认，请先查看套餐变更记录，不要重复提交。',
    );
  }

  static (DateTime?, DateTime?, String, String) _packageLogIdentity(NetworkPackageLog log) =>
      (log.changedAt, log.effectiveAt, log.fromPlan.trim(), log.toPlan.trim());

  Future<List<NetworkPackageLog>> _reservationLogs() async => _parsePackageLogs(
    _decodeJson(await _verifiedWritePage('service/packageLog', query: _serviceLogPage)),
  );

  Future<(NetworkServiceRemoteDataSource, String)> _openVerifiedWriteSession(
    String guid, String account,
  ) async {
    if (account.trim().isEmpty) {
      throw const NetworkServiceException('请先登录再办理校园网业务。');
    }
    // No shared session or automatic re-login between identity check and write.
    final session = NetworkServiceRemoteDataSource(_dio);
    await session.login(guid);
    final dashboard = await session._verifiedWritePage('dashboard', acceptJson: false);
    session._checkAccount(session._parseAccount(dashboard), account);
    return (session, dashboard);
  }

  Future<String?> _submitServiceFormOnce(
    String path,
    Map<String, dynamic> form, {
    void Function()? beforeWrite,
  }) async {
    beforeWrite?.call();
    try {
      final response = await _rawPost(path, form);
      if (!_isVerifiedWriteResponseOk(response)) return null;
      final state = networkMap(_decodeJson(response.data))['state'];
      return state is String ? state.trim().toLowerCase() : null;
    } on NetworkServiceException {
      // The server may have acted before the response was lost. Never retry.
      return null;
    }
  }

  Future<String> _verifiedWritePage(
    String path, {
    Map<String, dynamic>? query,
    bool acceptJson = true,
  }) async {
    final response = await _rawGet(path, query, acceptJson: acceptJson);
    if (!_isVerifiedWriteResponseOk(response)) {
      throw const NetworkServiceException('校园网会话或办理页面不可用。');
    }
    return response.data?.toString() ?? '';
  }

  bool _isVerifiedWriteResponseOk(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    return status >= 200 && status < 300 && !_isLoginPage(response);
  }

  /// 取消预约套餐。
  Future<NetworkActionResult> cancelPendingPackage(String guid) async {
    final token = extractAjaxCsrfToken(await _getHtml(guid, 'service/package'));
    final data = await _postForm(guid, 'service/undoPackage', <String, dynamic>{
      'ajaxCsrfToken': token,
    });
    return _actionResult(data, '已取消预约套餐');
  }

  /// Only explicit server acceptance is observable; do not try a password login.
  Future<void> changePasswordFor(
    String guid, String account, {
    required String oldPassword,
    required String newPassword,
    void Function()? beforeWrite,
  }) async {
    final problem = validateNetworkOldPassword(oldPassword) ??
        validateNetworkNewPassword(newPassword);
    if (problem != null) {
      throw NetworkPasswordWriteException(NetworkPasswordWriteFailure.invalidInput, problem);
    }
    final (session, _) = await _openVerifiedWriteSession(guid, account);
    final page = await session._verifiedWritePage('setting/changePassword', acceptJson: false);
    final token = extractCsrfToken(page).trim();
    if (token.isEmpty) {
      throw const NetworkServiceException('改密页面缺少办理凭据，未发送请求。');
    }
    final state = await session._submitServiceFormOnce('setting/changePasswordMethod', {
      'csrftoken': token,
      'oldPassword': oldPassword,
      'newPassword': newPassword,
      'confirmPassword': newPassword,
    }, beforeWrite: beforeWrite);
    if (state == 'success') return;
    if (state == 'error' || state == 'fail') {
      throw const NetworkPasswordWriteException(
        NetworkPasswordWriteFailure.rejected, '校园网服务拒绝了密码修改。',
      );
    }
    throw const NetworkPasswordWriteException(
      NetworkPasswordWriteFailure.outcomeUnknown,
      '上网密码修改结果未确认，请先通过校园网认证页面核对，不要重复提交。',
    );
  }

  /// 保存个人资料（`setting/updateUserSecurity`）。
  Future<NetworkActionResult> updateProfile(
    String guid, {
    required String phone,
    required String email,
    required String address,
    required String company,
    String checkCode = '',
    void Function()? beforeWrite,
  }) async {
    final token = extractCsrfToken(await _getHtml(guid, 'setting/personList'));
    if (token.isEmpty) {
      throw const NetworkServiceException('未获取到校园网资料更新校验码。');
    }
    final data = await _postForm(
      guid,
      'setting/updateUserSecurity',
      <String, dynamic>{
          'csrftoken': token,
          'checkCode': checkCode,
          'userCompany': company,
          'userPhone': phone,
          'userEmail': email,
          'userAddress': address,
      },
      beforeWrite: beforeWrite,
      retryAfterLogin: false,
    );
    final map = data is Map ? networkMap(data) : const <String, dynamic>{};
    final state = networkStr(map['state']).toLowerCase();
    if (state == 'success') {
      return NetworkActionResult(
        success: true,
        message: networkStr(map['message']).isEmpty
            ? '资料已保存'
            : networkStr(map['message']),
      );
    }
    if (state == 'error' || state == 'fail') {
      throw NetworkProfileWriteException(
        NetworkProfileWriteFailure.rejected,
        '校园网服务拒绝了资料更新。',
      );
    }
    throw const NetworkProfileWriteException(
      NetworkProfileWriteFailure.outcomeUnknown,
      '校园网资料更新结果未确认，请先核对，不要重复提交。',
    );
  }

  NetworkActionResult _actionResult(dynamic data, String okMessage) {
    if (data is Map) {
      final map = networkMap(data);
      final state = networkStr(map['state']).toLowerCase();
      if (state == 'fail' || state == 'error') {
        final message = networkStr(map['message']);
        final detail = networkStr(map['data']);
        return NetworkActionResult(
          success: false,
          message: message.isNotEmpty
              ? message
              : (detail.isNotEmpty ? detail : '操作失败'),
        );
      }
      if (state == 'success') {
        final message = networkStr(map['message']);
        return NetworkActionResult(
          success: true,
          message: message.isNotEmpty ? message : okMessage,
        );
      }
      // 没有 state 字段（如 tooffline / unbindmac 的纯文本或空响应）：按成功处理，
      // 具体成败由调用方「重新拉一次数据」核对（写后对账，与选课写操作同口径）。
      final text = networkStr(data).trim();
      if (text.isNotEmpty && !text.startsWith('{')) {
        return NetworkActionResult(success: true, message: text);
      }
      return NetworkActionResult(success: true, message: okMessage);
    }
    final text = networkStr(data).trim();
    if (text.isEmpty) {
      return NetworkActionResult(success: true, message: okMessage);
    }
    return NetworkActionResult(success: true, message: text);
  }

  // ---------- 工具 ----------

  Map<String, dynamic> _jsonOf(Response<dynamic> resp) {
    final data = resp.data;
    if (data is Map) return networkMap(data);
    if (data is String && data.isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return networkMap(decoded);
    }
    throw const NetworkServiceException('网络服务响应格式异常');
  }

  String _dioText(DioException e) {
    if (e.error is FormatException) return '服务响应格式异常';
    final status = e.response?.statusCode;
    if (status != null) return 'HTTP $status';
    return e.message ?? '网络请求失败';
  }

  /// `yyyy-MM-dd`（服务端日期参数口径）。
  static String formatDate(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  static final _userInitializer = RegExp(
    r'^\s*(?:'
    r'\(\s*function\s*\(\s*user\s*\)\s*\{\s*window\s*\.\s*user\s*=\s*user'
    r'|window\s*\.\s*user\s*=\s*\(\s*function\s*\(\s*user\s*\)\s*\{\s*return[ \t]+user'
    r')\s*(?:\|\|\s*\{\s*\})?\s*;?\s*\}\s*\)\s*\(\s*(\{.*\})\s*\)\s*;?\s*$',
    dotAll: true,
  );

  /// 从 `/dashboard` 的独立 `window.user` 初始化脚本中提取账号 JSON。
  static Map<String, dynamic>? extractUserJson(String html) {
    final document = html_parser.parse(html);
    final inertScripts = document.querySelectorAll('template script, noscript script').toSet();
    const scriptTypes = {'', 'text/javascript', 'application/javascript', 'module'};
    String? argument;
    for (final script in document.querySelectorAll('script:not([src])')) {
      final type = script.attributes['type']?.trim().toLowerCase() ?? '';
      if (!scriptTypes.contains(type) || inertScripts.contains(script)) continue;
      final match = _userInitializer.firstMatch(script.text);
      if (match == null) continue;
      if (argument != null) return null;
      argument = match.group(1);
    }
    if (argument == null) return null;
    try {
      final decoded = jsonDecode(argument);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// 抽 `var AJAXCSRFTOKEN = '…'`，兜底抽 `"ajaxCsrfToken=" + '…'`。
  static String extractAjaxCsrfToken(String html) {
    final direct = RegExp(r"AJAXCSRFTOKEN\s*=\s*'([^']+)'").firstMatch(html);
    if (direct != null) return direct.group(1)!;
    // 页面里写作 `"&ajaxCsrfToken=" + 'a29f1144-…'`（\x27 即单引号，避免与原始字符串引号冲突）。
    final inline = RegExp(
      r'ajaxCsrfToken="\s*\+\s*[\x27]([^\x27]+)[\x27]',
    ).firstMatch(html);
    if (inline != null) return inline.group(1)!;
    final hidden = RegExp(
      r'name="ajaxCsrfToken"\s+value="([^"]+)"',
    ).firstMatch(html);
    return hidden?.group(1) ?? '';
  }

  /// 抽隐藏域 `name="csrftoken" value="…"`（部分页面把 token 写在 `$.post` 参数里，
  /// 那种走 [extractAjaxCsrfToken]）。
  static String extractCsrfToken(String html) {
    final hidden = RegExp(
      r'name="csrftoken"\s+value="([^"]+)"',
    ).firstMatch(html);
    if (hidden != null) return hidden.group(1)!;
    final inline = RegExp(r"csrftoken:\s*'([^']+)'").firstMatch(html);
    return inline?.group(1) ?? extractAjaxCsrfToken(html);
  }

  /// 抽 `/service/package` 页的可选套餐卡片（`<a class="pick-card" data-package="2">`）。
  static List<NetworkPlan> extractPackageOptions(String html) {
    final plans = <NetworkPlan>[];
    final cardRe = RegExp(
      r'data-package="([^"]*)"[^>]*>(.*?)</a>',
      dotAll: true,
    );
    for (final match in cardRe.allMatches(html)) {
      final id = match.group(1)!.trim();
      if (id.isEmpty) continue;
      final text = match
          .group(2)!
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final name = _pickAfter(text, '套餐：') ?? text;
      final desc = _pickAfter(text, '描述：') ?? '';
      plans.add(
        NetworkPlan(id: id, name: name, description: desc, selectable: true),
      );
    }
    return plans;
  }

  /// 取标记词之后到下一个标记词之前的一段（页面文本形如
  /// `套餐： 包月（学生50元） 描述： 学生宿舍有线网络适用,账号不可多个在线.`）。
  static String? _pickAfter(String text, String label) {
    final index = text.indexOf(label);
    if (index < 0) return null;
    var rest = text.substring(index + label.length).trim();
    for (final other in const ['套餐：', '描述：']) {
      if (other == label) continue;
      final cut = rest.indexOf(other);
      if (cut >= 0) rest = rest.substring(0, cut).trim();
    }
    return rest.isEmpty ? null : rest;
  }
}
