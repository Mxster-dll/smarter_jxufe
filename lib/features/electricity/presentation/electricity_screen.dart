import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/electricity_recharge_application.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_balance_card.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_binding_action.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_building_directory.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_room_picker.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_recharge_sheet.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/features/electricity/presentation/widgets/electricity_widgets.dart';
import 'package:smarter_jxufe/features/electricity/presentation/widgets/electricity_picker_dialog.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 宿舍电费页。
///
/// 对齐智慧江财小程序体验：进入页面若本地记忆了「该学号已绑定宿舍」，
/// 免手动选择直接查询展示剩余电量；点「更换宿舍」才展开
/// 校区 → 楼栋 → 房间 手动选择（选择后立即查询并更新记忆）。
///
/// 数据来自智慧江财供电服务（wxcourse.jxufe.cn/electricity_charges），
/// 楼栋浮窗同系列归组自然排序，房间浮窗按楼层聚合平铺；
/// 视觉遵循 App 同源语言（白卡细描边圆角 8 + 主色浅底图标盒）。
class ElectricityScreen extends ConsumerStatefulWidget {
  const ElectricityScreen({super.key});

  @override
  ConsumerState<ElectricityScreen> createState() => _ElectricityScreenState();
}

class _ElectricityScreenState extends ConsumerState<ElectricityScreen> {
  final _usernameController = TextEditingController();
  String _originalUsername = '';
  String? _serviceAccount;
  ElectricityRechargeAccount? _rechargeAccount;

  List<RoomNode> _campuses = [];
  List<RoomNode> _buildings = [];
  ElectricityRoomPicker? _roomPicker;

  int? _campusId;
  int? _buildingId;
  int? _roomId;

  /// 本地记忆的绑定宿舍（进入页面免选直查）。
  RoomBindingRecord? _binding;

  /// 是否处于手动更换/选择面板。
  bool _picking = false;

  bool _loadingCampuses = true;
  bool _loadingBuildings = false;
  bool _loadingRooms = false;
  bool _busy = false;

  ElectricityBalance? _balance;
  String? _error;
  bool _needBind = false;

  /// 电量与充值记录共用同一查询目标；换房后丢弃旧请求的结果。
  int _queryId = 0;
  ({String account, int roomId})? _queryTarget;
  ElectricityRoomReadPurpose? _queryPurpose;
  AsyncValue<List<ChargingRecord>>? _records;
  ElectricityRechargeChannels? _rechargeChannels;
  bool _loadingPayTypes = false;

  ElectricityRemoteDataSource get _dataSource =>
      ref.read(electricityRemoteDataSourceProvider);

  ElectricityRechargeApplication get _rechargeApplication =>
      AppKernel.instance.electricityRechargeApplication(source: _dataSource);

