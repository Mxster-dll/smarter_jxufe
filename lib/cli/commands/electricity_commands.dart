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
import 'package:smarter_jxufe/features/electricity/domain/electricity_balance_card.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_binding_action.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_building_directory.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_room_picker.dart';

/// `sjxufe electricity` —— 宿舍剩余电量（可带充值记录）。
class ElectricityCommand extends CliCommand {
  ElectricityCommand({this.allowCacheFallback = false});

  /// The dashboard displays usable cached data beside a refresh warning.
  /// The standalone command retains its online error/exit-code contract.
  final bool allowCacheFallback;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest.firstOrNull) {
    null || 'binding' => CliCachedMode.readOnly,
    'bind-preview' when options.has('remembered-room') => CliCachedMode.readOnly,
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
      '  campuses 同时显示本机预选校区：优先本账号记住房间的校区，其次「我的校区」\n'
      '  buildings 省略校区时使用同一预选规则\n'
      '  buildings 的 JSON 同时返回原始目录和 GUI 同源的楼栋分组、简称\n'
      'sjxufe electricity building-rooms BUILDING_ID  # 按楼层列出整栋楼房间\n'
      'sjxufe electricity binding [--cached]  # 查看本地记忆\n'
      'sjxufe electricity screen  # 按电费详情页规则读取实际房间的电量和最近充值记录\n'
      'sjxufe electricity records [--recharge-room] [--expect-room ROOM_ID] [--page N] [--record-count 20]\n'
      '  独立查充值记录；--expect-room 只在当前查询目标仍匹配时才查询\n'
      'sjxufe electricity recharge-channels  # 只查充值渠道，无需账号或房间，不扣款\n'
      'sjxufe electricity recharge-options [form]  # 查看线上绑定房间及充值条件，form 同时返回继续状态，不扣款\n'
      'sjxufe electricity recharge-preview ROOM_ID --amount YUAN  # 核对扣款目标和金额，不扣款\n'
      'sjxufe electricity campus-card ROOM_ID --amount YUAN --force [--with-room-reading]\n'
      '  校园卡直接扣款；--with-room-reading 在校方受理后尝试读取同一房间电量与最近充值记录\n'
      'sjxufe electricity check (ROOM_ID | --recharge-room)  # 查询指定或校方充值房间电量，不修改绑定\n'
      'sjxufe electricity select CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID [--with-room-reading]\n'
      '  只在本机记住房间；--with-room-reading 同时查所选房的电量与最近充值记录，不修改线上绑定\n'
      'sjxufe electricity bind CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID --force [--with-room-reading]\n'
      'sjxufe electricity bind --remembered-room ROOM_ID --force [--with-room-reading]\n'
      'sjxufe electricity bind-preview CAMPUS_ID BUILDING_ID FLOOR_ID ROOM_ID\n'
      'sjxufe electricity bind-preview --remembered-room ROOM_ID [--cached]\n'
      '  --remembered-room 直接绑定本账号记住的房间，须确认其 ID，不重查目录或改写本机记忆\n'
      '  修改线上绑定；--with-room-reading 在确认后按电费详情页的规则查询电量与最近充值记录';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (ctx.options.has('expect-room') && args.firstOrNull != 'records') {
      throw CliUsageException('--expect-room 仅适用于 electricity records。');
    }
    if (ctx.options.has('remembered-room') &&
        !const {'bind', 'bind-preview'}.contains(args.firstOrNull)) {
      throw CliUsageException('--remembered-room 仅适用于 electricity bind 或 bind-preview。');
    }
    final query = ctx.options.flags['with-room-reading'];
    if (query != null && (!const {'select', 'bind', 'campus-card'}.contains(args.firstOrNull) ||
        (query != 'true' && query != 'false'))) {
      throw CliUsageException('--with-room-reading 仅适用于 electricity select、bind 或 campus-card，布尔值须为 true 或 false。');
    }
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
        case 'recharge-channels':
          if (args.length != 1) throw CliUsageException(usage);
          return _rechargeChannels(ctx);
        case 'recharge-options':
          if (args.length != 1 && !(args.length == 2 && args[1] == 'form')) {
            throw CliUsageException(usage);
          }
          return _rechargeOptions(ctx, includeForm: args.length == 2);
        case 'records':
          if (args.length != 1) throw CliUsageException(usage);
          return _records(ctx);
        case 'recharge-preview':
          return _campusCard(ctx, preview: true);
        case 'campus-card':
          return _campusCard(ctx);
        case 'select':
        case 'bind':
        case 'bind-preview':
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
            hint: '确认账号与宿舍后，可用 electricity bind --remembered-room ROOM_ID --force 或在 App 里重新绑定。',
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
      try {
        return await ctx.kernel.electricityScreenRoom(account, recharge: recharge);
      } on ElectricityScreenBindingException catch (error) {
        throw _screenBindingRequired(
          'recharge_room', remembered: error.remembered,
        );
      }
    });
    if (room == null) throw _noRememberedRoom();
    final balance = await _readRemote(() async {
      try {
        return await ctx.kernel.readElectricityRoomBalance(
          account: account, roomId: room.roomId,
        );
      } on ElectricityApiException catch (error) {
        if (!error.needsRoomBinding) rethrow;
        throw _screenBindingRequired(
          'balance', roomId: room.roomId, remembered: room.remembered,
        );
      }
    });
    final history = await _recentChargingRecords(ctx, account: account, roomId: room.roomId);
    final rechargeRoom = room.rechargeRoom;
    final retryArgs = history.data['recordsStatus'] == 'error' ? [
      'electricity', 'records',
      if (rechargeRoom != null) '--recharge-room',
      '--expect-room', room.roomId.toString(),
    ] : null;
    final recordsText = retryArgs == null ? history.human
        : '${ChargingRecord.errorTitle}\n'
            '${ChargingRecord.retryLabel}（沿用同一账号）：sjxufe ${retryArgs.join(' ')}';
    final card = ElectricityBalanceCard(balance, rememberedRoom: room.remembered);
    final queryTarget = rechargeRoom == null
        ? '（房间 ${room.roomId}）'
        : '（实际查询：${rechargeRoom.displayName}，房间 ${room.roomId}）';
    return CliCommandResult({
      'rememberedRoom': _roomData(room.remembered),
      'displayedRoomLabel': card.roomLabel,
      'roomId': room.roomId,
      'roomSource': rechargeRoom == null ? 'local' : 'recharge',
      if (rechargeRoom != null) 'roomDisplayName': rechargeRoom.displayName,
      'balance': _balanceData(balance),
      'balanceCard': _balanceCardData(card),
      'rechargeOptionsAction': {
        'label': '查看充值表单',
        'argv': ['electricity', 'recharge-options', 'form'],
        'readOnly': true,
        'sameAccountRequired': true,
      },
      ...history.data,
      if (retryArgs != null) 'recordsRetry': {
        'label': ChargingRecord.retryLabel,
        'argv': retryArgs,
        'sameAccountRequired': true,
      },
    }, meta: {'source': 'network'},
      human: '${card.roomLabel}$queryTarget：${card.value} ${card.unit}\n$recordsText',
    );
  }

  CliException _screenBindingRequired(
    String stage, {int? roomId, required RoomBindingRecord remembered}
  ) {
    final action = ElectricityBindingAction(rememberedRoom: remembered);
    return CliException(
      CliErrorCode.unavailable,
      '校方尚未绑定宿舍。',
      hint: '可「${action.label}」，目标为 ${action.displayName}。'
          '先用同一账号运行 electricity bind-preview --remembered-room ${action.roomId} 核对，再单独确认绑定。',
      details: {
        'reason': 'binding_required', 'stage': stage,
        'roomId': ?roomId,
        'rememberedRoomId': remembered.roomId,
        'bindingTarget': {
          'roomId': action.roomId,
          'displayName': action.displayName,
          'actionLabel': action.label,
        },
      },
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
    final balance = await _readRemote(() => ctx.kernel.readElectricityRoomBalance(
      account: account, roomId: roomId,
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
      'recharge-room', 'expect-room', 'page', 'record-count', 'account', 'data-dir',
      'assets-dir', 'timeout', 'json', 'human', 'verbose',
    }.contains(key))) {
      throw CliUsageException(usage);
    }
    final page = options.has('page') ? options.intOpt('page') : 1;
    if (page == null || page < 1) throw CliUsageException('--page 必须是正整数。');
    final expectedRoomId = options.has('expect-room')
        ? int.tryParse(options.opt('expect-room') ?? '', radix: 10)
        : null;
    if (options.has('expect-room') && (expectedRoomId == null || expectedRoomId < 1)) {
      throw CliUsageException('--expect-room 必须是正整数。');
    }
    final pageSize = _recordCount(options, fallback: defaultElectricityChargingRecordsPageSize);
    final rechargeRoom = options.boolOf('recharge-room');
    final roomSource = rechargeRoom ? 'recharge' : 'local';
    final (account, roomId) = rechargeRoom
        ? await _verifiedRechargeRoom(ctx)
        : await _localRoom(ctx);
    if (expectedRoomId != null && expectedRoomId != roomId) {
      throw CliException(
        CliErrorCode.unavailable,
        '当前房间已与预期不符，未查询充值记录。',
        hint: '请核对当前房间后再重试。',
        details: {
          'reason': 'room_changed',
          'roomSource': roomSource,
          'expectedRoomId': expectedRoomId,
          'currentRoomId': roomId,
        },
      );
    }
    final (records, total) = await _readChargingRecords(
      ctx, account: account, roomId: roomId, page: page, pageSize: pageSize,
    );
    final emptyText = _recordsEmptyText(records, total, page: page);
    return CliCommandResult({
      'roomId': roomId,
      'roomSource': roomSource,
      'page': page,
      'pageSize': pageSize,
      'total': total,
      'records': _recordsJson(records),
      if (emptyText != null) 'emptyText': emptyText,
    }, meta: {'source': 'network'}, human: _recordsText(records, emptyText));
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
    List<ChargingRecord>? records;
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
    final emptyText = _recordsEmptyText(records, total);
    return (data: {
      'records': records == null ? null : _recordsJson(records),
      'recordsTotal': total,
      'recordsStatus': ctx.offline ? 'unavailable_offline' : error == null ? 'ok' : 'error',
      if (emptyText != null) 'recordsEmptyText': emptyText,
      if (error != null) 'recordsError': {
        'code': error.code.wire, 'message': error.message,
        'title': ChargingRecord.errorTitle,
      },
    }, human: _recordsText(records, emptyText));
  }

  Future<(List<ChargingRecord>, int)> _readChargingRecords(
    CliRunContext ctx, {
    required String account,
    required int roomId,
    required int page,
    required int pageSize,
  }) async {
    try {
      final history = await ctx.kernel.readElectricityChargingRecords(
        account: account, roomId: roomId, page: page, pageSize: pageSize,
      );
      return (history.records, history.total);
    } on ElectricityChargingRecordsException catch (error) {
      throw CliException(
        error.isUnavailable ? CliErrorCode.unavailable : CliErrorCode.network,
        error.message,
      );
    }
  }

  List<Map<String, Object?>> _recordsJson(List<ChargingRecord> records) => [
    for (final record in records) {
      'amountYuan': record.amountYuan,
      'payType': record.payTypeName,
      'remark': record.remark,
      'paidAt': record.paidAt?.toIso8601String(),
      'title': record.title,
      'paidAtText': record.paidAtText,
      'detailText': record.detailText,
      'amountText': record.amountText,
    },
  ];

  String? _recordsEmptyText(List<ChargingRecord>? records, int? total, {int page = 1}) {
    if (records?.isEmpty != true) return null;
    return page == 1 && total == 0 ? ChargingRecord.emptyText : '本页没有充值记录';
  }

  String _recordsText(List<ChargingRecord>? records, String? emptyText) => switch (records) {
    null => '充值记录未取得',
    [] => emptyText ?? '本页没有充值记录',
    _ => '充值记录：${records.map((record) {
      final details = record.detailText;
      return '${record.title}${details.isEmpty ? '' : ' · $details'} ${record.amountText}';
    }).join('；')}',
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
      final method = (await application.rechargeChannels()).campusCard;
      if (method == null) {
        throw CliException(CliErrorCode.unavailable, '校方未提供唯一可用的校园卡充值渠道。');
      }
      if (preview) {
        final confirmation = ElectricityCampusCardConfirmation(
          room: room.paymentTargetLabel, amount: amount,
        );
        return CliCommandResult({
          'room': {'roomId': room.id, 'displayName': room.paymentTargetLabel},
          'amountYuan': amount,
          'method': {'key': method.key, 'label': method.name},
          'paymentSubmitted': false,
          'confirmation': {
            'title': confirmation.title,
            'message': confirmation.message,
            'confirmLabel': confirmation.confirmLabel,
          },
        }, meta: {'source': 'school'},
          human: '${confirmation.title}\n${confirmation.message}\n'
              '房间编号：${room.id}；未提交扣款。');
      }
      await recharge.payByCampusCard(room, ElectricityRechargeRequest(
        amount: amount, payType: method,
      ), beforeSubmit: () => ctx.beginRemoteWrite(uncertain));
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

    CliCommandResult accepted([({Map<String, Object?> data, String human})? query]) =>
        CliCommandResult({
          'roomId': roomId,
          'amountYuan': amount,
          'paymentStatus': 'accepted',
          if (query != null) 'query': query.data,
        }, meta: {'source': 'school'}, human: '校方已确认受理校园卡充值，电费到账可能延迟。'
            '${query == null ? '' : '\n${query.human}'}');

    if (!opts.boolOf('with-room-reading')) {
      ctx.endRemoteWrite();
      return accepted();
    }
    ctx.endRemoteWrite(timeoutResult: accepted((
      data: {'status': 'timed_out', 'balance': null, 'recordsStatus': 'unconfirmed'},
      human: '房间数据未在时限内取回；可以单独查询电量和记录，无需重新充值。',
    )));
    try {
      return accepted(await _querySelectedRoom(ctx, account: account, roomId: roomId,
          purpose: ElectricityRoomReadPurpose.acceptedPayment,
          recordsRetryFromRecharge: true));
    } catch (_) {
      ctx.log('校方已确认受理，但未能完成充值后的房间查询。');
      return accepted((
        data: {'status': 'unavailable', 'balance': null, 'recordsStatus': 'unconfirmed'},
        human: '未能完成房间查询；可以单独查询电量和记录，无需重新充值。',
      ));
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

  Future<CliCommandResult> _rechargeChannels(CliRunContext ctx) async {
    if (ctx.options.flags.keys.any((key) => !const {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose',
    }.contains(key))) {
      throw CliUsageException(usage);
    }
    try {
      final channels = await ctx.kernel.electricityRechargeApplication().rechargeChannels();
      return CliCommandResult({
        'status': channels.displayed.isEmpty ? 'empty' : 'available',
        'channels': _channelData(channels),
      }, meta: {'source': 'network'}, human: _channelLabels(channels));
    } on ElectricityApiException {
      throw CliException(CliErrorCode.unavailable, '校方未返回可用的电费充值渠道。');
    } on DioException {
      throw CliException(CliErrorCode.network, '无法连接电费充值服务。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费充值渠道响应。');
    }
  }

  List<Map<String, Object?>> _channelData(ElectricityRechargeChannels channels) => [
    for (final type in channels.displayed) {
      'key': type.key,
      'label': type.name,
      'available': channels.isAvailable(type),
    },
  ];

  String _channelLabels(ElectricityRechargeChannels channels) =>
      channels.displayed.isEmpty ? '暂无充值渠道' : channels.displayed
          .map((type) => channels.isAvailable(type) ? type.name : '${type.name}（暂不可用）')
          .join('、');

  Future<CliCommandResult> _rechargeOptions(
    CliRunContext ctx, {required bool includeForm}
  ) async {
    final (account, guid) = await _rechargeCredentials(ctx);
    final application = ctx.kernel.electricityRechargeApplication();
    try {
      final recharge = await application.openAccount(guid, expectedAccount: account);
      final room = await recharge.boundRoom();
      final channels = await application.rechargeChannels();
      final method = channels.campusCard;
      final minAmount = room.minAmount < kElectricityRechargeMinAmount
          ? kElectricityRechargeMinAmount : room.minAmount;
      final validQuickAmounts = electricityValidQuickAmounts(minAmount);
      final defaultQuickAmount = electricityDefaultQuickAmount(minAmount);
      final formStatus = includeForm ? electricityRechargeFormStatus(
        channels: channels,
        minAmount: minAmount,
        amount: defaultQuickAmount?.toString() ?? '',
      ) : null;
      final defaultAmountText = defaultQuickAmount == null
          ? '未预选金额'
          : '预选 ${electricityAmountText(defaultQuickAmount)} 元';
      final quickAmountsText = validQuickAmounts.isEmpty
          ? '无符合房间金额限制的快选档位'
          : '符合金额限制的快选档位：${validQuickAmounts.map(electricityAmountText).join('、')} 元';
      final amountRange = minAmount > kElectricityRechargeMaxAmount
          ? '房间最低金额高于本应用充值上限'
          : '${electricityAmountText(minAmount)}–${electricityAmountText(kElectricityRechargeMaxAmount)} 元';
      final labels = _channelLabels(channels);
      return CliCommandResult({
        'room': {'roomId': room.id, 'displayName': room.paymentTargetLabel},
        'minAmountYuan': minAmount,
        'maxAmountYuan': kElectricityRechargeMaxAmount,
        'quickAmountsYuan': kElectricityRechargeQuickAmounts,
        'validQuickAmountsYuan': validQuickAmounts,
        'defaultQuickAmountYuan': defaultQuickAmount,
        if (formStatus != null) 'form': {
          'status': formStatus.code,
          'continueEnabled': formStatus == ElectricityRechargeFormStatus.ready,
          'message': formStatus.label,
        },
        'methods': [if (method != null) {'key': method.key, 'label': method.name}],
        'channels': _channelData(channels),
      }, meta: {'source': 'network'},
        human: '充值目标：${room.paymentTargetLabel}（${room.id}）；$amountRange；$quickAmountsText；$defaultAmountText；$labels'
            '${formStatus == null ? '' : '\n${formStatus.label}'}');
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
    details: {'reason': 'no_remembered_room'},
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
        : await _defaultElectricityCampus(ctx);
    if (action == 'buildings' && id == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '没有可预选的电费校区。',
        hint: '先用 electricity campuses 查询支持的校区，再显式传入 CAMPUS_ID。',
      );
    }
    final source = ctx.kernel.electricityDataSource;
    final nodes = await _readRemote(() => switch (action) {
      'campuses' => source.fetchCampusList(),
      'buildings' => source.fetchBuildings(id!),
      'floors' => source.fetchFloors(id!),
      _ => source.fetchRooms(id!),
    });
    return CliCommandResult({
      if (action == 'campuses') 'defaultCampusId': id,
      if (action == 'buildings') 'campusId': id,
      action: [for (final node in nodes) _directoryNode(node)],
      if (action == 'buildings')
        'buildingGroups': [
          for (final group in electricityBuildingGroups(nodes))
            {
              'label': group.label,
              'buildings': [
                for (final building in group.buildings)
                  {
                    ..._directoryNode(building.node),
                    'displayName': building.displayName,
                  },
              ],
            },
        ],
    }, meta: {'source': 'network'}, human: [
      if (action == 'campuses')
        if (id == null)
          '本机没有可预选的电费校区'
        else if (nodes.any((node) => node.id == id))
          '本机预选校区 ID：$id'
        else
          '本机预选校区 ID：$id（不在本次目录中）',
      if (nodes.isEmpty) '没有目录条目',
      for (final node in nodes) '${node.id}\t${node.label}',
    ].join('\n'));
  }

  Future<int?> _defaultElectricityCampus(CliRunContext ctx) async {
    final account = await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account'));
    final remembered = await ctx.kernel.electricityBinding(account);
    final preference = await ctx.kernel.myCampusPreference();
    return resolveElectricityCampusId(
      boundCampusId: remembered?.campusId,
      mine: preference.campus,
    );
  }

  Future<CliCommandResult> _buildingRooms(CliRunContext ctx, int buildingId) async {
    final floors = await _readRemote(
      () => ctx.kernel.electricityDataSource.fetchRoomsGroupedByFloor(buildingId),
    );
    final roomCount = floors.fold<int>(0, (count, floor) => count + floor.rooms.length);
    final picker = ElectricityRoomPicker(floors);
    return CliCommandResult({
      'buildingId': buildingId,
      'roomCount': roomCount,
      'floors': [for (final floor in floors) {
        'id': floor.floorId,
        'name': floor.floorName,
        'rooms': [for (final room in floor.rooms) _directoryNode(room)],
      }],
      'picker': {
        'title': ElectricityRoomPicker.title,
        'subtitle': ElectricityRoomPicker.subtitle,
        'visibleFloorIds': [for (final floor in picker.visibleFloors) floor.floorId],
        'emptyMessage': picker.emptyMessage,
      },
    }, meta: {'source': 'network'}, human: picker.emptyMessage ?? [
      '楼栋 $buildingId：${picker.visibleFloors.length} 个可选楼层，$roomCount 间房',
      for (final floor in picker.visibleFloors) ...[
        '${floor.floorId}\t${floor.floorName}',
        for (final room in floor.rooms) '  ${room.id}\t${room.name}',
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
    final preview = args.first == 'bind-preview';
    final useRemembered = ctx.options.has('remembered-room');
    if (preview) {
      const allowed = {'account', 'data-dir', 'assets-dir', 'timeout', 'json',
        'human', 'verbose', 'cached', 'no-refresh', 'remembered-room'};
      if (ctx.options.flags.keys.any((flag) => !allowed.contains(flag)) ||
          (ctx.options.has('account') &&
              (ctx.options.opt('account')?.trim().isEmpty ?? true))) {
        throw CliUsageException('bind-preview 只核对绑定目标，不接受确认或写入选项。', hint: usage);
      }
      if (ctx.offline && !useRemembered) {
        throw CliException(CliErrorCode.cacheMiss, '目录核验需要联网；离线可核对本机记住房间。');
      }
    }
    if (args.length != (useRemembered ? 1 : 5)) throw CliUsageException(usage);
    final rememberedId = ctx.options.opt('remembered-room');
    if (useRemembered && (rememberedId == null || rememberedId.isEmpty)) {
      throw CliUsageException('--remembered-room 须传入 electricity binding 显示的房间 ID。');
    }
    final expectedRoomId = rememberedId == null ? null : _id(rememberedId);
    final ids = args.skip(1).map(_id).toList();
    if (bind && !ctx.options.boolOf('force')) {
      throw CliUsageException('线上绑定会更改校方记录；确认本人的账号与目标房间后加 --force。');
    }
    final account = await ctx.ensureAccount();
    if (!(await ctx.kernel.accounts()).any((saved) => saved.cardNumber == account)) {
      throw CliException(CliErrorCode.notLoggedIn, '本机没有保存这个账号。');
    }
    ctx.ensureActive();
    final RoomBindingRecord room;
    if (expectedRoomId != null) {
      room = await _rememberedRoom(ctx, account);
      if (room.roomId != expectedRoomId) {
        throw CliException(
          CliErrorCode.unavailable,
          '确认的房间与本账号当前记住的宿舍不一致，未发起绑定。',
          hint: '重新用 electricity binding 核对房间后再确认。',
          details: {'reason': 'remembered_room_changed'},
        );
      }
    } else {
      try {
        room = await _readRemote(() => ctx.kernel.electricityDataSource.resolveRoom(
          campusId: ids[0], buildingId: ids[1], floorId: ids[2], roomId: ids[3],
        ));
      } on ElectricityRoomNotFoundException catch (error) {
        throw CliUsageException(error.message);
      }
    }
    if (preview) {
      return CliCommandResult({
        'previewOnly': true,
        'account': account,
        'room': _roomData(room),
        'roomSource': useRemembered ? 'remembered' : 'directory',
        'remoteBindingChanged': false,
        'localBindingChanged': false,
      }, meta: {'source': useRemembered ? 'local' : 'network'},
        human: '绑定预览：$account → ${room.display}（未发起绑定、未修改本机记忆）');
    }
    final withReading = ctx.options.boolOf('with-room-reading');
    var remembered = useRemembered;
    CliCommandResult result([({Map<String, Object?> data, String human})? query]) {
      final message = bind
          ? '已绑定：${room.display}${remembered ? '' : '（未确认更新本机宿舍记忆）'}'
          : '已在本机记住：${room.display}（未修改线上绑定）';
      return CliCommandResult({
        'room': _roomData(room),
        'remembered': remembered,
        'remoteBindingChanged': bind,
        if (query != null) 'query': query.data,
      }, meta: {'source': 'network'}, human: '$message${query == null ? '' : '\n${query.human}'}');
    }

    const timedOut = (
      data: <String, Object?>{'status': 'timed_out', 'balance': null, 'recordsStatus': 'unconfirmed'},
      human: '房间数据未在时限内取回；可单独查询，无需再次绑定。',
    );
    if (bind) {
      final uncertain = CliException(
        CliErrorCode.outcomeUnknown,
        '未收到明确的绑定结果，本机宿舍记忆未更新。',
        hint: '先用 electricity check ${room.roomId} 核对目标房间，再决定是否重试。',
      );
      try {
        await ctx.kernel.bindElectricityRoom(
          account, room.roomId, source: ctx.kernel.electricityDataSource,
          beforeSend: () => ctx.beginRemoteWrite(uncertain),
        );
      } on ElectricityBindingUnconfirmedException {
        throw uncertain;
      } on ElectricityApiException catch (error) {
        throw CliException(CliErrorCode.unavailable, error.message);
      }
      ctx.endRemoteWrite(timeoutResult: result(withReading ? timedOut : null));
    }

    if (!useRemembered) {
      try {
        await ctx.kernel.rememberElectricityRoom(account, room, beforeSave: ctx.ensureActive);
        remembered = true;
      } catch (_) {
        if (!bind) rethrow;
        // A failed local shortcut does not invalidate a confirmed remote write.
        ctx.log('服务端绑定已确认，但未能更新本机宿舍记忆。');
      }
    }
    if (!withReading) return result();
    if (!bind) {
      return result(await _querySelectedRoom(
        ctx, account: account, roomId: room.roomId, rememberedRoom: room,
        recordsRetryFromRecharge: false,
      ));
    }
    ctx.endRemoteWrite(timeoutResult: result(timedOut));
    return result(await _readAfterBinding(
      ctx, account: account, directoryRoomId: room.roomId,
      rememberedRoom: remembered ? room : null,
    ));
  }

  Future<({Map<String, Object?> data, String human})> _readAfterBinding(
    CliRunContext ctx, {
    required String account,
    required int directoryRoomId,
    required RoomBindingRecord? rememberedRoom,
  }) async {
    try {
      final target = await _readRechargeLookup(() async {
        ctx.ensureActive();
        final guid = (await ctx.kernel.platformGuid())?.trim();
        ctx.ensureActive();
        final recharge = guid == null || guid.isEmpty ? null : await ctx.kernel
            .electricityRechargeApplication().openAccount(guid, expectedAccount: account);
        ctx.ensureActive();
        return ctx.kernel.electricityReadbackRoom(directoryRoomId, recharge: recharge);
      });
      final reading = await _querySelectedRoom(
        ctx, account: account, roomId: target.roomId, rememberedRoom: rememberedRoom,
        recordsRetryFromRecharge: target.rechargeRoom != null
            ? true : rememberedRoom?.roomId == target.roomId ? false : null,
      );
      return (data: {
        'roomSource': target.rechargeRoom == null ? 'directory' : 'recharge',
        if (target.rechargeRoom case final recharge?) 'roomDisplayName': recharge.displayName,
        ...reading.data,
      }, human: reading.data['status'] == 'ok' ? reading.human
          : '查询房间 ${target.roomId}：${reading.human}');
    } on CliException catch (error) {
      return (data: {
        'status': error.code.wire, 'balance': null, 'recordsStatus': 'not_requested',
      }, human: '${error.message}绑定已确认，无需再次绑定。');
    } catch (_) {
      ctx.log('校方已确认绑定，但未能完成绑定后的房间查询。');
      return (data: {
        'status': 'unavailable', 'balance': null, 'recordsStatus': 'unconfirmed',
      }, human: '未能完成房间查询；可单独查询，无需再次绑定。');
    }
  }

  Future<({Map<String, Object?> data, String human})> _querySelectedRoom(
    CliRunContext ctx, {
    required String account,
    required int roomId,
    RoomBindingRecord? rememberedRoom,
    ElectricityRoomReadPurpose purpose = ElectricityRoomReadPurpose.roomQuery,
    bool? recordsRetryFromRecharge,
  }) async {
    Future<({Map<String, Object?> data, String human})> readRecords() async {
      ctx.ensureActive();
      final history = await _recentChargingRecords(ctx, account: account, roomId: roomId);
      if (recordsRetryFromRecharge == null ||
          history.data['recordsStatus'] != 'error') {
        return history;
      }
      final argv = [
        'electricity', 'records',
        if (recordsRetryFromRecharge) '--recharge-room',
        '--expect-room', roomId.toString(),
      ];
      const label = '重试';
      return (data: {
        ...history.data,
        'recordsRetry': {'label': label, 'argv': argv, 'sameAccountRequired': true},
      }, human: '${history.human}\n$label（沿用同一账号）：sjxufe ${argv.join(' ')}');
    }

    Future<({Map<String, Object?> data, String human})> failed(String status, String message) async {
      if (!purpose.readRecordsOnBalanceFailure) {
        return (data: {
          'status': status, 'roomId': roomId, 'balance': null, 'recordsStatus': 'not_requested',
        },
          human: status == 'binding_required' ? '$message，未查询充值记录。' : message);
      }
      final history = await readRecords();
      return (data: {'status': status, 'roomId': roomId, 'balance': null, ...history.data},
        human: '$message\n${history.human}');
    }
    final ElectricityBalance balance;
    ctx.ensureActive();
    try {
      balance = await ctx.kernel.readElectricityRoomBalance(
        account: account, roomId: roomId,
      );
    } on ElectricityApiException catch (error) {
      return error.needsRoomBinding
          ? failed('binding_required', '校方尚未绑定所选房间')
          : failed('unavailable', '校方未返回所选房间的可用电量。');
    } on DioException {
      return failed('network_failed', '无法连接电费查询服务。');
    } on FormatException {
      return failed('network_failed', '无法解析电量查询结果。');
    }
    final history = await readRecords();
    var displayedRoom = rememberedRoom;
    if (displayedRoom == null) {
      ctx.ensureActive();
      try {
        displayedRoom = await ctx.kernel.electricityBinding(account);
      } catch (_) {
        // A local label should not hide a successful read of the verified room.
        ctx.log('未能读取本机宿舍名称，使用电量响应中的房间名称。');
      }
    }
    final card = ElectricityBalanceCard(balance, rememberedRoom: displayedRoom);
    return (
      data: {
        'status': 'ok', 'roomId': roomId, 'balance': _balanceData(balance),
        'balanceCard': _balanceCardData(card), ...history.data,
      },
      human: '${card.roomLabel}（房间 $roomId）：${card.value} ${card.unit}\n${history.human}',
    );
  }

  Future<T> _readRemote<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on ElectricityDirectoryResponseException catch (error) {
      throw CliException(CliErrorCode.network, error.message);
    } on ElectricityApiException catch (error) {
      throw CliException(CliErrorCode.unavailable, error.message);
    } on DioException catch (error) {
      throw CliException(CliErrorCode.network, error.error is FormatException
          ? '无法解析电费查询结果。' : '无法完成电费查询请求。');
    } on FormatException {
      throw CliException(CliErrorCode.network, '无法解析电费查询结果。');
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

  Map<String, Object?> _balanceCardData(ElectricityBalanceCard card) => {
    'title': ElectricityBalanceCard.title,
    'value': card.value,
    'unit': card.unit,
    'roomLabel': card.roomLabel,
    'rechargeLabel': ElectricityBalanceCard.rechargeLabel,
  };
}
