import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';

/// 智慧江财小程序供电服务（wxcourse.jxufe.cn/electricity_charges）远程数据源。
///
/// 逆向自小程序包 wx70c0beda0bb7b021（智慧江财）内 sdjf/dfcz 页面：
/// - 宿舍级联目录：`/electricity_charges/room/find{Campus,Building,Floor,Room}List*`
///   （免鉴权，仅需 Referer）；
/// - 绑定：GET `/electricity_charges/room/bindUserRoom?username=<学号>&roomId=<房间id>`；
/// - 余额：GET `/electricity_charges/api/charges/findRoomBalance?username&roomId`，
///   仅对「已绑定该房间」的学号返回余额，其余返回
///   code -1「未绑定该房间！」/「房间信息不存在！」；
/// - 充值方式：POST `/electricity_charges/api/charges/findPayTypeList`；
///   校园卡支付使用 `/pay/cardPay`。微信支付需微信原生能力，当前 App 不支持。
///
/// 注意：`roomId` 是内部主键（如 6499），与展示用房间号
/// （roomManuCode，如 12464 / name 如 05602）不同，只能经由级联目录获得。
class ElectricityRemoteDataSource {
  final Dio _dio;

  ElectricityRemoteDataSource(this._dio);

  // ---------- 宿舍级联目录 ----------

  Future<List<RoomNode>> fetchCampusList() async {
    return _getDirectory('/electricity_charges/room/findCampusList', nameKey: 'campus');
  }

  Future<List<RoomNode>> fetchBuildings(int campusId) async {
    return _getDirectory(
      '/electricity_charges/room/findBuildingList',
      queryParameters: {'campusId': campusId},
    );
  }

  Future<List<RoomNode>> fetchFloors(int buildingId) async {
    return _getDirectory(
      '/electricity_charges/room/findFloorListByBuilding',
      queryParameters: {'buildingId': buildingId},
    );
  }

  Future<List<RoomNode>> fetchRooms(int floorId) async {
    return _getDirectory(
      '/electricity_charges/room/findRoomListByFloor',
      queryParameters: {'floorId': floorId},
      includeRoomCode: true,
    );
  }

  /// 一次性取某楼栋的全部房间：先列楼层，再并发拉取每层房间，
  /// 按楼层顺序聚合（供「平铺但按楼层分组」的 UI 使用）。
  Future<List<FloorGroup>> fetchRoomsGroupedByFloor(int buildingId) async {
    final floors = await fetchFloors(buildingId);
    final groups = await Future.wait(
      floors.map((floor) async {
        final rooms = await fetchRooms(floor.id);
        return FloorGroup(
          floorId: floor.id,
          floorName: floor.name,
          rooms: rooms,
        );
      }),
    );
    return groups;
  }

  // ---------- 绑定 ----------

  /// Resolve a full path; a room ID (or display number) alone cannot prove it
  /// belongs to any of the parents supplied by the caller.
  Future<RoomBindingRecord> resolveRoom({
    required int campusId,
    required int buildingId,
    required int floorId,
    required int roomId,
  }) async {
    RoomNode match(List<RoomNode> nodes, int id, String level) {
      final matches = nodes.where((node) => node.id == id).toList();
      if (matches.length != 1) {
        throw ElectricityRoomNotFoundException('目录中无法唯一确认$level ID $id。');
      }
      return matches.single;
    }

    final campus = match(await fetchCampusList(), campusId, '校区');
    final building = match(await fetchBuildings(campus.id), buildingId, '楼栋');
    final floor = match(await fetchFloors(building.id), floorId, '楼层');
    final room = match(await fetchRooms(floor.id), roomId, '房间');
    return RoomBindingRecord.fromNodes(
      campus: campus, building: building, floor: floor, room: room,
    );
  }

  /// 将 [username]（学号）绑定到 [roomId]（智慧江财内自选宿舍）。
  /// This GET changes server state. Never follow redirects or replay it.
  Future<void> bindRoom({
    required String username,
    required int roomId,
    void Function()? beforeSend,
  }) async {
    beforeSend?.call();
    final Response<Object?> response;
    try {
      response = await _dio.get<Object?>(
        '/electricity_charges/room/bindUserRoom',
        queryParameters: {'username': username, 'roomId': roomId},
        options: Options(
          followRedirects: false,
          validateStatus: rejectNon2xxStatus,
        ),
      );
    } on DioException {
      throw const ElectricityBindingUnconfirmedException();
    }
    final data = _asMap(response.data);
    if (data['code'] == 1) return;
    if (data['code'] == -1) {
      final message = data['message'];
      throw ElectricityApiException(
        -1, message is String && message.isNotEmpty ? message : '服务端拒绝绑定',
      );
    }
    throw const ElectricityBindingUnconfirmedException();
  }

