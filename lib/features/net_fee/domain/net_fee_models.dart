/// 网费数据来源。
enum NetFeeSource {
  /// 智慧江财小程序实时校园网计费源（需平台 GUID → 加密 userId）。
  wxLive('实时计费源'),

  /// 门户个人数据中心概览源（人事表口径，非实时；免配置兜底）。
  portal('门户概览'),

  /// 无任何可用来源。
  none('未接入');

  const NetFeeSource(this.label);

  /// 面向用户的短标签。
  final String label;
}

/// 网费余额（小程序计费源口径，单位：元）。
class NetFeeAccount {
  final double balance;

  /// 账号学号（接口回显）。
  final String username;

  const NetFeeAccount({required this.balance, required this.username});
}

/// 网费充值记录（计费源仅有充值明细，无扣费明细）。
class NetFeeRecord {
  final int payId;
  final String businessType;
  final String feeType;
  final double payMoney;
  final String account;
  final DateTime paidAt;
  final String? remark;

  const NetFeeRecord({
    required this.payId,
    required this.businessType,
    required this.feeType,
    required this.payMoney,
    required this.account,
    required this.paidAt,
    this.remark,
  });

  ({String title, String paidAtText, String amountText}) get display {
    final type = feeType.isNotEmpty ? feeType : businessType;
    final title = type.contains('储值') || type.contains('充值')
        ? '校园网充值'
        : type.isEmpty ? '校园网记录' : type;
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${paidAt.year}-${two(paidAt.month)}-${two(paidAt.day)}';
    final time = '${two(paidAt.hour)}:${two(paidAt.minute)}';
    return (
      title: title,
      paidAtText: '$date $time',
      amountText: '+${fmtYuan(payMoney)} 元',
    );
  }

  Map<String, dynamic> toJson() => {
    'pay_id': payId,
    'business_type': businessType,
    'fee_type': feeType,
    'pay_money': payMoney,
    'account': account,
    'pay_time': paidAt.toIso8601String(),
    'remark': remark,
  };

  factory NetFeeRecord.fromJson(Map<String, dynamic> json) {
    return NetFeeRecord(
      payId: (json['pay_id'] is num)
          ? (json['pay_id'] as num).toInt()
          : int.tryParse(json['pay_id']?.toString() ?? '') ?? 0,
      businessType: json['business_type']?.toString() ?? '',
      feeType: json['fee_type']?.toString() ?? '',
      payMoney: (json['pay_money'] is num)
          ? (json['pay_money'] as num).toDouble()
          : double.tryParse(json['pay_money']?.toString() ?? '') ?? 0,
      account: json['account']?.toString() ?? '',
      paidAt: _parsePaidAt(json['pay_time']?.toString() ?? ''),
      remark: json['remark']?.toString(),
    );
  }
}

