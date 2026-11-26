import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/electricity/data/datasources/electricity_remote_datasource.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/electricity/domain/electricity_recharge.dart';
import 'package:smarter_jxufe/features/electricity/presentation/electricity_recharge_sheet.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/features/electricity/presentation/widgets/electricity_widgets.dart';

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
  ElectricityRechargeIdentity? _serviceIdentity;

  List<RoomNode> _campuses = [];
  List<RoomNode> _buildings = [];
  List<FloorGroup> _floorGroups = [];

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

  /// 当前绑定房间的充值记录。
  List<ChargingRecord> _records = [];
  List<ElectricityPayType> _payTypes = [];
  bool _loadingPayTypes = false;
  bool _loadingRecords = false;

  ElectricityRemoteDataSource get _dataSource =>
      ref.read(electricityRemoteDataSourceProvider);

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

  Future<({String account, ElectricityRechargeIdentity? identity})>
  _resolveServiceContext() async {
    final cachedAccount = _serviceAccount;
    if (cachedAccount != null) {
      return (account: cachedAccount, identity: _serviceIdentity);
    }

    final guid = await ref.read(platformGuidProvider.future);
    if (guid == null || guid.trim().isEmpty) {
      return (account: _originalUsername, identity: null);
    }
    final identity = await _dataSource.fetchRechargeIdentity(guid);
    final account = await _dataSource.fetchRechargeAccount(identity);
    if (mounted) {
      setState(() {
        _serviceIdentity = identity;
        _serviceAccount = account;
        _usernameController.text = account;
      });
    }
    return (account: account, identity: identity);
  }

  Future<void> _restoreBinding() async {
    final ({String account, ElectricityRechargeIdentity? identity}) serviceContext;
    try {
      serviceContext = await _resolveServiceContext();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = elMessageOf(e));
      return;
    }
    final username = serviceContext.account;
    if (username.isEmpty) return;
    try {
      final box = await ref.read(electricityBindingBoxProvider.future);
      final raw = box.get(username) ?? box.get(_originalUsername);
      if (raw == null || !mounted) return;
      final json = jsonDecode(raw);
      if (json is! Map) return;
      final record = RoomBindingRecord.fromJson(
        json.map((k, v) => MapEntry(k.toString(), v)),
      );
      if (record.roomId <= 0 || !mounted) return;
      final rechargeRoom = serviceContext.identity == null
          ? null
          : await _dataSource.fetchBoundRechargeRoom(
              username: username,
              identity: serviceContext.identity!,
            );
      if (!mounted) return;
      setState(() {
        _binding = record;
        _picking = false;
        _balance = null;
        _error = null;
        _needBind = false;
        _records = [];
      });
      await _autoQuery(
        roomId: rechargeRoom?.id ?? record.roomId,
        usernameOverride: username,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = elMessageOf(e);
        _needBind = e is ElectricityApiException &&
            elMessageOf(e).contains('未绑定');
      });
    }
  }

  Future<void> _saveBinding(RoomBindingRecord record) async {
    try {
      final box = await ref.read(electricityBindingBoxProvider.future);
      await box.put(_username(), jsonEncode(record.toJson()));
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
      _floorGroups = [];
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
      _floorGroups = [];
      _roomId = null;
      _error = null;
    });
    try {
      final groups = await _dataSource.fetchRoomsGroupedByFloor(buildingId);
      if (!mounted) return;
      setState(() {
        _floorGroups = groups;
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
  Future<void> _autoQuery({required int roomId, String? usernameOverride}) async {
    final username = usernameOverride ?? _username();
    if (username.isEmpty) {
      _showError('请输入学号');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _needBind = false;
      _balance = null;
    });
    try {
      final balance = await _dataSource.fetchBalance(
        username: username,
        roomId: roomId,
      );
      if (!mounted) return;
      setState(() {
        _balance = balance;
        _busy = false;
      });
      await _loadRecords(roomId);
    } catch (e) {
      if (!mounted) return;
      final message = elMessageOf(e);
      setState(() {
        _busy = false;
        _error = message;
        _needBind = e is ElectricityApiException && message.contains('未绑定');
      });
    }
  }

  /// 拉取当前绑定房间的充值记录（成功后调用；失败静默，不打断查询结果）。
  Future<void> _loadPayTypes() async {
    if (_loadingPayTypes) return;
    setState(() => _loadingPayTypes = true);
    try {
      final types = await _dataSource.fetchRechargeTypes();
      if (!mounted) return;
      setState(() {
        _payTypes = types;
        _loadingPayTypes = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingPayTypes = false);
    }
  }

  Future<void> _startRecharge() async {
    if (_binding == null || _balance == null) return;
    await _loadPayTypes();
    if (!mounted) return;
    if (_payTypes.isEmpty) {
      _showError('校方当前未返回可用的电费充值方式');
      return;
    }
    final ElectricityRechargeIdentity identity;
    final ElectricityBoundRechargeRoom rechargeRoom;
    final String serviceAccount;
    try {
      final serviceContext = await _resolveServiceContext();
      final resolvedIdentity = serviceContext.identity;
      if (resolvedIdentity == null) {
        throw const ElectricityApiException(-1, '未配置微信平台标识（GUID）');
      }
      identity = resolvedIdentity;
      serviceAccount = serviceContext.account;
      rechargeRoom = await _dataSource.fetchBoundRechargeRoom(
        username: serviceAccount,
        identity: identity,
      );
    } catch (e) {
      _showError(elMessageOf(e));
      return;
    }
    if (!mounted) return;
    final roomName = rechargeRoom.displayName.isEmpty
        ? _binding!.display
        : rechargeRoom.displayName;
    final request = await showElectricityRechargeSheet(
      context,
      account: serviceAccount,
      room: roomName,
      minAmount: rechargeRoom.minAmount,
      payTypes: _payTypes,
    );
    if (request == null || !mounted) return;
    if (request.payType.key != 'card') {
      _showError('微信支付需要原生支付 SDK，当前版本暂不能发起');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.credit_card_outlined),
        title: const Text('确认校园卡充值？'),
        content: Text(
          '将从校园卡余额扣除 ${electricityAmountText(request.amount)} 元，\n'
          '为 $roomName 充值电费。提交后由校方直接处理，请确认金额无误。',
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
            child: Text('确认扣款 ${electricityAmountText(request.amount)} 元'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _payElectricityByCard(
      request,
      identity: identity,
      rechargeRoom: rechargeRoom,
      serviceAccount: serviceAccount,
    );
  }

  Future<void> _payElectricityByCard(
    ElectricityRechargeRequest request, {
    required ElectricityRechargeIdentity identity,
    required ElectricityBoundRechargeRoom rechargeRoom,
    required String serviceAccount,
  }) async {
    setState(() => _busy = true);
    try {
      final remark = await _dataSource.payByCampusCard(
        identity: identity,
        roomId: rechargeRoom.id,
        amount: request.amount,
        payType: request.payType,
      );
      if (!mounted) return;
      setState(() => _busy = false);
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
      await _autoQuery(
        roomId: rechargeRoom.id,
        usernameOverride: serviceAccount,
      );
      await _loadRecords(rechargeRoom.id, usernameOverride: serviceAccount);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = elMessageOf(e);
      });
    }
  }

  Future<void> _loadRecords(int roomId, {String? usernameOverride}) async {
    final username = usernameOverride ?? _username();
    if (username.isEmpty || _loadingRecords) return;
    setState(() => _loadingRecords = true);
    try {
      final (records, _) = await _dataSource.fetchChargingRecords(
        username: username,
        roomId: roomId,
        pageSize: 20,
      );
      if (!mounted) return;
      setState(() {
        _records = records;
        _loadingRecords = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingRecords = false;
      });
    }
  }

  /// 「绑定到当前房间并查询」：把当前学号绑定到目标房间后重查。
  Future<void> _bindAndQuery() async {
    final username = _username();
    final targetRoomId = _binding?.roomId ?? _roomId;
    if (username.isEmpty || targetRoomId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _dataSource.bindRoom(username: username, roomId: targetRoomId);
      final serviceContext = await _resolveServiceContext();
      final rechargeRoom = serviceContext.identity == null
          ? null
          : await _dataSource.fetchBoundRechargeRoom(
              username: serviceContext.account,
              identity: serviceContext.identity!,
            );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('绑定成功，正在查询电量...')));
      await _autoQuery(
        roomId: rechargeRoom?.id ?? targetRoomId,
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
    final selected = await _showPicker<int>(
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
    if (_loadingRooms) return;
    if (!_floorGroups.any((g) => g.rooms.isNotEmpty)) {
      _showError('该楼栋暂无房间数据');
      return;
    }
    final roomId = await _showPicker<int>(
      title: '选择房间',
      subtitle: '房号按楼层聚合',
      blocks: _roomBlocks(),
    );
    if (roomId == null || !mounted) return;
    // 组装本地记忆记录并落盘。
    String? floorName;
    int? floorId;
    String? roomName;
    for (final g in _floorGroups) {
      for (final r in g.rooms) {
        if (r.id == roomId) {
          floorName = g.floorName;
          floorId = g.floorId;
          roomName = r.name;
        }
      }
    }
    final record = RoomBindingRecord(
      campusId: _campusId ?? 0,
      buildingId: _buildingId ?? 0,
      floorId: floorId ?? 0,
      roomId: roomId,
      campusName: _campusName(),
      buildingName: _selectedBuildingName() ?? '',
      floorName: floorName ?? '',
      roomName: roomName ?? '',
    );
    setState(() {
      _roomId = roomId;
      _binding = record;
      _picking = false;
      _balance = null;
      _error = null;
      _needBind = false;
      _records = [];
    });
    await _saveBinding(record);
    await _autoQuery(roomId: roomId);
  }

  String _campusName() {
    for (final c in _campuses) {
      if (c.id == _campusId) return c.name;
    }
    return '';
  }

  String? _selectedBuildingName() {
    if (_buildingId == null) return null;
    for (final b in _buildings) {
      if (b.id == _buildingId) return b.name;
    }
    return null;
  }

  List<MapEntry<String, List<RoomNode>>> _groupedBuildings() {
    final order = <String>[];
    final map = <String, List<RoomNode>>{};
    for (final b in _buildings) {
      final key = elBuildingGroupKey(b.name);
      if (!map.containsKey(key)) {
        map[key] = [];
        order.add(key);
      }
      map[key]!.add(b);
    }
    return [
      for (final key in order) MapEntry(key, elSortBuildingGroup(map[key]!)),
    ];
  }

  // ---------- 窗口式选择浮窗 ----------

  Future<T?> _showPicker<T>({
    required String title,
    String? subtitle,
    required List<Widget> blocks,
  }) {
    return showDialog<T>(
      context: context,
      builder: (dialogContext) {
        final size = MediaQuery.of(dialogContext).size;
        final width = size.width > Breakpoints.narrow ? 480.0 : size.width - 48;
        final height = size.height * 0.72;
        final scheme = Theme.of(dialogContext).colorScheme;
        final text = Theme.of(dialogContext).textTheme;
        return Dialog(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width, maxHeight: height),
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 16, thickness: 0.6),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
                      children: blocks,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildingBlocks() {
    return [
      for (final group in _groupedBuildings()) ...[
        elDialogGroupHeader(context, group.key),
        AppSegmentedControl<int>(
          axis: Axis.vertical,
          emptySelectionAllowed: true,
          segments: [
            for (final building in group.value)
              ButtonSegment(
                value: building.id,
                label: Text(elBuildingShortName(building.name)),
              ),
          ],
          selected: {
            if (group.value.any((building) => building.id == _buildingId))
              _buildingId!,
          },
          onSelectionChanged: (selection) => Navigator.of(context).pop(
            selection.isEmpty ? _buildingId : selection.single,
          ),
        ),
      ],
    ];
  }

  List<Widget> _roomBlocks() {
    final groups = _floorGroups
        .where((g) => g.rooms.isNotEmpty)
        .toList(growable: false);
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
          if (_binding != null && _balance != null) ...[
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
    final scheme = Theme.of(context).colorScheme;
    if (_loadingRecords && _records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_records.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              '暂无充值记录',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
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
          for (var i = 0; i < _records.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 0.6, color: scheme.outlineVariant),
            elBuildRecordRow(context, _records[i]),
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
    for (final group in _floorGroups) {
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
              label: Text(_binding != null ? '绑定该宿舍并查询' : '绑定到当前房间并查询'),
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
            '剩余电量',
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
                balance.balance,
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
                balance.unit,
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
              label: Text(_loadingPayTypes ? '读取充值方式…' : '充值电费'),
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
                  _binding?.display ?? balance.roomNo,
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