  // ---------- 余额查询 ----------

  /// 查询 [username] 已绑定宿舍（[roomId]）的剩余电量。
  ///
  /// 服务端要求学号已绑定该房间；未绑定时抛
  /// [ElectricityApiException]（code -1「未绑定该房间！」）。
  ///
  /// [_get] 已解包 `{code,message,result}` 并返回 `result` 本体，
  /// 这里 `data` 直接就是 `{unit, roomNo, balance}`，勿再取 `result` 键。
  Future<ElectricityBalance> fetchBalance({
    required String username,
    required int roomId,
  }) async {
    final data = await _get(
      '/electricity_charges/api/charges/findRoomBalance',
      queryParameters: {'username': username, 'roomId': roomId},
    );
    if (data is! Map) {
      throw const ElectricityApiException(-1, '响应缺少电量数据');
    }
    return ElectricityBalance(
      roomNo: (data['roomNo'] ?? '').toString(),
      balance: (data['balance'] ?? '--').toString(),
      unit: (data['unit'] ?? 'kWh').toString(),
    );
  }

  /// 查询 [username] 在 [roomId] 的电费充值记录（按时间倒序，最多 [pageSize] 条）。
  ///
  /// 服务端接口必须用 form-urlencoded 提交（JSON 编码会报「房间信息不存在」）。
  /// 返回（记录列表, 总条数）。
  Future<(List<ChargingRecord>, int)> fetchChargingRecords({
    required String username,
    required int roomId,
    int pageNum = 1,
    int pageSize = defaultElectricityChargingRecordsPageSize,
  }) async {
    final response = await _dio.post(
      '/electricity_charges/api/charges/findRoomChargesRecord',
      data: FormData.fromMap({
        'username': username,
        'roomId': roomId,
        'pageNum': pageNum,
        'pageSize': pageSize,
      }),
    );
    final result = _unwrap(response.data);
    final list = result is Map ? result['data'] : null;
    final allCount = result is Map ? result['allCount'] : null;
    if (list is! List) {
      if (list == null && allCount == 0) return (const <ChargingRecord>[], 0);
      throw const FormatException('缺少电费充值记录列表');
    }
    final records = <ChargingRecord>[];
    for (final item in list) {
      if (item is! Map) throw const FormatException('电费充值记录格式异常');
      final money = item['money'];
      final cents = money is num ? money.toDouble() : double.tryParse('$money');
      if (cents == null || !cents.isFinite) {
        throw const FormatException('电费充值金额格式异常');
      }
      final payType = item['payTypeName'];
      final remark = item['remark'];
      records.add(ChargingRecord(
        amountYuan: cents / 100,
        payTypeName: payType is String ? payType : '',
        remark: remark is String ? remark : '',
        paidAt: _parseUtcTime(item['createTime']),
      ));
    }
    return (records, allCount is num ? allCount.toInt() : records.length);
  }