  @override
  void initState() {
    super.initState();
    _originalUsername = ref.read(currentAccountProvider).trim();
    _usernameController.text = _originalUsername;
    _loadCampuses();
    _restoreBinding();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  // ---------- 本地绑定记忆 ----------

  Future<({String account, ElectricityRechargeAccount? recharge})>
  _resolveServiceContext() async {
    final cachedAccount = _serviceAccount;
    if (cachedAccount != null) {
      return (account: cachedAccount, recharge: _rechargeAccount);
    }

    final guid = await ref.read(platformGuidProvider.future);
    if (guid == null || guid.trim().isEmpty) {
      return (account: _originalUsername, recharge: null);
    }
    final recharge = await _rechargeApplication.openAccount(
      guid,
      expectedAccount: _originalUsername.isEmpty ? null : _originalUsername,
    );
    final account = recharge.account;
    if (mounted) {
      setState(() {
        _rechargeAccount = recharge;
        _serviceAccount = account;
        _usernameController.text = account;
      });
    }
    return (account: account, recharge: recharge);
  }

  Future<void> _restoreBinding() async {
    final queryId = _queryId;
    final ({String account, ElectricityRechargeAccount? recharge}) serviceContext;
    try {
      serviceContext = await _resolveServiceContext();
    } catch (e) {
      if (!mounted || queryId != _queryId) return;
      setState(() => _error = elMessageOf(e));
      return;
    }
    final username = serviceContext.account;
    if (username.isEmpty || !mounted || queryId != _queryId) return;
    try {
      final room = await AppKernel.instance.electricityScreenRoom(
        username,
        recharge: serviceContext.recharge,
      );
      if (room == null || !mounted || queryId != _queryId) return;
      setState(() {
        _binding = room.remembered;
        _picking = false;
        _balance = null;
        _error = null;
        _needBind = false;
      });
      await _autoQuery(
        roomId: room.roomId,
        usernameOverride: username,
      );
    } catch (e) {
      if (!mounted || queryId != _queryId) return;
      setState(() {
        if (e is ElectricityScreenBindingException) _binding = e.remembered;
        _error = elMessageOf(e);
        _needBind = e is ElectricityScreenBindingException;
      });
    }
  }

  Future<void> _saveBinding(RoomBindingRecord record) async {
    try {
      await AppKernel.instance.rememberElectricityRoom(_username(), record);
    } catch (_) {
      // 写盘失败不影响本次查询。
    }
  }

  // ---------- 加载（目录） ----------

  Future<void> _loadCampuses() async {
    setState(() {
      _loadingCampuses = true;
      _error = null;
    });
    try {
      final campuses = await _dataSource.fetchCampusList();
      if (!mounted) return;
      setState(() {
        _campuses = campuses;
        _loadingCampuses = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCampuses = false;
        _error = elMessageOf(e);
      });
    }
  }

  Future<void> _loadBuildings(int campusId) async {
    setState(() {
      _loadingBuildings = true;
      _buildings = [];
      _buildingId = null;
      _roomPicker = null;
      _roomId = null;
      _error = null;
    });
    try {
      final buildings = await _dataSource.fetchBuildings(campusId);
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
        _loadingBuildings = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingBuildings = false;
        _error = elMessageOf(e);
      });
    }
  }

  Future<void> _loadRoomsGrouped(int buildingId) async {
    setState(() {
      _loadingRooms = true;
      _roomPicker = null;
      _roomId = null;
      _error = null;
    });
    try {
      final groups = await _dataSource.fetchRoomsGroupedByFloor(buildingId);
      if (!mounted) return;
      setState(() {
        _roomPicker = ElectricityRoomPicker(groups);
        _loadingRooms = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingRooms = false;
        _error = elMessageOf(e);
      });
    }
  }

  // ---------- 查询 ----------

  String _username() => _usernameController.text.trim();

  /// 核心查询：target = 待查房间（记忆绑定房或手动选择房）。
  Future<void> _autoQuery({
    required int roomId,
    String? usernameOverride,
    ElectricityRoomReadPurpose purpose = ElectricityRoomReadPurpose.roomQuery,
  }) async {
    final username = usernameOverride ?? _username();
    if (username.isEmpty) {
      _showError('请输入学号');
      return;
    }
    final queryId = ++_queryId;
    final target = (account: username, roomId: roomId);
    setState(() {
      _busy = true;
      _error = null;
      _needBind = false;
      _balance = null;
      _queryTarget = target;
      _queryPurpose = purpose;
      _records = null;
    });
    try {
      final balance = await AppKernel.instance.readElectricityRoomBalance(
        account: target.account,
        roomId: roomId,
        source: _dataSource,
      );
      if (!mounted || queryId != _queryId) return;
      setState(() {
        _balance = balance;
        _busy = false;
      });
    } catch (e) {
      if (!mounted || queryId != _queryId) return;
      final message = elMessageOf(e);
      setState(() {
        _busy = false;
        _error = message;
        _needBind = e is ElectricityApiException && e.needsRoomBinding;
      });
      if (!purpose.readRecordsOnBalanceFailure) return;
    }
    await _loadRecords(target, queryId);
  }

  Future<void> _loadRechargeChannels() async {
    if (_loadingPayTypes) return;
    setState(() => _loadingPayTypes = true);
    try {
      final channels = await _rechargeApplication.rechargeChannels();
      if (!mounted) return;
      setState(() {
        _rechargeChannels = channels;
        _loadingPayTypes = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _rechargeChannels = null;
        _loadingPayTypes = false;
      });
    }
  }

  Future<void> _startRecharge() async {
    if (_binding == null || _balance == null || _loadingPayTypes) return;
    await _loadRechargeChannels();
    if (!mounted) return;
    final channels = _rechargeChannels;
    if (channels == null || channels.displayed.isEmpty) {
      _showError('校方当前未返回电费充值渠道');
      return;
    }
    final ElectricityRechargeAccount recharge;
    final ElectricityBoundRechargeRoom rechargeRoom;
    final String serviceAccount;
    try {
      final serviceContext = await _resolveServiceContext();
      final resolvedAccount = serviceContext.recharge;
      if (resolvedAccount == null) {
        throw const ElectricityApiException(-1, '未配置微信平台标识（GUID）');
      }
      recharge = resolvedAccount;
      serviceAccount = serviceContext.account;
      rechargeRoom = await recharge.boundRoom();
    } catch (e) {
      _showError(elMessageOf(e));
      return;
    }
    if (!mounted) return;
    final roomName = rechargeRoom.paymentTargetLabel;
    final request = await showElectricityRechargeSheet(
      context,
      account: serviceAccount,
      room: roomName,
      minAmount: rechargeRoom.minAmount,
      channels: channels,
    );
    if (request == null || !mounted) return;
    if (!channels.isAvailable(request.payType)) {
      _showError('校方当前未提供唯一可用的校园卡充值渠道');
      return;
    }
    final confirmation = ElectricityCampusCardConfirmation(
      room: roomName, amount: request.amount,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.credit_card_outlined),
        title: Text(confirmation.title),
        content: Text(
          confirmation.message,
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('electricityCardPayConfirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmation.confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _payElectricityByCard(
      request,
      recharge: recharge,
      rechargeRoom: rechargeRoom,
      serviceAccount: serviceAccount,
    );
  }

  Future<void> _payElectricityByCard(
    ElectricityRechargeRequest request, {
    required ElectricityRechargeAccount recharge,
    required ElectricityBoundRechargeRoom rechargeRoom,
    required String serviceAccount,
  }) async {
    final queryId = _queryId;
    setState(() => _busy = true);
    final String? remark;
    try {
      remark = await recharge.payByCampusCard(rechargeRoom, request);
    } catch (e) {
      if (!mounted || queryId != _queryId) return;
      final sameAccount = ref.read(currentAccountProvider).trim() == _originalUsername;
      setState(() {
        _busy = false;
        if (sameAccount) _error = elMessageOf(e);
      });
      return;
    }
    if (!mounted) return;
    if (queryId == _queryId) setState(() => _busy = false);
    if (ref.read(currentAccountProvider).trim() != _originalUsername) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            remark?.isNotEmpty == true
                ? remark!
                : '校园卡充值请求已提交，电费到账可能会延迟，请稍后刷新。',
          ),
        ),
      );
    if (queryId != _queryId) return;
    await _autoQuery(
      roomId: rechargeRoom.id,
      usernameOverride: serviceAccount,
      purpose: ElectricityRoomReadPurpose.acceptedPayment,
    );
  }

  Future<void> _loadRecords(
    ({String account, int roomId}) target,
    int queryId,
  ) async {
    if (!mounted || queryId != _queryId) return;
    setState(() => _records = const AsyncLoading());
    final result = await AsyncValue.guard(() async {
      final history = await AppKernel.instance.readElectricityChargingRecords(
        account: target.account,
        roomId: target.roomId,
        source: _dataSource,
      );
      return history.records;
    });
    if (!mounted || queryId != _queryId) return;
    setState(() => _records = result);
  }

  ElectricityBindingAction get _bindingAction => ElectricityBindingAction(
    rememberedRoom: _binding, selectedRoomId: _roomId,
  );

  /// 「绑定到当前房间并查询」：把当前学号绑定到目标房间后重查。
  Future<void> _bindAndQuery() async {
    final username = _username();
    final targetRoomId = _bindingAction.roomId;
    if (username.isEmpty || targetRoomId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppKernel.instance.bindElectricityRoom(
        username, targetRoomId, source: _dataSource,
      );
      final serviceContext = await _resolveServiceContext();
      final target = await AppKernel.instance.electricityReadbackRoom(
        targetRoomId, recharge: serviceContext.recharge,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('绑定成功，正在查询电量...')));
      await _autoQuery(
        roomId: target.roomId,
        usernameOverride: serviceContext.account,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = elMessageOf(e);
      });
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _needBind = false;
      _balance = null;
    });
  }

  // ---------- 手动更换流程 ----------

  /// 宿舍卡点击：进入更换（预载原宿舍校区楼栋，方便快速换房）。
  ///
  /// 预选优先级见 [resolveElectricityCampusId]：本会话已选 > 已绑定宿舍所在
  /// 校区 > 「我的校区」兜底。设了「我的校区」后首次绑定无需再手动选校区，
  /// 但仍可点别的校区胶囊手动更改。
  void _startPicking() {
    setState(() {
      _queryId++;
      _queryTarget = null;
      _queryPurpose = null;
      _records = null;
      _busy = false;
      _picking = true;
      _balance = null;
      _error = null;
      _needBind = false;
    });
    final next = resolveElectricityCampusId(
      currentId: _campusId,
      boundCampusId: _binding?.campusId,
      mine: ref.read(myCampusStoreProvider).campus,
    );
    if (next == null || next == _campusId) return;
    setState(() => _campusId = next);
    _loadBuildings(next);
  }

  void _onCampusSelected(int campusId) {
    if (_campusId == campusId) return;
    setState(() => _campusId = campusId);
    _loadBuildings(campusId);
  }

  Future<void> _pickBuilding() async {
    if (_loadingBuildings) return;
    if (_buildings.isEmpty) {
      _showError('该校区暂无楼栋数据');
      return;
    }
    final selected = await showElectricityPicker<int>(
      context: context,
      title: '选择楼栋',
      blocks: _buildingBlocks(),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _buildingId = selected;
      _roomId = null;
      _balance = null;
      _error = null;
    });
    await _loadRoomsGrouped(selected);
  }

  Future<void> _pickRoom() async {
    final picker = _roomPicker;
    if (_loadingRooms || picker == null) return;
    if (picker.emptyMessage case final message?) {
      _showError(message);
      return;
    }
    final roomId = await showElectricityPicker<int>(
      context: context,
      title: ElectricityRoomPicker.title,
      subtitle: ElectricityRoomPicker.subtitle,
      blocks: _roomBlocks(picker.visibleFloors),
    );
    if (roomId == null || !mounted || !identical(picker, _roomPicker)) return;
    // 从已经查过的目录构建本地记忆，不重复请求。
    final campus = _campuses.where((node) => node.id == _campusId).firstOrNull;
    final building = _buildings.where((node) => node.id == _buildingId).firstOrNull;
    RoomNode? floor;
    RoomNode? room;
    for (final g in picker.visibleFloors) {
      room = g.rooms.where((node) => node.id == roomId).firstOrNull;
      if (room == null) continue;
      floor = RoomNode(id: g.floorId, name: g.floorName);
      break;
    }
    if (campus == null || building == null || floor == null || room == null) {
      _showError('目录已变化，请重新选择宿舍');
      return;
    }
    final record = RoomBindingRecord.fromNodes(
      campus: campus, building: building, floor: floor, room: room,
    );
    setState(() {
      _roomId = roomId;
      _binding = record;
      _picking = false;
      _balance = null;
      _error = null;
      _needBind = false;
    });
    await _saveBinding(record);
    if (!mounted || !identical(_binding, record) || _picking) return;
    await _autoQuery(roomId: roomId);
  }

  String? _selectedBuildingName() {
    if (_buildingId == null) return null;
    for (final b in _buildings) {
      if (b.id == _buildingId) return b.name;
    }
    return null;
  }

  List<Widget> _buildingBlocks() {
    return [
      for (final group in electricityBuildingGroups(_buildings)) ...[
        elDialogGroupHeader(context, group.label),
        AppSegmentedControl<int>(
          axis: Axis.vertical,
          emptySelectionAllowed: true,
          segments: [
            for (final building in group.buildings)
              ButtonSegment(
                value: building.node.id,
                label: Text(building.displayName),
              ),
          ],
          selected: {
            if (group.buildings.any((building) => building.node.id == _buildingId))
              _buildingId!,
          },
          onSelectionChanged: (selection) => Navigator.of(context).pop(
            selection.isEmpty ? _buildingId : selection.single,
          ),
        ),
      ],
    ];
  }

  List<Widget> _roomBlocks(List<FloorGroup> groups) {
    return [
      for (final group in groups) ...[
        elDialogGroupHeader(context, group.floorName),
        AppSegmentedControl<int>(
          axis: Axis.vertical,
          emptySelectionAllowed: true,
          segments: [
            for (final room in group.rooms)
              ButtonSegment(value: room.id, label: Text(room.name)),
          ],
          selected: {
            if (group.rooms.any((room) => room.id == _roomId)) _roomId!,
          },
          onSelectionChanged: (selection) => Navigator.of(context).pop(
            selection.isEmpty ? _roomId : selection.single,
          ),
        ),
      ],
    ];
  }

  // ---------- 页面布局 ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: paneAppBar(context, title: const Text('宿舍电费'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          // 学号沿用当前登录账号（用户 2026-09-19 裁定：「不显示学号输入框，
          // 不显示『我的宿舍』文本，直接显示我的宿舍卡片」）——不再给手改入口，
          // 页面第一屏就是宿舍卡。换账号走顶部账号切换。
          _buildDormCard(context),
          if (_picking) ...[
            const SizedBox(height: 20),
            _sectionLabel(context, '更换宿舍'),
            const SizedBox(height: 10),
            if (_loadingCampuses)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_campuses.isNotEmpty) ...[
              AppSegmentedControl<int>(
                axis: Axis.vertical,
                segments: [
                  for (final campus in _campuses)
                    ButtonSegment(value: campus.id, label: Text(campus.name)),
                ],
                selected: _campusId == null ? const <int>{} : {_campusId!},
                onSelectionChanged: (selection) =>
                    _onCampusSelected(selection.single),
              ),
              if (_campusId != null) ...[
                const SizedBox(height: 12),
                elSelectCard(
                  context: context,
                  icon: Icons.apartment_outlined,
                  selected: _buildingId != null,
                  loading: _loadingBuildings,
                  value: _selectedBuildingName(),
                  placeholder: '点击选择楼栋',
                  onTap: _pickBuilding,
                ),
              ],
              if (_buildingId != null) ...[
                const SizedBox(height: 12),
                elSelectCard(
                  context: context,
                  icon: Icons.door_sliding_outlined,
                  selected: _roomId != null,
                  loading: _loadingRooms,
                  value: _roomId == null ? null : _selectedRoomLabel(),
                  placeholder: '点击选择房间',
                  onTap: _pickRoom,
                ),
              ],
            ],
          ],
          const SizedBox(height: 24),
          _buildResult(context),
          if (_binding != null && _records != null &&
              (_balance != null || (_queryPurpose?.readRecordsOnBalanceFailure ?? false))) ...[
            const SizedBox(height: 24),
            _sectionLabel(context, '充值记录'),
            const SizedBox(height: 10),
            _buildRecords(context),
          ],
        ],
      ),
    );
  }

  /// 充值记录区块：余额下的小卡列表（金额 + 支付方式/备注 + 时间）。
  Widget _buildRecords(BuildContext context) {
    final queryId = _queryId;
    final target = _queryTarget;
    final result = _records;
    if (target == null || result == null) return const SizedBox.shrink();
    return result.when(
      loading: () => const AppLoadingState(
        compact: true, message: '正在查询充值记录…',
      ),
      error: (error, _) => AppErrorState(
        compact: true,
        title: ChargingRecord.errorTitle,
        error: error is ElectricityChargingRecordsException
            ? error : '充值记录暂时不可用。',
        retryLabel: ChargingRecord.retryLabel,
        onRetry: () {
          if (_records?.hasError ?? false) _loadRecords(target, queryId);
        },
      ),
      data: (records) => _buildRecordList(context, records),
    );
  }

  Widget _buildRecordList(BuildContext context, List<ChargingRecord> records) {
    final scheme = Theme.of(context).colorScheme;
    if (records.isEmpty) {
      return const AppEmptyState(
        compact: true,
        icon: Icons.receipt_long_outlined,
        message: ChargingRecord.emptyText,
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          for (var i = 0; i < records.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 0.6, color: scheme.outlineVariant),
            elBuildRecordRow(context, records[i]),
          ],
        ],
      ),
    );
  }

  /// 宿舍卡：已绑定 → 显示宿舍串，点击更换；未绑定 → 提示点击选择。
  Widget _buildDormCard(BuildContext context) {
    final binding = _binding;
    return elSelectCard(
      context: context,
      icon: Icons.home_work_outlined,
      selected: binding != null,
      loading: false,
      value: binding?.display,
      placeholder: _picking ? '正在选择…' : '尚未绑定宿舍，点击选择',
      onTap: _picking ? null : _startPicking,
    );
  }

  Widget _sectionLabel(BuildContext context, String text) =>
      appSectionTitle(context, text: text);

  // ---------- 选择卡 ----------

  String? _selectedRoomLabel() {
    if (_roomId == null) return null;
    for (final group in _roomPicker?.visibleFloors ?? const <FloorGroup>[]) {
      for (final r in group.rooms) {
        if (r.id == _roomId) {
          return r.code == null || r.code!.isEmpty
              ? r.name
              : '${r.name} · 编码 ${r.code}';
        }
      }
    }
    return null;
  }

  // ---------- 结果 / 错误 ----------

  Widget _buildResult(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final error = _error;
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.tint(context, scheme.error, 0.05),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.tintBorder(context, scheme.error, 0.28),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 18, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    error,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_needBind) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _bindAndQuery,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                side: BorderSide(color: scheme.primary),
                foregroundColor: scheme.primary,
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              icon: const Icon(Icons.link, size: 18),
              label: Text(_bindingAction.label),
            ),
          ],
        ],
      );
    }

    final balance = _balance;
    if (balance == null) {
      if (_binding != null && _busy) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          ),
        );
      }
      if (_binding == null && !_picking) {
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
          decoration: BoxDecoration(
            color: AppColors.tint(context, scheme.primary, 0.04),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '点上方宿舍卡片选择或绑定宿舍后，将自动显示剩余电量。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final card = ElectricityBalanceCard(balance, rememberedRoom: _binding);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Text(
            ElectricityBalanceCard.title,
            style: TextStyle(
              fontSize: 12.5,
              letterSpacing: 1.2,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                card.value,
                style: TextStyle(
                  fontSize: 42,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                card.unit,
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('electricityRecharge'),
              onPressed: _busy || _loadingPayTypes ? null : _startRecharge,
              icon: _loadingPayTypes
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_card_outlined, size: 18),
              label: Text(_loadingPayTypes
                  ? '读取充值方式…' : ElectricityBalanceCard.rechargeLabel),
            ),
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  card.roomLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
