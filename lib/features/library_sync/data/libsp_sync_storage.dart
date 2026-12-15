/// 图书馆订阅词云同步 · GUI/CLI 共用的本地状态与节流闸门。
///
/// 口径（Q12）：
/// - **opt-in**：默认关闭；开启时界面必须逐项列出会同步的内容（含宿舍房间号）。
/// - **防抖 60s**：改动后只在最后一次变更满 60 秒才自动上传（沿用本仓
///   §3「数据更新最小间隔 1 分钟」的既有口径，不引入新概念）。
/// - **每日上限**：自动上传按天计数，超过就只允许手动同步 —— 别把图书馆服务器
///   当草稿纸（一次同步 ≈ 14 片写入 + 逐片读回 + 对账，约 30 次请求）。
/// - **窗口起点 = 上一次真的写成功**（不是「发出请求」）：网络抖动不该封锁窗口，
///   否则一次失败会让人一分钟内连重试都做不了（与畅想之星闸门同一条教训）。
library;

import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/library_sync/data/libsp_payload.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_chunk.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';

/// 同步偏好的 box 名。
const String libspSyncPrefsBoxName = 'libspSyncPrefs';

/// 单 key（整份状态一个 JSON）。
const String _prefsKey = 'state';

/// 自动上传的最小间隔（防抖窗口）。
const Duration libspMinUploadInterval = Duration(seconds: 60);

/// 自动上传的每日次数上限（手动同步不受限）。
const int libspDailyUploadLimit = 20;

/// Consent copy shared verbatim by the GUI and CLI.
const String kLibspSyncDisclosureTitle = '同步会用到图书馆的「我的订阅」';
const String kLibspSyncIncludesTitle = '会同步这些内容：';
const String kLibspSyncExcludesTitle = '不会同步：';
const String kLibspSyncEnableLabel = '知道了，开启';

const List<String> kLibspSyncDisclosureItems = <String>[
  '外观（深色模式）、校区、主页布局、校历三个开关、入馆教育模式',
  '电费绑定：校区 + 宿舍房间号',
  '分数估计：课程名、课程代码、平时占比、学分、各分项与分值、目标分、期末分、课程备注、截止日期',
  '综测里你自己填写的各项分值',
];

const List<String> kLibspSyncExcludedItems = <String>[
  '登录令牌（教务、畅想之星、数据中台等，换机本就该重新登录）',
  '课程备忘录的文字与图片',
  '可重新获取的缓存（成绩、课表、培养方案、学籍）',
  '设备标识（小程序 GUID）与桌面小组件配置',
];

const String kLibspSyncStorageNote =
    '数据会以「勿删！智慧er江财云同步信息：…」开头的订阅词形式存在图书馆「我的订阅」里'
    '（约 20 条，占你订阅列表的一部分）。你能在图书馆网站看到并删除它们；'
    'App 会在下次同步时把缺的补回。你自己原来的订阅词一条都不会被改动。';

const String kLibspSyncClearTitle = '清除云端的同步数据？';
const String kLibspSyncClearLabel = '清除';

const String kLibspSyncClearExplanation =
    '会把 App 写在图书馆「我的订阅」里的全部同步词删掉，并当场读回对账。\n'
    '你自己原来的订阅词不受影响；参与同步的本机数据也不受影响。\n'
    '清理不会关闭自动同步；如果仍开启，之后的本机改动可能再次上传。';

const String kLibspSyncRestoreTitle = '从云端恢复？';
const String kLibspSyncRestoreLabel = '覆盖本机数据';
const String kLibspSyncRestoredMessage = '已从云端恢复';

const String kLibspSyncRestoreScope = '恢复会覆盖本机的分数估计与这几项偏好。';

const String kLibspSyncRestoreGuard = '本机当前数据会先上传留档；留档失败则不会恢复';

const String kLibspSyncRestoreBackup =
    '$kLibspSyncRestoreGuard。万一恢复错了，可以从留档找回恢复前的数据。';

enum LibspUploadStatus { confirmed, unconfirmed }

enum LibspLocalChanges { unknown, different, unchanged }

/// Historical upload receipt, not a comparison of current local/cloud data.
class LibspUploadReceipt {
  const LibspUploadReceipt({
    required this.status,
    required this.finishedAt,
    required this.automatic,
    this.verifiedCopies,
    this.trim,
  });