  static DateTime? _parseUtcTime(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  // ---------- 充值 ----------

  static const String electricityAppId = '1627615107114';
  static const String _checkAppAuthUrl =
      'https://wxcourse.jxufe.edu.cn/platForm/api/littleProgram/application/checkAppAuth';

  /// 使用已保存的平台 GUID 换取小程序侧充值身份。
  ///
  /// `openId` 是 base64 形式，含 `+` 时不能从 `queryParameters` 读取，
  /// 因为其 form 解码语义会把加号改为空格。
  Future<ElectricityRechargeIdentity> fetchRechargeIdentity(String guid) async {
    final trimmed = guid.trim();
    if (trimmed.isEmpty) {
      throw const ElectricityApiException(-1, '未配置微信平台标识（GUID）');
    }
    final response = await _dio.get<dynamic>(
      _checkAppAuthUrl,
      queryParameters: {'appid': electricityAppId, 'platformUsername': trimmed},
    );
    final data = _asMap(response.data);
    final code = data['code'];
    if (code != 200 && code != '200') {
      throw ElectricityApiException(
        code is num ? code.toInt() : -1,
        data['message']?.toString() ?? '平台身份验证失败',
      );
    }
    final result = data['result'];
    if (result is! Map) {
      throw const ElectricityApiException(-1, '平台身份验证失败：响应缺少身份信息');
    }
    final userId = result['username']?.toString() ?? '';
    final pageUrl = result['pageUrl']?.toString() ?? '';
    final rawQuery = Uri.tryParse(pageUrl)?.query ?? '';
    final match = RegExp(r'(?:^|&)openId=([^&]*)').firstMatch(rawQuery);
    final openId = match == null ? '' : Uri.decodeComponent(match.group(1)!);
    if (userId.isEmpty || openId.isEmpty) {
      throw const ElectricityApiException(-1, '平台身份验证失败：缺少充值凭据');
    }
    return ElectricityRechargeIdentity(userId: userId, openId: openId);
  }

  /// 将平台加密 userId 解码为供电服务的实际账号。
  ///
  /// dfcz_new 会用加密 userId 查询 `/1585799510593/pay/account`，再用响应中的
  /// username 查询绑定房间。App 必须沿用同一账号来源。
  Future<String> fetchRechargeAccount(
    ElectricityRechargeIdentity identity,
  ) async {
    final response = await _dio.post<dynamic>(
      '/1585799510593/pay/account',
      data: {'username': identity.userId},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = _asMap(response.data);
    final code = data['code']?.toString() ?? '';
    if (response.statusCode != 200 || code != 'E00') {
      final message = data['message']?.toString().trim() ?? '';
      throw ElectricityApiException(
        -1,
        message.isNotEmpty ? message : '电费服务未能识别当前用户（$code）',
      );
    }
    final account = data['username']?.toString().trim() ?? '';
    if (account.isEmpty) {
      throw const ElectricityApiException(-1, '电费服务未返回用户账号');
    }
    return account;
  }

  /// 查询当前账号在充值服务中的绑定房间。
  ///
  /// 该接口返回的房间 id 才是充值与充值记录接口使用的 id；本地目录节点 id
  /// 只用于选房/余额查询，二者不可直接假定相同。
  Future<ElectricityBoundRechargeRoom> fetchBoundRechargeRoom({
    required String username,
    required ElectricityRechargeIdentity identity,
  }) async {
    final response = await _dio.get<dynamic>(
      '/electricity_charges/room/findUserBindedRoom',
      queryParameters: {
        'username': username.trim(),
        'userId': identity.userId,
      },
    );
    final data = _asMap(response.data);
    if (response.statusCode != 200 || !_isTruthy(data['success'])) {
      final message = data['message']?.toString().trim() ?? '';
      throw ElectricityApiException(
        data['code'] is num ? (data['code'] as num).toInt() : -1,
        message.isNotEmpty ? message : '充值服务未能获取用户绑定信息',
      );
    }
    final result = data['result'];
    if (result is! Map) {
      throw const ElectricityApiException(-1, '充值服务未返回绑定房间信息');
    }
    final id = result['id'];
    final roomId = id is num ? id.toInt() : int.tryParse(id?.toString() ?? '');
    if (roomId == null || roomId <= 0) {
      throw const ElectricityApiException(-1, '充值服务返回的房间编号无效');
    }
    final minRaw = result['min_money'];
    final minAmount = minRaw is num
        ? minRaw.toDouble()
        : double.tryParse(minRaw?.toString() ?? '') ?? 0.01;
    final longName = result['longName']?.toString().trim() ?? '';
    return ElectricityBoundRechargeRoom(
      id: roomId,
      displayName: longName,
      minAmount: minAmount.isFinite && minAmount > 0 ? minAmount : 0.01,
    );
  }

  /// 动态读取电费充值方式（只读，不会创建订单）。
  Future<List<ElectricityPayType>> fetchRechargeTypes() async {
    final response = await _dio.post<dynamic>(
      '/electricity_charges/api/charges/findPayTypeList',
      data: const <String, Object?>{},
    );
    if (response.statusCode != 200) {
      throw const ElectricityApiException(-1, '校方未返回有效的电费支付渠道');
    }
    if (response.data is! Map) {
      throw const FormatException('电费支付渠道响应不是对象');
    }
    final result = _unwrap(response.data);
    if (result is! List) {
      throw const FormatException('电费支付渠道响应缺少列表');
    }
    final types = <ElectricityPayType>[];
    for (final item in result) {
      // 不可跳过坏条目后再判断校园卡是否唯一。
      if (item is! Map) throw const FormatException('无效的电费支付渠道条目');
      final key = item['dictKey'];
      final path = item['dictValue'];
      final name = item['memo'] ?? item['desc'] ?? key;
      if (key is! String || key.trim().isEmpty ||
          path is! String || path.trim().isEmpty || name is! String) {
        throw const FormatException('无效的电费支付渠道条目');
      }
      types.add(ElectricityPayType(key: key, path: path, name: name));
    }
    return types;
  }

  /// 校园卡通道为服务端直接提交，页面必须在调用前明确二次确认。
  ///
  /// 返回服务端备注（可能为空）；只在 HTTP 200、success 为真、code != -1
  /// 且结果可解析时视为请求成功。没有在本地记录身份凭据。
  Future<String?> payByCampusCard({
    required ElectricityRechargeIdentity identity,
    required int roomId,
    required double amount,
    required ElectricityPayType payType,
    void Function()? beforeSubmit,
  }) async {
    if (payType.key != 'card') {
      throw const ElectricityApiException(-1, '当前仅支持校园卡充值通道');
    }
    if (!payType.isCampusCardDebit) {
      throw const ElectricityApiException(-1, '充值方式地址无效');
    }
    final uri = Uri.https('wxcourse.jxufe.cn', '/electricity_charges/pay/cardPay');
    beforeSubmit?.call();
    final Response<dynamic> response;
    try {
      response = await _dio.postUri<dynamic>(
        uri,
        options: Options(followRedirects: false),
        data: {
          'username': identity.userId,
          'openId': identity.openId,
          'roomId': roomId,
          'money': amount.toStringAsFixed(2),
        },
      );
    } on DioException {
      throw const ElectricityRechargeOutcomeUnknownException();
    }
    final data = _asMap(response.data);
    if (response.statusCode != 200 ||
        data.isEmpty ||
        data['code'] == -1 ||
        data['code'] == '-1' ||
        !_isTruthy(data['success'])) {
      throw const ElectricityRechargeOutcomeUnknownException();
    }
    final rawResult = data['result'];
    final result = rawResult is String ? _decodeJsonMap(rawResult) : rawResult;
    if (result is! Map) {
      throw const ElectricityRechargeOutcomeUnknownException();
    }
    final remark = result['remark']?.toString().trim() ?? '';
    return remark.isEmpty ? null : remark;
  }

  // ---------- 内部 ----------

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    if (value is String) return _decodeJsonMap(value);
    return const {};
  }

  Map<String, dynamic> _decodeJsonMap(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      // Fall through to an empty map; callers report a friendly API error.
    }
    return const {};
  }