DateTime _parsePaidAt(String raw) =>
    DateTime.tryParse(raw.replaceFirst(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);

/// 网费双源汇总结果。
class NetFeeSummary {
  static const rechargeLabel = '充值';
  static const recordsChangedLabel = '记录已更新';

  /// 实际展示来源。
  final NetFeeSource source;

  /// 是否已配置平台 GUID（实时源可用前提）。
  final bool hasGuid;

  /// 余额（元）；无任何可用源时为 null。
  final double? balance;

  /// 账号学号。
  final String? username;

  /// The real-time billing response's username, without the card's UI fallback.
  /// Absent on portal results, old snapshots and responses without a username.
  final String? billingUsername;

  /// 充值记录（仅实时源返回；门户兜底为空）。
  final List<NetFeeRecord> records;

  /// 配置了 GUID 但实时源拉取失败的原因（已自动回退门户）。
  final String? liveError;

  /// Delta from the last successful balance for the same account and source.
  final double? balanceChange;

  /// Background refresh failure while [balance] still comes from the cache.
  final String? refreshError;

  /// Whether this summary is stale local data rather than a remote success.
  final bool isCached;

  /// Most recent successful fetch; never advanced by an offline fallback.
  final DateTime? fetchedAt;

  /// Opaque identity used to reject a previous value after a query switch.
  final String? snapshotKey;

  /// The displayed recharge history changed relative to the prior snapshot.
  final bool recordsChanged;

  const NetFeeSummary({
    required this.source,
    required this.hasGuid,
    this.balance,
    this.username,
    this.billingUsername,
    this.records = const [],
    this.liveError,
    this.balanceChange,
    this.refreshError,
    this.isCached = false,
    this.fetchedAt,
    this.snapshotKey,
    this.recordsChanged = false,
  });

  bool get canOpenRecharge => username?.trim().isNotEmpty == true;

  Map<String, dynamic> toJson() => {
    'source': source.name,
    'hasGuid': hasGuid,
    'balance': balance,
    'username': username,
    if (billingUsername != null) 'billingUsername': billingUsername,
    'records': records.map((record) => record.toJson()).toList(),
  };

  factory NetFeeSummary.fromJson(Map<String, dynamic> json) {
    final sourceName = json['source'];
    final source = NetFeeSource.values.where((value) => value.name == sourceName);
    final rawRecords = json['records'];
    final billingUsername = json['billingUsername'];
    return NetFeeSummary(
      source: source.isEmpty ? NetFeeSource.none : source.first,
      hasGuid: json['hasGuid'] == true,
      balance: (json['balance'] as num?)?.toDouble(),
      username: json['username']?.toString(),
      billingUsername: billingUsername is String ? billingUsername : null,
      records: rawRecords is List
          ? rawRecords
                .whereType<Map>()
                .map((record) => NetFeeRecord.fromJson(Map<String, dynamic>.from(record)))
                .toList(growable: false)
          : const [],
      isCached: true,
    );
  }

  NetFeeSummary copyWith({
    NetFeeSource? source,
    bool? hasGuid,
    double? balance,
    String? username,
    List<NetFeeRecord>? records,
    String? liveError,
    double? balanceChange,
    String? refreshError,
    bool? isCached,
    DateTime? fetchedAt,
    String? snapshotKey,
    bool? recordsChanged,
    bool clearBalanceChange = false,
    bool clearRefreshError = false,
  }) => NetFeeSummary(
    source: source ?? this.source,
    hasGuid: hasGuid ?? this.hasGuid,
    balance: balance ?? this.balance,
    username: username ?? this.username,
    billingUsername: billingUsername,
    records: records ?? this.records,
    liveError: liveError ?? this.liveError,
    balanceChange: clearBalanceChange
        ? null
        : balanceChange ?? this.balanceChange,
    refreshError: clearRefreshError ? null : refreshError ?? this.refreshError,
    isCached: isCached ?? this.isCached,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    snapshotKey: snapshotKey ?? this.snapshotKey,
    recordsChanged: recordsChanged ?? this.recordsChanged,
  );
}

/// 稳定的网费卡片文案；加载中的遮蔽由前端决定。
extension NetFeeSummaryDisplay on NetFeeSummary {
  /// An empty section is visible only when a successful refresh removed records.
  ({String title, String? updateText, String? emptyText})? recordsSection({
    bool refreshing = false,
  }) {
    final changed = !refreshing && !isCached && recordsChanged;
    if (records.isEmpty && !changed) return null;
    return (
      title: '充值记录',
      updateText: changed ? NetFeeSummary.recordsChangedLabel : null,
      emptyText: records.isEmpty ? '暂无充值记录' : null,
    );
  }

  String get sourceText => source == NetFeeSource.none
      ? '暂无可用数据源'
      : '当前数据源：${source.label}${hasGuid ? '' : '（免配置）'}';

  String get liveSourceActionLabel => hasGuid ? '实时源配置' : '启用实时源';

  String? get liveSourceSetupText {
    if (hasGuid) return null;
    final prefix = source == NetFeeSource.portal && balance != null
        ? '未配置微信平台标识，当前余额来自门户个人数据中心（非实时计费）。'
        : '未配置微信平台标识，当前无法查询实时计费。';
    return '$prefix\n填写平台标识后，可获取实时余额与充值记录。';
  }

  String? get balanceSourceText => switch (source) {
    NetFeeSource.wxLive => '实时校园网计费源',
    NetFeeSource.portal => '门户概览口径（非实时）',
    NetFeeSource.none => null,
  };

  String? get balanceChangeText {
    final change = balanceChange;
    if (change == null) return null;
    final direction = change > 0 ? '增加' : '减少';
    return '较上次$direction ${fmtYuan(change.abs())} 元';
  }

  String? get updatedAtText {
    final time = fetchedAt?.toLocal();
    if (time == null) return null;
    final clock = [time.hour, time.minute, time.second]
        .map((part) => part.toString().padLeft(2, '0'))
        .join(':');
    return '更新于 $clock';
  }

  // 离线读取同一份快照不等于刷新失败。
  String? get refreshFailureText => isCached && refreshError != null
      ? '更新失败，当前显示缓存余额'
      : null;

  String? get liveSourceWarningText => !hasGuid || liveError == null
      ? null
      : source == NetFeeSource.portal
      ? '实时计费源不可用，当前显示门户概览余额。'
      : '实时计费源不可用。';
}

/// 金额展示：整数不带小数位（50 → '50'），小数保留最短形式（12.5 → '12.5'）。
String fmtYuan(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toString();
}