  final LibspUploadStatus status;
  final int finishedAt;
  final bool automatic;
  final int? verifiedCopies;
  final LibspTrimReport? trim;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'finishedAt': finishedAt,
    'automatic': automatic,
    if (verifiedCopies != null) 'verifiedCopies': verifiedCopies,
    if (trim != null) 'trim': trim!.toJson(),
  };

  static LibspUploadReceipt? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final status = switch (raw['status']) {
      'confirmed' => LibspUploadStatus.confirmed,
      'unconfirmed' => LibspUploadStatus.unconfirmed,
      _ => null,
    };
    final finishedAt = _timeOf(raw['finishedAt']);
    final automatic = raw['automatic'];
    if (status == null || finishedAt == null || automatic is! bool) return null;
    final copies = _intOf(raw['verifiedCopies']);
    return LibspUploadReceipt(
      status: status,
      finishedAt: finishedAt,
      automatic: automatic,
      verifiedCopies: status == LibspUploadStatus.confirmed && copies != null
          ? copies.clamp(1, kLibspSlots)
          : null,
      trim: status == LibspUploadStatus.confirmed && raw['trim'] is Map
          ? LibspTrimReport.fromJson(raw['trim'])
          : null,
    );
  }
}

/// 持久化的同步状态。
class LibspSyncState {
  const LibspSyncState({
    this.enabled = false,
    this.lastUploadedAt,
    this.lastCloudGeneratedAt,
    this.lastError,
    this.lastUploadResult,
    this.dailyCount = 0,
    this.dailyCountDay,
  });

  /// 用户是否开启同步（opt-in）。
  final bool enabled;

  /// 上次**成功**写入云端的时刻（epoch ms）。
  final int? lastUploadedAt;

  /// 云端最新一版的生成时刻（对账用）。
  final int? lastCloudGeneratedAt;

  /// 上次失败原因（成功即清空）。
  final String? lastError;

  /// 本安装上最近一次记录到的上传结果。旧版状态没有此字段。
  final LibspUploadReceipt? lastUploadResult;

  /// 当天自动上传次数。
  final int dailyCount;

  /// 计数归属日（`yyyyMMdd`）。
  final int? dailyCountDay;

  LibspSyncState copyWith({
    bool? enabled,
    Object? lastUploadedAt = _sentinel,
    Object? lastCloudGeneratedAt = _sentinel,
    Object? lastError = _sentinel,
    Object? lastUploadResult = _sentinel,
    int? dailyCount,
    int? dailyCountDay,
  }) => LibspSyncState(
    enabled: enabled ?? this.enabled,
    lastUploadedAt: identical(lastUploadedAt, _sentinel)
        ? this.lastUploadedAt
        : lastUploadedAt as int?,
    lastCloudGeneratedAt: identical(lastCloudGeneratedAt, _sentinel)
        ? this.lastCloudGeneratedAt
        : lastCloudGeneratedAt as int?,
    lastError: identical(lastError, _sentinel) ? this.lastError : lastError as String?,
    lastUploadResult: identical(lastUploadResult, _sentinel)
        ? this.lastUploadResult
        : lastUploadResult as LibspUploadReceipt?,
    dailyCount: dailyCount ?? this.dailyCount,
    dailyCountDay: dailyCountDay ?? this.dailyCountDay,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'lastUploadedAt': lastUploadedAt,
    'lastCloudGeneratedAt': lastCloudGeneratedAt,
    'lastError': lastError,
    'lastUploadResult': lastUploadResult?.toJson(),
    'dailyCount': dailyCount,
    'dailyCountDay': dailyCountDay,
  };

  static LibspSyncState fromJson(Object? raw) {
    if (raw is! Map) return const LibspSyncState();
    return LibspSyncState(
      enabled: raw['enabled'] == true,
      lastUploadedAt: _timeOf(raw['lastUploadedAt']),
      lastCloudGeneratedAt: _timeOf(raw['lastCloudGeneratedAt']),
      lastError: raw['lastError'] is String ? raw['lastError'] as String : null,
      lastUploadResult: LibspUploadReceipt.fromJson(raw['lastUploadResult']),
      dailyCount: (_intOf(raw['dailyCount']) ?? 0).clamp(0, libspDailyUploadLimit),
      dailyCountDay: _intOf(raw['dailyCountDay']),
    );
  }
}

const Object _sentinel = Object();

int? _intOf(Object? v) => v is num && v.isFinite ? v.toInt() : null;

int? _timeOf(Object? v) {
  final ms = _intOf(v);
  return ms != null && ms >= 0 && ms <= 8640000000000000 ? ms : null;
}

enum LibspAutoUploadBlock {
  disabled, cooldown, dailyLimit, unchanged, comparisonUnavailable,
}

/// 闸门（纯逻辑，可单测）：防抖 + 每日上限 + 手动豁免。
class LibspSyncGate {
  const LibspSyncGate({
    this.minInterval = libspMinUploadInterval,
    this.dailyLimit = libspDailyUploadLimit,
  });

  final Duration minInterval;
  final int dailyLimit;

  /// 是否允许这次**自动**上传（手动同步不走这里）。
  bool allowsAuto(LibspSyncState state, DateTime now) =>
      automaticUploadBlock(state, now) == null;