  bool _isTruthy(Object? value) => switch (value) {
    null => false,
    false => false,
    0 => false,
    '' => false,
    _ => true,
  };

  Future<List<RoomNode>> _getDirectory(
    String path, {
    Map<String, Object>? queryParameters,
    String nameKey = 'name',
    bool includeRoomCode = false,
  }) async {
    final response = await _dio.get(path, queryParameters: queryParameters);
    final data = response.data;
    if (response.statusCode != 200 || data is! Map || data['code'] is! num) {
      throw const ElectricityDirectoryResponseException();
    }
    final result = _unwrap(data);
    if (result is! List) throw const ElectricityDirectoryResponseException();
    final nodes = <RoomNode>[];
    for (final item in result) {
      if (item is! Map) throw const ElectricityDirectoryResponseException();
      final id = item['id'];
      final name = item[nameKey];
      if (id is! num || !id.isFinite || id <= 0 || id != id.toInt() ||
          name is! String || name.trim().isEmpty) {
        throw const ElectricityDirectoryResponseException();
      }
      final code = includeRoomCode ? item['roomManuCode'] : null;
      nodes.add(RoomNode(
        id: id.toInt(), name: name,
        code: code is String && code.isNotEmpty ? code : null,
      ));
    }
    return nodes;
  }

  /// 发起 GET 并解包 `{code, message, success, result}`。
  ///
  /// code != 1 时抛 [ElectricityApiException]（message 可能为
  /// 「未绑定该房间！」等业务提示，UI 原样展示）。
  Future<Object?> _get(
    String path, {
    Map<String, Object>? queryParameters,
  }) async {
    final response = await _dio.get(path, queryParameters: queryParameters);
    return _unwrap(response.data);
  }

  /// 解包 `{code, message, success, result}`；code != 1 抛
  /// [ElectricityApiException]（message 原样给 UI）。
  Object? _unwrap(Object? data) {
    if (data is! Map) {
      throw const ElectricityApiException(-1, '服务响应异常，请稍后重试');
    }
    final code = data['code'];
    if (code is! num || code.toInt() != 1) {
      final message = data['message'];
      throw ElectricityApiException(
        code is num ? code.toInt() : -1,
        message is String && message.isNotEmpty ? message : '查询失败，请稍后重试',
      );
    }
    return data['result'];
  }
}
