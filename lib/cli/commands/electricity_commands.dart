/// 电费类命令：`electricity`（宿舍剩余电量 + 可选充值记录）。
///
/// 数据链路与 GUI 的电费页**同一条**：`ElectricityRemoteDataSource`（内核给）
/// + 「学号 → 已绑定宿舍」的本地记忆（`electricityBinding` box，key = 学号）。
///
/// 本地选房、线上绑定、校园卡支付是独立操作。
library;

import 'package:dio/dio.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_balance_application_service.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_recharge_application.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';

/// `sjxufe electricity` —— 宿舍剩余电量（可带充值记录）。
class ElectricityCommand extends CliCommand {
  ElectricityCommand({this.allowCacheFallback = false});

  /// The dashboard displays usable cached data beside a refresh warning.
  /// The standalone command retains its online error/exit-code contract.
  final bool allowCacheFallback;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest.firstOrNull) {
    null || 'binding' => CliCachedMode.readOnly,
    'select' || 'bind' || 'campus-card' => CliCachedMode.writes,
    _ => CliCachedMode.unavailable,
  };

  @override
  String get name => 'electricity';

  @override
  String get summary => '宿舍电量、充值记录与校园卡充值、房间目录与绑定';

  @override
  String get usage =>
      'sjxufe electricity [--records] [--record-count 5] [--cached]\n'
      '  --records          同时返回最近充值记录\n'
      '  --record-count N   记录条数（默认 5）\n'
      '  --cached           只读首页共用的 24 小时余额快照\n'
      'sjxufe electricity campuses | buildings [CAMPUS_ID] | floors BUILDING_ID | rooms FLOOR_ID\n'
      '  buildings 省略校区时，优先本账号记住房间的校区，其次「我的校区」\n'
      'sjxufe electricity building-rooms BUILDING_ID  # 按楼层列出整栋楼房间\n'
      'sjxufe electricity binding [--cached]  # 查看本地记忆\n'
      'sjxufe electricity screen  # 按电费详情页规则读取实际房间的电量和最近充值记录\n'
      'sjxufe electricity records [--recharge-room] [--page N] [--record-count 20]  # 独立查充值记录\n'
      'sjxufe electricity recharge-options  # 查看线上绑定房间及充值条件，不扣款\n'
      'sjxufe electricity recharge-preview ROOM_ID --amount YUAN  # 核对扣款目标和金额，不扣款\n'
      'sjxufe electricity campus-card ROOM_ID --amount YUAN --force  # 校园卡直接扣款\n'
      'sjxufe electricity check (ROOM_ID | --recharge-room)  # 查询指定或校方充值房间电量，不修改绑定\n'
      'sjxufe electricity select CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID  # 仅记在本机\n'
      'sjxufe electricity bind CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID --force  # 修改线上绑定';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.isNotEmpty) {
      switch (args.first) {
        case 'campuses':
        case 'buildings':
        case 'floors':
        case 'rooms':
          return _directory(ctx, args);
        case 'building-rooms':
          if (args.length != 2) throw CliUsageException(usage);
          return _buildingRooms(ctx, _id(args[1]));
        case 'binding':
          if (args.length != 1) throw CliUsageException(usage);
          final room = await _rememberedRoom(ctx, await ctx.ensureAccount());
          return CliCommandResult({
            'room': _roomData(room),
            'scope': 'local',
          }, meta: {'source': 'local'}, human: '本机记忆：${room.display}');
        case 'check':
          return _checkRoom(ctx);
        case 'screen':
          if (args.length != 1) throw CliUsageException(usage);
          return _screen(ctx);
        case 'recharge-options':
          if (args.length != 1) throw CliUsageException(usage);
          return _rechargeOptions(ctx);
        case 'records':
          if (args.length != 1) throw CliUsageException(usage);
          return _records(ctx);
        case 'recharge-preview':
          return _campusCard(ctx, preview: true);
        case 'campus-card':
          return _campusCard(ctx);
        case 'select':
        case 'bind':
          return _chooseRoom(ctx, args);
        default:
          throw CliUsageException(usage);
      }
    }

    final includeRecords = ctx.options.boolOf('records');
    final pageSize = includeRecords ? _recordCount(ctx.options, fallback: 5) : null;
    final account = await ctx.ensureAccount();
    final binding = await _rememberedRoom(ctx, account);

    ElectricityBalanceReading? reading;
    CliException? refreshError;
    Future<ElectricityBalanceReading?> cachedReading() async {
      final snapshot = await ctx.kernel.cachedElectricityBalance(account, binding.roomId);
      if (snapshot == null) return null;
      final value = snapshot.value;
      return (
        balance: ElectricityBalance(roomNo: value.roomNo, balance: value.balance, unit: value.unit),
        savedAt: snapshot.savedAt,
        balanceChange: null,
      );
    }
    if (ctx.offline) {
      reading = await cachedReading();
      if (reading == null) {
        throw CliException(
          CliErrorCode.cacheMiss,
          '本机没有这个账号与宿舍绑定对应的电量快照。',
          hint: '去掉 --cached 联网查询一次。',
        );
      }
    } else {
      try {
        reading = await ctx.kernel.refreshElectricityBalanceReading(account, binding);
      } catch (error) {
        if (error is ElectricityApiException) {
          refreshError = CliException(
            CliErrorCode.unavailable,
            '查电量失败：${error.message}（服务端 code=${error.code}）',
            hint: '确认账号与宿舍后，可用 electricity bind --force 或在 App 里重新绑定。',
          );
        } else if (allowCacheFallback && (error is DioException || error is FormatException)) {
          refreshError = CliException(CliErrorCode.network, '电费服务未能返回可用余额。');
        } else {
          rethrow;
        }
        if (!allowCacheFallback) throw refreshError;
        reading = await cachedReading();
        if (reading == null) throw refreshError;
      }
    }

    final balance = reading.balance;
    final balanceChangeText = electricityBalanceChangeText(reading.balanceChange, balance.unit);
    final statusNote = refreshError != null ? '更新失败，当前显示缓存电量' : balanceChangeText;

    final history = pageSize == null ? null : await _recentChargingRecords(
      ctx, account: account, roomId: binding.roomId, pageSize: pageSize,
    );

    final data = <String, Object?>{
      'room': {
        'display': binding.display,
        'campus': binding.campusName,
        'building': binding.buildingName,
        'floor': binding.floorName,
        'room': binding.roomName,
        'roomId': binding.roomId,
      },
      'balance': _balanceData(balance),
      'balanceChange': reading.balanceChange,
      'balanceChangeText': balanceChangeText,
      if (history != null) ...history.data,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': ctx.offline || refreshError != null ? 'cache' : 'network',
        'fetchedAt': reading.savedAt.toIso8601String(),
        if (refreshError != null) 'refreshError': {
          'code': refreshError.code.wire,
          'message': refreshError.message,
        },
      },
      human: '${binding.display}：${balance.balance} ${balance.unit}'
          '${statusNote == null ? '' : '（$statusNote）'}'
          '${history == null ? '' : '\n${history.human}'}',
    );
  }

  Future<CliCommandResult> _screen(CliRunContext ctx) async {
    if (ctx.options.flags.keys.any((key) => !const {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose',
    }.contains(key))) {
      throw CliUsageException(usage);
    }
    final account = await ctx.ensureAccount();
    final guid = await ctx.kernel.platformGuid();
    if (guid != null && await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '本机没有保存这个账号。');
    }
    final room = await _readRechargeLookup(() async {
      final recharge = guid == null ? null : await ctx.kernel
          .electricityRechargeApplication().openAccount(guid, expectedAccount: account);
      return ctx.kernel.electricityScreenRoom(account, recharge: recharge);
    });
    if (room == null) throw _noRememberedRoom();
    final balance = await _readRemote(() => ctx.kernel.electricityDataSource.fetchBalance(
      username: account, roomId: room.roomId,
    ));
    final history = await _recentChargingRecords(ctx, account: account, roomId: room.roomId);
    final rechargeRoom = room.rechargeRoom;
    final label = rechargeRoom?.displayName ?? room.remembered.display;
    return CliCommandResult({
      'rememberedRoom': _roomData(room.remembered),
      'roomId': room.roomId,
      'roomSource': rechargeRoom == null ? 'local' : 'recharge',
      if (rechargeRoom != null) 'roomDisplayName': rechargeRoom.displayName,
      'balance': _balanceData(balance),
      ...history.data,
    }, meta: {'source': 'network'},
      human: '$label（${room.roomId}）：${balance.balance} ${balance.unit}\n${history.human}',
    );
  }

  Future<CliCommandResult> _checkRoom(CliRunContext ctx) async {
    final options = ctx.options;
    final rechargeRoom = options.boolOf('recharge-room');
    final args = options.rest;
    if (args.length != (rechargeRoom ? 1 : 2)) throw CliUsageException(usage);
    final explicitRoomId = rechargeRoom ? null : _id(args[1]);
    final (account, roomId) = rechargeRoom
        ? await _verifiedRechargeRoom(ctx)
        : (await ctx.ensureAccount(), explicitRoomId!);
    final balance = await _readRemote(() => ctx.kernel.electricityDataSource.fetchBalance(
      username: account, roomId: roomId,
    ));
    return CliCommandResult({
      'roomId': roomId,
      if (rechargeRoom) 'roomSource': 'recharge',
      'balance': _balanceData(balance),
    }, meta: {'source': 'network'}, human: '${balance.balance} ${balance.unit}');
  }

  Future<(String, int)> _verifiedRechargeRoom(CliRunContext ctx) async {
    final (account, guid) = await _rechargeCredentials(ctx);
    return _readRechargeLookup(() async {
      final recharge = await ctx.kernel.electricityRechargeApplication()
          .openAccount(guid, expectedAccount: account);
      return (account, (await recharge.boundRoom()).id);
    });
  }

  Future<T> _readRechargeLookup<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on ElectricityRechargeAccountMismatchException catch (error) {
      throw CliException(CliErrorCode.auth, error.message);
    } on ElectricityApiException {
      throw CliException(CliErrorCode.unavailable, '无法核验校方充值绑定房间。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接电费充值服务。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费充值服务响应。');
    } on ArgumentError {
      throw CliException(CliErrorCode.network, '无法解析电费充值服务响应。');
    }
  }

  Future<CliCommandResult> _records(CliRunContext ctx) async {
    final options = ctx.options;
    if (options.flags.keys.any((key) => !const {
      'recharge-room', 'page', 'record-count', 'account', 'data-dir',
      'assets-dir', 'timeout', 'json', 'human', 'verbose',
    }.contains(key))) {
      throw CliUsageException(usage);
    }
    final page = options.has('page') ? options.intOpt('page') : 1;
    if (page == null || page < 1) throw CliUsageException('--page 必须是正整数。');
    final pageSize = _recordCount(options, fallback: defaultElectricityChargingRecordsPageSize);
    final rechargeRoom = options.boolOf('recharge-room');
    final (account, roomId) = rechargeRoom
        ? await _verifiedRechargeRoom(ctx)
        : await _localRoom(ctx);
    final (records, total) = await _readChargingRecords(
      ctx, account: account, roomId: roomId, page: page, pageSize: pageSize,
    );
    return CliCommandResult({
      'roomId': roomId,
      'roomSource': rechargeRoom ? 'recharge' : 'local',
      'page': page,
      'pageSize': pageSize,
      'total': total,
      'records': records,
    }, meta: {'source': 'network'}, human: _recordsText(records));
  }

  Future<(String, int)> _localRoom(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    return (account, (await _rememberedRoom(ctx, account)).roomId);
  }

  int _recordCount(CliOptions options, {required int fallback}) {
    final count = options.has('record-count') ? options.intOpt('record-count') : fallback;
    if (count == null || count < 1 || count > 100) {
      throw CliUsageException('--record-count 必须是 1 至 100 的整数。');
    }
    return count;
  }

  Future<({Map<String, Object?> data, String human})> _recentChargingRecords(
    CliRunContext ctx, {
    required String account,
    required int roomId,
    int pageSize = defaultElectricityChargingRecordsPageSize,
  }) async {
    List<Map<String, Object?>>? records;
    int? total;
    CliException? error;
    if (!ctx.offline) {
      try {
        (records, total) = await _readChargingRecords(
          ctx, account: account, roomId: roomId, page: 1, pageSize: pageSize,
        );
      } on CliException catch (e) {
        // Keep the balance, but never claim the recharge history is empty.
        error = e;
      }
    }
    return (data: {
      'records': records,
      'recordsTotal': total,
      'recordsStatus': ctx.offline ? 'unavailable_offline' : error == null ? 'ok' : 'error',
      if (error != null) 'recordsError': {
        'code': error.code.wire, 'message': error.message,
      },
    }, human: _recordsText(records));
  }

  Future<(List<Map<String, Object?>>, int)> _readChargingRecords(
    CliRunContext ctx, {
    required String account,
    required int roomId,
    required int page,
    required int pageSize,
  }) async {
    try {
      final (list, total) = await ctx.kernel.electricityDataSource.fetchChargingRecords(
        username: account, roomId: roomId, pageNum: page, pageSize: pageSize,
      );
      return ([for (final record in list.take(pageSize)) {
        'amountYuan': record.amountYuan,
        'payType': record.payTypeName,
        'remark': record.remark,
        'paidAt': record.paidAt?.toIso8601String(),
      }], total);
    } on ElectricityApiException {
      throw CliException(CliErrorCode.unavailable, '校方未返回可用的电费充值记录。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接电费充值记录服务。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费充值记录。');
    }
  }

  String _recordsText(List<Map<String, Object?>>? records) => switch (records) {
    null => '充值记录未取得',
    [] => '本页没有充值记录',
    _ => '充值记录：${records.map((record) => '${record['paidAt'] ?? ''} ${record['amountYuan']} 元'.trim()).join('；')}',
  };

  Future<CliCommandResult> _campusCard(CliRunContext ctx, {bool preview = false}) async {
    final opts = ctx.options;
    final amountInput = opts.opt('amount');
    if (opts.rest.length != 2 || amountInput == null) throw CliUsageException(usage);
    if (!preview && !opts.boolOf('force')) {
      throw CliUsageException('校园卡扣款须显式指定 --force。');
    }
    final roomId = _id(opts.rest[1]);
    final amount = electricityParseAmount(amountInput);
    if (amount == null) throw CliUsageException(electricityRechargeAmountError(amountInput)!);
    final (account, guid) = await _rechargeCredentials(ctx);
    final application = ctx.kernel.electricityRechargeApplication();
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown, const ElectricityRechargeOutcomeUnknownException().message,
    );
    try {
      final recharge = await application.openAccount(guid, expectedAccount: account);
      final room = await recharge.boundRoom();
      if (room.id != roomId) {
        throw CliException(CliErrorCode.unavailable, '指定房间与校方充值绑定不一致。',
          hint: '先用 electricity recharge-options 核对校方充值房间编号。');
      }
      final amountError = electricityRechargeAmountError(amountInput, minAmount: room.minAmount);
      if (amountError != null) throw CliUsageException(amountError);
      final methods = await application.availablePayTypes();
      if (methods.length != 1 || !methods.single.isCampusCardDebit) {
        throw CliException(CliErrorCode.unavailable, '校方未提供唯一可用的校园卡充值渠道。');
      }
      final method = methods.single;
      if (preview) {
        return CliCommandResult({
          'room': {'roomId': room.id, 'displayName': room.displayName},
          'amountYuan': amount,
          'method': {'key': method.key, 'label': method.name},
          'paymentSubmitted': false,
        }, meta: {'source': 'school'},
          human: '房间 ${room.displayName}（${room.id}）：拟从校园卡扣 ${electricityAmountText(amount)} 元；未提交扣款。');
      }
      await recharge.payByCampusCard(room, ElectricityRechargeRequest(
        amount: amount, payType: method,
      ), beforeSubmit: () => ctx.beginRemoteWrite(uncertain));
      ctx.endRemoteWrite();
      return CliCommandResult({
        'roomId': room.id,
        'amountYuan': amount,
        'paymentStatus': 'accepted',
      }, meta: {'source': 'school'}, human: '校方已确认受理校园卡充值，电费到账可能延迟。');
    } on ElectricityRechargeOutcomeUnknownException {
      throw uncertain;
    } on ElectricityRechargeAccountMismatchException catch (error) {
      throw CliException(CliErrorCode.auth, error.message);
    } on ElectricityApiException {
      throw CliException(CliErrorCode.unavailable, '未能核验充值账号、房间或支付渠道，未提交扣款。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接电费充值服务，未提交扣款。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费充值预检响应，未提交扣款。');
    } on ArgumentError {
      throw CliException(CliErrorCode.network, '无法解析电费充值预检响应，未提交扣款。');
    }
  }

  Future<(String, String)> _rechargeCredentials(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    if (await ctx.kernel.savedAccount(account) == null) {
      throw CliException(CliErrorCode.notLoggedIn, '本机没有保存这个账号。');
    }
    final guid = (await ctx.kernel.platformGuid())?.trim();
    if (guid == null || guid.isEmpty) {
      throw CliException(CliErrorCode.unavailable, '未配置微信平台标识（GUID）。',
        hint: '先在 App 中完成平台标识配置。');
    }
    return (account, guid);
  }

  Future<CliCommandResult> _rechargeOptions(CliRunContext ctx) async {
    final (account, guid) = await _rechargeCredentials(ctx);
    final application = ctx.kernel.electricityRechargeApplication();
    try {
      final recharge = await application.openAccount(guid, expectedAccount: account);
      final room = await recharge.boundRoom();
      final methods = await application.availablePayTypes();
      final minAmount = room.minAmount < kElectricityRechargeMinAmount
          ? kElectricityRechargeMinAmount : room.minAmount;
      final labels = methods.isEmpty ? '暂无可用方式' : methods.map((m) => m.name).join('、');
      return CliCommandResult({
        'room': {'roomId': room.id, 'displayName': room.displayName},
        'minAmountYuan': minAmount,
        'maxAmountYuan': kElectricityRechargeMaxAmount,
        'quickAmountsYuan': kElectricityRechargeQuickAmounts,
        'methods': [for (final method in methods) {'key': method.key, 'label': method.name}],
      }, meta: {'source': 'network'}, human: '校方绑定房间：${room.displayName}（${room.id}）：${electricityAmountText(minAmount)}–${electricityAmountText(kElectricityRechargeMaxAmount)} 元；$labels');
    } on ElectricityRechargeAccountMismatchException {
      throw CliException(CliErrorCode.unavailable, '当前微信平台标识与所选账号不一致。',
        hint: '在 App 中核对账号与平台标识。');
    } on ElectricityApiException {
      throw CliException(CliErrorCode.unavailable, '校方未返回可用的充值选项。',
        hint: '在 App 电费页核对平台标识和已绑定宿舍。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接电费充值服务。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费充值服务响应。');
    } on ArgumentError {
      // Uri.decodeComponent can reject a malformed percent-encoded openId.
      throw CliException(CliErrorCode.network, '无法解析电费充值服务响应。');
    }
  }

  Future<RoomBindingRecord> _rememberedRoom(CliRunContext ctx, String account) async {
    final binding = await ctx.kernel.electricityBinding(account);
    if (binding != null) return binding;
    throw _noRememberedRoom();
  }

  CliException _noRememberedRoom() => CliException(
    CliErrorCode.unavailable,
    '本机没有这个账号的电费房间绑定。',
    hint: '用 electricity select 记住房间，或在 App 的「电费」页选房。',
  );

  Future<CliCommandResult> _directory(CliRunContext ctx, List<String> args) async {
    final action = args.first;
    final valid = switch (action) {
      'campuses' => args.length == 1,
      'buildings' => args.length <= 2,
      _ => args.length == 2,
    };
    if (!valid) {
      throw CliUsageException(usage);
    }
    final id = args.length == 2
        ? _id(args[1])
        : action == 'buildings' ? await _defaultElectricityCampus(ctx) : null;
    final source = ctx.kernel.electricityDataSource;
    final nodes = await _readRemote(() => switch (action) {
      'campuses' => source.fetchCampusList(),
      'buildings' => source.fetchBuildings(id!),
      'floors' => source.fetchFloors(id!),
      _ => source.fetchRooms(id!),
    });
    return CliCommandResult({
      if (action == 'buildings') 'campusId': id,
      action: [for (final node in nodes) _directoryNode(node)],
    }, meta: {'source': 'network'}, human: nodes.isEmpty
        ? '没有目录条目'
        : nodes.map((node) => '${node.id}\t${node.label}').join('\n'));
  }

  Future<int> _defaultElectricityCampus(CliRunContext ctx) async {
    final account = await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account'));
    final remembered = await ctx.kernel.electricityBinding(account);
    final preference = await ctx.kernel.myCampusPreference();
    final id = resolveElectricityCampusId(
      boundCampusId: remembered?.campusId,
      mine: preference.campus,
    );
    if (id == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '没有可预选的电费校区。',
        hint: '先用 electricity campuses 查询支持的校区，再显式传入 CAMPUS_ID。',
      );
    }
    return id;
  }

  Future<CliCommandResult> _buildingRooms(CliRunContext ctx, int buildingId) async {
    final floors = await _readRemote(
      () => ctx.kernel.electricityDataSource.fetchRoomsGroupedByFloor(buildingId),
    );
    final roomCount = floors.fold<int>(0, (count, floor) => count + floor.rooms.length);
    return CliCommandResult({
      'buildingId': buildingId,
      'roomCount': roomCount,
      'floors': [for (final floor in floors) {
        'id': floor.floorId,
        'name': floor.floorName,
        'rooms': [for (final room in floor.rooms) _directoryNode(room)],
      }],
    }, meta: {'source': 'network'}, human: floors.isEmpty
        ? '没有楼层目录条目'
        : [
            '楼栋 $buildingId：${floors.length} 个楼层，$roomCount 间房',
            for (final floor in floors) ...[
              '${floor.floorId}\t${floor.floorName}',
              for (final room in floor.rooms) '  ${room.id}\t${room.label}',
            ],
          ].join('\n'));
  }

  Map<String, Object?> _directoryNode(RoomNode node) => {
    'id': node.id,
    'name': node.name,
    'code': ?node.code,
  };

  Future<CliCommandResult> _chooseRoom(CliRunContext ctx, List<String> args) async {
    final bind = args.first == 'bind';
    if (args.length != 5) throw CliUsageException(usage);
    final ids = args.skip(1).map(_id).toList();
    if (bind && !ctx.options.boolOf('force')) {
      throw CliUsageException('线上绑定会更改校方记录；确认本人的账号与目标房间后加 --force。');
    }
    final account = await ctx.ensureAccount();
    if (!(await ctx.kernel.accounts()).any((saved) => saved.cardNumber == account)) {
      throw CliException(CliErrorCode.notLoggedIn, '本机没有保存这个账号。');
    }
    ctx.ensureActive();
    final source = ctx.kernel.electricityDataSource;
    final RoomBindingRecord room;
    try {
      room = await _readRemote(() => source.resolveRoom(
        campusId: ids[0], buildingId: ids[1], floorId: ids[2], roomId: ids[3],
      ));
    } on ElectricityRoomNotFoundException catch (error) {
      throw CliUsageException(error.message);
    }
    if (bind) {
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '未收到明确的绑定结果，本机宿舍记忆未更新。',
        hint: '先用 electricity check ${room.roomId} 核对目标房间，再决定是否重试。',
      );
      try {
        await ctx.kernel.bindElectricityRoom(
          account, room.roomId, source: source,
          beforeSend: () => ctx.beginRemoteWrite(uncertain),
        );
      } on ElectricityBindingUnconfirmedException {
        throw uncertain;
      } on ElectricityApiException catch (error) {
        throw CliException(CliErrorCode.unavailable, error.message);
      }
    }

    var remembered = false;
    try {
      await ctx.kernel.rememberElectricityRoom(account, room, beforeSave: ctx.ensureActive);
      remembered = true;
    } catch (_) {
      if (!bind) rethrow;
      // A failed local shortcut does not invalidate a confirmed remote write.
      ctx.log('服务端绑定已确认，但未能更新本机宿舍记忆。');
    }
    return CliCommandResult({
      'room': _roomData(room),
      'remembered': remembered,
      'remoteBindingChanged': bind,
    }, meta: {'source': 'network'}, human: bind
        ? '已绑定：${room.display}${remembered ? '' : '（未更新本机宿舍记忆）'}'
        : '已在本机记住：${room.display}（未修改线上绑定）');
  }

  Future<T> _readRemote<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on ElectricityApiException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    }
  }

  int _id(String value) {
    final id = int.tryParse(value, radix: 10);
    if (id == null || id <= 0) throw CliUsageException('目录 ID 必须是正整数：$value');
    return id;
  }

  Map<String, Object?> _roomData(RoomBindingRecord room) => {
    ...room.toJson(), 'display': room.display,
  };

  Map<String, Object?> _balanceData(ElectricityBalance balance) => {
    'value': balance.balance, 'unit': balance.unit, 'roomNo': balance.roomNo,
  };
}