  LibspAutoUploadBlock? automaticUploadBlock(LibspSyncState state, DateTime now) {
    if (!state.enabled) return LibspAutoUploadBlock.disabled;
    if (remainingCooldown(state, now) > Duration.zero) {
      return LibspAutoUploadBlock.cooldown;
    }
    if (remainingToday(state, now) == 0) return LibspAutoUploadBlock.dailyLimit;
    return null;
  }

  /// 还要等多久才允许自动上传（已允许 → `Duration.zero`）。
  Duration remainingCooldown(LibspSyncState state, DateTime now) {
    final last = state.lastUploadedAt;
    if (last == null) return Duration.zero;
    final elapsed = now.difference(DateTime.fromMillisecondsSinceEpoch(last));
    if (elapsed >= minInterval) return Duration.zero;
    return minInterval - elapsed;
  }

  /// 今天还能自动上传几次。
  int remainingToday(LibspSyncState state, DateTime now) =>
      (dailyLimit - _countToday(state, now)).clamp(0, dailyLimit);

  /// 记录一次成功上传后的新状态（跨天自动归零计数）。
  LibspSyncState afterUpload(
    LibspSyncState state,
    DateTime now, {
    int? cloudGeneratedAt,
    bool auto = true,
  }) => state.copyWith(
    lastUploadedAt: now.millisecondsSinceEpoch,
    lastCloudGeneratedAt: cloudGeneratedAt,
    lastError: null,
    dailyCount: _countToday(state, now) + (auto ? 1 : 0),
    dailyCountDay: _dayKey(now),
  );

  int _countToday(LibspSyncState state, DateTime now) =>
      state.dailyCountDay == _dayKey(now) ? state.dailyCount : 0;

  static int _dayKey(DateTime t) => t.year * 10000 + t.month * 100 + t.day;
}

/// 单份全局偏好，沿用旧版 Hive 箱与 JSON 格式。
class LibspSyncStorage {
  LibspSyncStorage(this._box);

  final Box<String> _box;
  static const gate = LibspSyncGate();

  static final _validFingerprint = RegExp(r'^[0-9a-f]{64}$');

  String _baselineKey(String account) => 'fullUpload.v1.$account';

  /// Historical, account-scoped comparison. No cloud service or legacy claim.
  Future<LibspLocalChanges> compareLocal(
    String account,
    LibspLocalStore store,
  ) async {
    if (account.isEmpty) return LibspLocalChanges.unknown;
    final key = _baselineKey(account);
    final baseline = _box.get(key);
    if (baseline == null || !_validFingerprint.hasMatch(baseline)) {
      return LibspLocalChanges.unknown;
    }
    try {
      final local = libspContentFingerprint(
        prefs: await store.readPrefs(),
        courses: [for (final course in await store.readCourses()) sanitizeGeCourse(course)],
        zongce: await store.readZongceEntries(),
      );
      if (_box.get(key) != baseline) return LibspLocalChanges.unknown;
      return local == baseline ? LibspLocalChanges.unchanged : LibspLocalChanges.different;
    } catch (_) {
      return LibspLocalChanges.unknown;
    }
  }

  LibspSyncState read() {
    final raw = _box.get(_prefsKey);
    if (raw == null || raw.isEmpty) return const LibspSyncState();
    try {
      return LibspSyncState.fromJson(jsonDecode(raw));
    } on FormatException {
      return const LibspSyncState();
    }
  }

  Stream<LibspSyncState> watch() => _box.watch(key: _prefsKey).map((_) => read());

  Future<void> _update(LibspSyncState Function(LibspSyncState) change) =>
      _box.put(_prefsKey, jsonEncode(change(read()).toJson()));

  /// 开启 / 关闭同步。
  ///
  /// **关闭只停上传，不删云端**（Q13）：用户想清除要走「清除云端数据」。
  Future<void> setEnabled(bool value) =>
      _update((state) => state.copyWith(enabled: value));

  /// 显式手动上传不占用自动配额，但会重置冷却起点。
  Future<LibspSyncOutcome> upload({
    required Future<LibspSyncService> Function() service,
    required String account,
    required DateTime Function() clock,
    LibspSyncGate uploadGate = gate,
    void Function()? beforeRemoteWrite,
  }) => _upload(
    service: service,
    account: account,
    clock: clock,
    auto: false,
    uploadGate: uploadGate,
    beforeRemoteWrite: beforeRemoteWrite,
  );

  /// 只读资格检查，预览与执行共用；仅在基本闸门通过后核对账号和可选基线。
  Future<({LibspAutoUploadBlock? blocked, String? selected})>
  automaticUploadEligibility({
    required Future<String> Function() account,
    required DateTime Function() clock,
    LibspSyncGate uploadGate = gate,
    Future<LibspLocalChanges> Function(String account)? compare,
  }) async {
    final beforeAccount = uploadGate.automaticUploadBlock(read(), clock());
    if (beforeAccount != null) return (blocked: beforeAccount, selected: null);
    final selected = await account();
    final beforeComparison = uploadGate.automaticUploadBlock(read(), clock());
    if (beforeComparison != null) return (blocked: beforeComparison, selected: null);
    if (compare == null) return (blocked: null, selected: selected);
    final changes = await compare(selected);
    final block = uploadGate.automaticUploadBlock(read(), clock()) ?? switch (changes) {
      LibspLocalChanges.unchanged => LibspAutoUploadBlock.unchanged,
      LibspLocalChanges.unknown => LibspAutoUploadBlock.comparisonUnavailable,
      LibspLocalChanges.different => null,
    };
    return (blocked: block, selected: block == null ? selected : null);
  }

  /// GUI 生命周期和 CLI 单次触发共用：未通过闸门不装配远端服务。
  Future<({LibspAutoUploadBlock? blocked, LibspSyncOutcome? outcome})>
  uploadAutomatically({
    required Future<LibspSyncService> Function(String account) service,
    required Future<String> Function() account,
    required DateTime Function() clock,
    LibspSyncGate uploadGate = gate,
    Future<LibspLocalChanges> Function(String account)? compare,
    void Function()? beforeRemoteWrite,
  }) async {
    final eligibility = await automaticUploadEligibility(
      account: account, clock: clock, uploadGate: uploadGate, compare: compare,
    );
    final selected = eligibility.selected;
    if (selected == null) return (blocked: eligibility.blocked, outcome: null);
    final outcome = await _upload(
      service: () => service(selected),
      account: selected,
      clock: clock,
      auto: true,
      uploadGate: uploadGate,
      beforeRemoteWrite: beforeRemoteWrite,
    );
    return (blocked: null, outcome: outcome);
  }

  /// 两端统一记录结果；记录失败不改变远端结果。
  Future<LibspSyncOutcome> _upload({
    required Future<LibspSyncService> Function() service,
    required String account,
    required DateTime Function() clock,
    required bool auto,
    LibspSyncGate uploadGate = gate,
    void Function()? beforeRemoteWrite,
  }) async {
    final LibspSyncOutcome outcome;
    final DateTime started;
    Future<void> recordUnconfirmed() {
      final receipt = LibspUploadReceipt(
        status: LibspUploadStatus.unconfirmed,
        finishedAt: clock().millisecondsSinceEpoch,
        automatic: auto,
      );
      return _bestEffort((state) => state.copyWith(
        lastError: '同步失败',
        lastUploadResult: receipt,
      ), account: account);
    }
    try {
      final sync = await service();
      started = clock();
      outcome = await sync.upload(
        account: account,
        nowMs: started.millisecondsSinceEpoch,
        beforeRemoteWrite: beforeRemoteWrite,
      );
    } catch (_) {
      await recordUnconfirmed();
      rethrow;
    }
    if (outcome.ok) {
      final finished = clock();
      final receipt = LibspUploadReceipt(
        status: LibspUploadStatus.confirmed,
        finishedAt: finished.millisecondsSinceEpoch,
        automatic: auto,
        verifiedCopies: outcome.up?.slotsWritten.length,
        trim: outcome.up?.trim,
      );
      await _bestEffort(
        (state) => uploadGate.afterUpload(
          state,
          finished,
          cloudGeneratedAt: started.millisecondsSinceEpoch,
          auto: auto,
        ).copyWith(lastUploadResult: receipt),
        account: account,
        fullUploadFingerprint: outcome.fullUploadFingerprint,
      );
    } else {
      await recordUnconfirmed();
    }
    return outcome;
  }

  Future<LibspClearResult> clearCloud(
    LibspSyncService service, {
    required String account,
    void Function()? beforeRemoteWrite,
  }) async {
    final result = await service.clearCloud(beforeRemoteWrite: beforeRemoteWrite);
    if (result.clean) {
      await _bestEffort((state) => state.copyWith(
        lastUploadedAt: null,
        lastCloudGeneratedAt: null,
        lastError: null,
        lastUploadResult: null,
      ), account: account);
    }
    return result;
  }

  Future<void> _bestEffort(
    LibspSyncState Function(LibspSyncState) change, {
    required String account,
    String? fullUploadFingerprint,
  }) async {
    try {
      await _box.putAll({
        _prefsKey: jsonEncode(change(read()).toJson()),
        if (account.isNotEmpty) _baselineKey(account): fullUploadFingerprint ?? '',
      });
    } catch (_) {
      // 已完成的云端操作不能因本地记账失败被误报为未执行。
    }
  }
}
