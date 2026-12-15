import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/navigation/desktop_history_request.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/desktop_alert_check_receipt.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/desktop_chaoxing_check_receipt.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_session_snapshot.dart';
import 'package:uuid/uuid.dart';

export 'package:smarter_jxufe/core/navigation/desktop_history_request.dart';

/// The only fixed test notifications the Windows desktop host can dispatch.
enum DesktopTestNotification {
  alerts('alerts-test-send'),
  noticePush('notice-push-test-send');

  const DesktopTestNotification(this.operation);
  final String operation;
}

enum DesktopWindowAction {
  minimize, maximize, restore, hide, show, toggleMaximize;

  String get command => this == toggleMaximize ? 'toggle-maximize' : name;

  static DesktopWindowAction? fromCommand(String command) =>
      values.where((action) => action.command == command).firstOrNull;

  /// Only confirms the observed native state, not focus, animation or cause.
  bool matchesObservedState(Map<String, Object?> state) => switch (this) {
    minimize => state['minimized'] == true,
    maximize => state['visible'] == true &&
        state['maximized'] == true && state['minimized'] == false,
    restore => state['visible'] == true &&
        state['maximized'] == false && state['minimized'] == false,
    hide => state['visible'] == false,
    show => state['visible'] == true && state['minimized'] == false,
    toggleMaximize => switch (state['targetMaximized']) {
      true => maximize.matchesObservedState(state),
      false => restore.matchesObservedState(state),
      _ => false,
    },
  };
}

enum DesktopWindowCloseAction { close, quit }

typedef DesktopWindowResizeReceipt = ({
  bool accepted,
  bool executionConfirmed,
  String? reason,
  Map<String, Object?>? state,
});

/// The host, never the client, chooses the path. A native runner may atomically
/// rename `<response>.tmp` to `<response>` after successfully queueing WM_CLOSE.
typedef DesktopWindowCloseRequest = Future<bool?> Function(
  DesktopWindowCloseAction action, String response,
);

/// The Windows GUI remains the only Hive writer for its open preference box.
/// This same-user mailbox lives under LocalAppData, never under --data-dir
/// (which may be shared). The mailbox exposes the public settings snapshot and
/// accepts allowlisted preference writes and Windows notification actions.
class DesktopThemeHost {
  DesktopThemeHost._(
    this._kernel,
    this._scope,
    this._inbox,
    this._owner,
    this._applyCloseToTray,
    this._testPresenters,
    this._checkAlerts,
    this._checkNoticePush,
    this._controlWindow,
    this._resizeWindow,
    this._requestWindowClose,
    this._windowHistory,
    this._syncNotificationSettings,
    this._librarySyncSnapshot,
  );

  static const _closeToTray = 'window_close_to_tray';
  static const _bottomNavItems = 'bottom_nav_items';
  static const _backgroundImageKeys = {
    'background_app_image',
    'background_splash_image',
  };
  static const _alertSettingsKeys = {
    'alerts_electricity_enabled',
    'alerts_electricity_mode',
    'alerts_electricity_threshold',
    'alerts_electricity_days_threshold',
    'alerts_net_fee_enabled',
    'alerts_net_fee_days',
    'alerts_net_fee_manual_expire_on',
    'alerts_grade_enabled',
    'alerts_grade_score_enabled',
    'alerts_rank_enabled',
    'alerts_tice_enabled',
    'alerts_volunteer_enabled',
  };
  static const _noticePushEnabled = 'chaoxing_notice_push_enabled';
  static const _keys = {
    'theme_mode',
    'theme_accent',
    'window_buttons_style',
    'window_swap_sides',
    _closeToTray,
    _bottomNavItems,
    'bottom_nav_left',
    'bottom_nav_right',
    'home_layout',
    'home_sidebar_side',
    'home_auto_collapse_sidebar',
    'home_card_style',
    'home_card_gap',
    'home_card_radius',
    'home_sidebar_card_shadow',
    'home_content_card_shadow',
    'home_sidebar_card_glass',
    'home_content_card_glass',
    'home_card_glass_blur',
    'background_overlay_alpha',
    'background_blur',
    ..._backgroundImageKeys,
    'schedule_show_saturday',
    'schedule_show_sunday',
    'schedule_show_grid_lines',
    'calendar_badge_style',
    'calendar_always_show_military',
    'calendar_filter_by_category',
    'homework_deadline_threshold_days',
    'homework_deadline_before_threshold',
    'homework_deadline_after_threshold',
    'campus_map_style',
    'my_campus',
    'class_reminder_enabled',
    'class_reminder_lead_minutes',
    ..._alertSettingsKeys,
    _noticePushEnabled,
  };
  static const unconfirmedWrite = '无法确认运行中的桌面应用是否已应用该设置。';
  static const unconfirmedAlertTest = '无法确认 Windows 是否接受了测试通知，请勿直接重试。';
  static const alertCheckOperation = 'alerts-check-send';
  static const noticePushCheckOperation = 'notice-push-check-send';
  static const windowControlOperation = 'window-control';
  static const _windowResizeOperation = 'window-resize';
  static const minWindowWidth = 200;
  static const minWindowHeight = 140;
  static const maxWindowDimension = 0x7fffffff;
  static const _windowCloseOperation = 'window-close';
  static const _windowHistoryOperation = 'window-history';
  static const unconfirmedWindowHistory = '导航请求结果未知；请先读取窗口历史，不要直接重试。';
  static const unconfirmedWindowControl = '无法确认运行中的桌面窗口是否已执行该操作。';
  static const unconfirmedNoticePushCheck = '学习通检查可能仍在运行，无法确认投递或写账结果；请先查看桌面应用，不要直接重试。';
  static const unconfirmedAlertCheck = '预警检查可能仍在运行，无法确认投递或写账结果；请先查看桌面应用，不要直接重试。';
  static final _notificationByOperation = {
    for (final kind in DesktopTestNotification.values) kind.operation: kind,
  };
  static const _wait = Duration(seconds: 5);
  static const _checkWait = Duration(seconds: 65);
  static final _idPattern = RegExp(r'^[0-9a-f-]{36}$');
  static final _requestPattern = RegExp(r'^([0-9a-f-]{36})[.]request$');
  static final _messagePattern = RegExp(
    r'^[0-9a-f-]{36}[.](request|response)([.]tmp)?$',
  );

  final AppKernel _kernel;
  final Directory _scope;
  final Directory _inbox;
  final RandomAccessFile _owner;
  final Future<bool> Function(bool)? _applyCloseToTray;
  final Map<DesktopTestNotification, Future<bool> Function()> _testPresenters;
  final Future<DesktopAlertCheckReceipt?> Function()? _checkAlerts;
  final Future<DesktopChaoxingCheckReceipt?> Function()? _checkNoticePush;
  final Future<Map<String, Object?>?> Function(String?)? _controlWindow;
  final Future<Map<String, Object?>?> Function(int, int)? _resizeWindow;
  final DesktopWindowCloseRequest? _requestWindowClose;
  final DesktopWindowHistory? _windowHistory;
  final Future<bool> Function(AppKernel, {required bool alerts})? _syncNotificationSettings;
  final LibspSessionSnapshot? Function()? _librarySyncSnapshot;
  StreamSubscription<FileSystemEvent>? _watch;
  Future<void> _queue = Future.value();
  bool _closed = false;

  static bool supports(String key) => _keys.contains(key);

  // The six comma-separated IDs can exceed the limit for scalar values.
  // Background paths may be long Windows paths, so they have their own cap.
  static bool _allowsValue(String key, String value) => supports(key) &&
      value.length <= (key == _bottomNavItems
          ? 64
          : _backgroundImageKeys.contains(key) ? 4096 : 32);

  static Future<Directory?> _scopeFor(
    String dataDir,
    String? localAppData,
  ) async {
    if (!Platform.isWindows) return null;
    final root = localAppData ?? Platform.environment['LOCALAPPDATA'];
    if (root == null) return null;
    final localRoot = p.normalize(root);
    if (!RegExp(r'^[a-zA-Z]:\\').hasMatch(localRoot)) {
      return null;
    }
    final target = await Directory(dataDir).resolveSymbolicLinks();
    final scope = sha256.convert(utf8.encode(p.normalize(target)));
    return Directory(p.join(localRoot, 'SmarterJxUFE', 'theme-host-v1', '$scope'));
  }

  /// Start after the GUI has loaded its preference stores. Failure is optional
  /// integration only; the GUI can still run without a mailbox.
  static Future<DesktopThemeHost?> start(
    AppKernel kernel, {
    String? localAppData,
    Future<bool> Function(bool)? applyCloseToTray,
    Map<DesktopTestNotification, Future<bool> Function()> testPresenters =
        const {},
    Future<DesktopAlertCheckReceipt?> Function()? checkAlerts,
    Future<DesktopChaoxingCheckReceipt?> Function()? checkNoticePush,
    Future<Map<String, Object?>?> Function(String?)? controlWindow,
    Future<Map<String, Object?>?> Function(int, int)? resizeWindow,
    DesktopWindowCloseRequest? requestWindowClose,
    DesktopWindowHistory? windowHistory,
    Future<bool> Function(AppKernel, {required bool alerts})? syncNotificationSettings,
    LibspSessionSnapshot? Function()? librarySyncSnapshot,
  }) async {
    RandomAccessFile? owner;
    DesktopThemeHost? host;
    try {
      final scope = await _scopeFor(kernel.dataDir, localAppData);
      if (scope == null) return null;
      await scope.create(recursive: true);
      owner = await File(
        p.join(scope.path, 'owner.lock'),
      ).open(mode: FileMode.append);
      await owner.lock(FileLock.exclusive, 0, 1);
      final current = File(p.join(scope.path, 'current'));
      // A crashed GUI leaves the directory behind but never the OS lock.
      // Retire its pending requests instead of replaying them in this session.
      try {
        final previous = await _read(current, 36);
        if (_idPattern.hasMatch(previous)) {
          await _cleanInbox(Directory(p.join(scope.path, previous)));
        }
      } on FileSystemException {
        // No previous generation.
      } on FormatException {
        // A malformed marker is not a directory name.
      }
      final epoch = const Uuid().v4();
      final inbox = await Directory(p.join(scope.path, epoch)).create();
      final running = host = DesktopThemeHost._(
        kernel,
        scope,
        inbox,
        owner,
        applyCloseToTray,
        Map.unmodifiable(testPresenters),
        checkAlerts,
        checkNoticePush,
        controlWindow,
        resizeWindow,
        requestWindowClose,
        windowHistory,
        syncNotificationSettings,
        librarySyncSnapshot,
      );
      // Dart's Windows watcher does not add the extended-length prefix. The
      // inbox and file operations can succeed even when its watch fails.
      running._watch = Directory(r'\\?\' + inbox.path)
          .watch(events: FileSystemEvent.create | FileSystemEvent.move)
          .listen(running._enqueue, onError: (Object _) {});
      await _publish(current, epoch);
      return running;
    } on FileSystemException {
      if (host != null) {
        await host.close();
      } else {
        await owner?.close();
      }
      return null;
    }
  }

  /// Returns null only when no request was sent. After publishing, a lost
  /// acknowledgement does not fall back to a second write against Hive.
  static Future<({bool accepted, Map<String, Object?>? snapshot, bool? notificationReady})?> trySet({
    required String dataDir,
    required String key,
    required String value,
    required void Function() beforeDispatch,
  }) async {
    if (!_allowsValue(key, value)) {
      if (_isNotificationSetting(key)) {
        return (accepted: false, snapshot: null, notificationReady: null);
      }
      return null;
    }
    return _dispatch(
      dataDir,
      {'key': key, 'value': value},
      decode: (json) => _decodeSettingsReply(json, key: key),
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedWrite,
      requireOwnerMailbox: _isNotificationSetting(key),
    );
  }

  static bool _isNotificationSetting(String key) =>
      _alertSettingsKeys.contains(key) || key == _noticePushEnabled;

  /// Like [trySet], a dispatched reset never falls back to a local write.
  static Future<({bool accepted, Map<String, Object?>? snapshot, bool? notificationReady})?> tryReset({
    required String dataDir,
    required String key,
    required void Function() beforeDispatch,
  }) async {
    if (!_allowsReset(key)) return null;
    return _dispatch(
      dataDir,
      {'op': 'reset', 'key': key},
      decode: (json) => _decodeSettingsReply(json, key: key),
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedWrite,
    );
  }

  static bool _allowsReset(String key) =>
      supports(key) && AppKernel.canResetAppSetting(key);

  static const _alertsStatusOperation = 'alerts-status';
  static const _noticePushStatusOperation = 'notice-push-status';
  static const _librarySyncStatusOperation = 'library-sync-session-status';

  static Future<LibspSessionSnapshot?> tryLibrarySyncSnapshot(String dataDir) =>
      _dispatch(
        dataDir,
        const {'op': _librarySyncStatusOperation},
        decode: LibspSessionSnapshot.fromJson,
        beforeDispatch: () {},
        responseWait: const Duration(seconds: 1),
      );

  static Future<Map<String, dynamic>?> tryNotificationStatus({
    required String dataDir,
    required bool alerts,
    required void Function() beforeDispatch,
  }) => _dispatch(
    dataDir,
    {'op': alerts ? _alertsStatusOperation : _noticePushStatusOperation},
    decode: (json) {
      if (json is! Map<String, dynamic> ||
          !json.containsKey('account') ||
          (json['account'] != null && json['account'] is! String) ||
          json['prefs'] is! Map<String, dynamic> ||
          json['state'] is! Map<String, dynamic>) {
        return null;
      }
      return json;
    },
    beforeDispatch: beforeDispatch,
    unconfirmedWrite: '运行中的桌面应用未返回通知状态。',
    requireOwnerMailbox: true,
  );

  Future<Map<String, Object?>> _notificationStatus({required bool alerts}) async {
    final account = await _kernel.resolveAccount();
    if (account.isNotEmpty && await _kernel.savedAccount(account) == null) {
      return const {};
    }
    if (alerts) {
      final prefs = await _kernel.alertPreferences();
      final state = account.isEmpty ? const AlertState() : alertStateForAccount(
        await _kernel.desktopAlertStateStore().read(), account,
      );
      return {
        'account': account.isEmpty ? null : account,
        'prefs': prefs.toJson(),
        'state': {
          'lastCheckAt': state.lastCheckAt?.toIso8601String(),
          'lastResult': state.lastResult,
          'electricityStatus': state.electricityStatus,
          'netFeeStatus': state.netFeeStatus,
          'gradeStatus': state.gradeStatus,
          'gradeScoreStatus': state.gradeScoreStatus,
          'rankStatus': state.rankStatus,
          'ticeStatus': state.ticeStatus,
          'volunteerStatus': state.volunteerStatus,
        },
      };
    }
    final config = await _kernel.chaoxingNoticePushConfig();
    final status = account.isEmpty
        ? null
        : await _kernel.desktopNoticePushStateStore().readStatus(account);
    final state = status?.state ?? const ChaoxingNoticePushState();
    return {
      'account': account.isEmpty ? null : account,
      'prefs': config.toJson(),
      'state': {
        'seeded': state.seeded,
        'lastCheckAt': state.lastCheckAt?.toIso8601String(),
        'lastResult': state.lastResult,
        'lastNewCount': status?.lastNewCount,
        'challengeUntil': state.challengeUntil?.toIso8601String(),
        'sessionBlockedUntil': state.sessionBlockedUntil?.toIso8601String(),
      },
    };
  }

  /// A read can safely return the original local-data error if the host is
  /// unavailable. It never sends a settings key or account to the host.
  static Future<Map<String, Object?>?> trySnapshot({
    required String dataDir,
    required void Function() beforeDispatch,
  }) async {
    final reply = await _dispatch(
      dataDir,
      const {'op': 'snapshot'},
      decode: _decodeSettingsReply,
      beforeDispatch: beforeDispatch,
    );
    return reply?.snapshot;
  }

  /// Null means no matching live host. Once dispatched, a missing receipt is
  /// ambiguous: never fall back to another sender or replay the request.
  static Future<bool?> tryPresentTest({
    required String dataDir,
    required DesktopTestNotification kind,
    required void Function() beforeDispatch,
  }) async {
    final reply = await _dispatch(
      dataDir,
      {'op': kind.operation},
      decode: (json) => json is Map && json.length == 1 &&
              json['accepted'] is bool ? json['accepted'] as bool : null,
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedAlertTest,
    );
    return reply;
  }

  /// Null means the action was not available. A sent request with an invalid
  /// or missing reply is ambiguous, and must not be replayed by the client.
  static Future<DesktopAlertCheckReceipt?> tryCheckAlerts({
    required String dataDir,
    required void Function() beforeDispatch,
  }) async {
    final reply = await _dispatch(
      dataDir,
      const {'op': alertCheckOperation},
      decode: _decodeAlertCheck,
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedAlertCheck,
      responseWait: _checkWait,
    );
    return reply?.receipt;
  }

  static ({DesktopAlertCheckReceipt? receipt})? _decodeAlertCheck(Object? json) {
    if (json is! Map) return null;
    if (json.length == 1 && json['accepted'] == false) return (receipt: null);
    if (json.length != 5) return null;
    final status = json['checkStatus'];
    final candidates = json['candidateCount'];
    final attempted = json['attemptedCount'];
    final accepted = json['acceptedCount'];
    final recorded = json['ledgerRecorded'];
    if (candidates is! int || attempted is! int || accepted is! int ||
        accepted < 0 || accepted > attempted || attempted > candidates ||
        recorded != (status == DesktopAlertCheckStatus.checked.name)) {
      return null;
    }
    for (final value in DesktopAlertCheckStatus.values) {
      if (value.name == status) {
        return (receipt: DesktopAlertCheckReceipt(
          status: value,
          candidateCount: candidates,
          attemptedCount: attempted,
          acceptedCount: accepted,
          ledgerRecorded: recorded as bool,
        ));
      }
    }
    return null;
  }

  static Future<DesktopChaoxingCheckReceipt?> tryCheckNoticePush({
    required String dataDir,
    required void Function() beforeDispatch,
  }) async {
    final reply = await _dispatch(
      dataDir,
      const {'op': noticePushCheckOperation},
      decode: _decodeNoticePushCheck,
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedNoticePushCheck,
      responseWait: _checkWait,
    );
    return reply?.receipt;
  }

  static Future<Map<String, Object?>?> tryControlWindow({
    required String dataDir,
    String? action,
    required void Function() beforeDispatch,
  }) async {
    if (action != null && DesktopWindowAction.fromCommand(action) == null) {
      return null;
    }
    final reply = await _dispatch<({Map<String, Object?>? state})>(
      dataDir,
      {'op': windowControlOperation, if (action != null) 'action': action},
      decode: (json) {
        if (json is! Map) return null;
        if (json.length == 1 && json['accepted'] == false) return (state: null);
        if (json['accepted'] != true || json['state'] is! Map) {
          return null;
        }
        final state = _decodeWindowState(json['state']);
        return state == null ? null : (state: state);
      },
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: action == null ? null : unconfirmedWindowControl,
    );
    return reply?.state;
  }

  static Map<String, Object?>? _decodeWindowState(Object? state) {
    if (state is! Map || state['maximized'] is! bool ||
        state['minimized'] is! bool || state['active'] is! bool ||
        (state.containsKey('visible') && state['visible'] is! bool) ||
        (state.containsKey('resizeSupported') && state['resizeSupported'] is! bool)) {
      return null;
    }
    final size = state['clientSize'];
    if (state.containsKey('clientSize') && (size is! Map || size.length != 2 ||
        !_validObservedWindowDimension(size['width']) ||
        !_validObservedWindowDimension(size['height']))) {
      return null;
    }
    final trayMenu = state['trayMenu'];
    if (state.containsKey('trayMenu') && (trayMenu is! List ||
        !trayMenu.every((item) => item is Map && item.length == 4 &&
            item['id'] is String && item['label'] is String &&
            item['enabled'] is bool && item['default'] is bool))) {
      return null;
    }
    return Map<String, Object?>.from(state);
  }

  static bool _validObservedWindowDimension(Object? value) =>
      value is num && value.isFinite && value > 0;

  static bool validWindowSize(int width, int height) =>
      width >= minWindowWidth && width <= maxWindowDimension &&
      height >= minWindowHeight && height <= maxWindowDimension;

  static Future<DesktopWindowResizeReceipt?> tryResizeWindow({
    required String dataDir,
    required int width,
    required int height,
    required void Function() beforeDispatch,
  }) {
    if (!validWindowSize(width, height)) return Future.value(null);
    return _dispatch<DesktopWindowResizeReceipt>(
      dataDir,
      {'op': _windowResizeOperation, 'width': '$width', 'height': '$height'},
      decode: (json) {
        if (json is! Map || json['accepted'] is! bool) return null;
        final accepted = json['accepted'] as bool;
        if (!accepted && json.length == 1) {
          return (accepted: false, executionConfirmed: false,
              reason: 'unsupported', state: null);
        }
        final confirmed = json['executionConfirmed'];
        final state = _decodeWindowState(json['state']);
        final reason = json['reason'];
        if (confirmed is! bool || state == null ||
            (confirmed && (!accepted || !state.containsKey('clientSize'))) ||
            (accepted ? reason != null : !const {
              'hidden', 'minimized', 'maximized', 'invalid_size', 'resize_failed',
            }.contains(reason))) {
          return null;
        }
        return (accepted: accepted, executionConfirmed: confirmed,
            reason: reason as String?, state: state);
      },
      beforeDispatch: beforeDispatch,
      unconfirmedWrite: unconfirmedWindowControl,
    );
  }

  /// Current hosts acknowledge native queueing. Older hosts acknowledge receipt.
  /// False is an explicit rejection; null means no matching live host.
  static Future<bool?> tryRequestWindowClose({
    required String dataDir,
    required DesktopWindowCloseAction action,
    required void Function() beforeDispatch,
  }) => _dispatch<bool>(
    dataDir,
    {'op': _windowCloseOperation, 'action': action.name},
    decode: (json) => json is Map && json.length == 1 && json['accepted'] is bool
        ? json['accepted'] as bool : null,
    beforeDispatch: beforeDispatch,
    unconfirmedWrite: unconfirmedWindowControl,
  );

  static Future<({Map<String, Object?>? history})?> tryWindowHistory({
    required String dataDir,
    required void Function() beforeDispatch,
    DesktopHistoryAction? action,
    String? id,
  }) => _dispatch(
    dataDir,
    {
      'op': _windowHistoryOperation,
      if (action != null) 'action': action.name,
      if (id != null) 'id': id,
    },
    decode: (json) {
      if (json is! Map) return null;
      if (json.length == 1 && json['accepted'] == false) return (history: null);
      if (json['accepted'] != true || json['history'] is! Map) return null;
      final history = json['history'] as Map;
      if (action == null) {
        if (history['entries'] is! List ||
            !(history['entries'] as List).every((entry) => entry is Map)) return null;
        final pages = history['pages'];
        if (history.containsKey('pages') && (pages is! List ||
            !pages.every((page) => page is Map && page.length == 2 &&
                page['id'] is String && validWindowPageId(page['id'] as String) &&
                page['label'] is String))) return null;
      } else if (!history.containsKey('source') ||
          ![null, 'app', 'webview'].contains(history['source'])) {
        return null;
      }
      return (history: Map<String, Object?>.from(history));
    },
    beforeDispatch: beforeDispatch,
    unconfirmedWrite: action == null ? null : unconfirmedWindowHistory,
  );

  static bool validWindowHistoryId(String id) =>
      RegExp(r'^[0-9a-f-]{36}:[1-9][0-9]{0,17}$').hasMatch(id);

  static bool validWindowPageId(String id) =>
      RegExp(r'^[a-z][a-zA-Z0-9]{0,63}$').hasMatch(id);

  static ({DesktopChaoxingCheckReceipt? receipt})? _decodeNoticePushCheck(Object? json) {
    if (json is! Map) return null;
    if (json.length == 1 && json['accepted'] == false) return (receipt: null);
    if (json.length != 5) return null;
    final candidates = json['candidateCount'];
    final attempted = json['attemptedCount'];
    final accepted = json['acceptedCount'];
    final recorded = json['ledgerRecorded'];
    if (candidates is! int || attempted is! int || accepted is! int ||
        recorded is! bool || accepted < 0 || accepted > attempted ||
        attempted > candidates) {
      return null;
    }
    for (final status in DesktopChaoxingCheckStatus.values) {
      if (status.name != json['checkStatus']) continue;
      switch (status) {
        case DesktopChaoxingCheckStatus.checked:
          if (!recorded) return null;
        case DesktopChaoxingCheckStatus.seeded:
        case DesktopChaoxingCheckStatus.fetchFailed:
          if (!recorded || candidates != 0) return null;
        case DesktopChaoxingCheckStatus.accountChanged:
          break;
        case DesktopChaoxingCheckStatus.failed:
          if (recorded) return null;
        default:
          if (recorded || candidates != 0) return null;
      }
      return (receipt: DesktopChaoxingCheckReceipt(
        status: status,
        candidateCount: candidates,
        attemptedCount: attempted,
        acceptedCount: accepted,
        ledgerRecorded: recorded,
      ));
    }
    return null;
  }

  static ({bool accepted, Map<String, Object?>? snapshot, bool? notificationReady})? _decodeSettingsReply(
    Object? json, {
    String? key,
  }) {
    if (json is! Map) return null;
    if (key != null &&
        _isNotificationSetting(key) &&
        json['notificationHandlerUnavailable'] == true) {
      throw const LocalDataBusyException('运行中的桌面应用未接入通知排程设置，偏好未修改。');
    }
    if (key == _closeToTray && json['nativeApplied'] == false) {
      throw const LocalDataBusyException(
        '设置可能已保存，但未确认 Windows 已应用关闭窗口行为。',
      );
    }
    if (json['accepted'] == false) {
      return (accepted: false, snapshot: null, notificationReady: null);
    }
    if (json['accepted'] != true || json['snapshot'] is! Map) return null;
    return (
      accepted: true,
      snapshot: Map<String, Object?>.from(json['snapshot'] as Map),
      notificationReady: json['notificationReady'] is bool
          ? json['notificationReady'] as bool
          : null,
    );
  }

  static Future<T?> _dispatch<T>(
    String dataDir,
    Map<String, String> message, {
    required T? Function(Object?) decode,
    required void Function() beforeDispatch,
    String? unconfirmedWrite,
    bool requireOwnerMailbox = false,
    Duration responseWait = _wait,
  }) async {
    late final File request;
    late final File response;
    var ownerFound = false;
    void ensureSafeFallback() {
      if (requireOwnerMailbox && ownerFound) {
        throw const LocalDataBusyException('运行中的桌面应用未提供可用的设置通道。');
      }
    }
    try {
      final scope = await _scopeFor(dataDir, null);
      if (scope == null || !await _hasOwner(scope)) return null;
      ownerFound = true;
      final epoch = await _read(File(p.join(scope.path, 'current')), 36);
      if (!_idPattern.hasMatch(epoch)) {
        ensureSafeFallback();
        return null;
      }
      final prefix = p.join(scope.path, epoch, const Uuid().v4());
      request = File('$prefix.request');
      response = File('$prefix.response');
    } on FileSystemException {
      ensureSafeFallback();
      return null;
    } on FormatException {
      ensureSafeFallback();
      return null;
    }

    beforeDispatch();
    final started = DateTime.now();
    final deadline = started.add(responseWait);
    try {
      await _publish(
        request,
        jsonEncode({
          ...message,
          'until': started.add(_wait).millisecondsSinceEpoch,
        }),
      );
      while (DateTime.now().isBefore(deadline)) {
        if (await response.exists()) {
          final json = jsonDecode(await _read(response, 256 * 1024));
          final reply = decode(json);
          if (reply != null) return reply;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } on FileSystemException {
      // Another process may have exited after we located its mailbox.
    } on FormatException {
      // Invalid acknowledgement is not a confirmation of the write.
    } finally {
      await _discard(request);
      await _discard(response);
    }
    if (unconfirmedWrite != null) {
      throw LocalDataBusyException(unconfirmedWrite);
    }
    return null;
  }

  static Future<bool> _hasOwner(Directory scope) async {
    final file = File(p.join(scope.path, 'owner.lock'));
    if (!await file.exists()) return false;
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive, 0, 1);
      return false;
    } on FileSystemException catch (error) {
      // ERROR_LOCK_VIOLATION: an OS lock is released even after a crash.
      return error.osError?.errorCode == 33;
    } finally {
      await handle.close();
    }
  }

  void _enqueue(FileSystemEvent event) {
    final path = event is FileSystemMoveEvent ? event.destination : event.path;
    if (_closed || path == null) return;
    final id = _requestPattern.firstMatch(p.basename(path))?.group(1);
    if (id != null) _queue = _queue.then((_) => _handle(id));
  }

  Future<void> _handle(String id) async {
    if (_closed) return;
    final request = File(p.join(_inbox.path, '$id.request'));
    try {
      if (await FileSystemEntity.type(request.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      final json = jsonDecode(await _read(request, 16 * 1024));
      await request
          .delete(); // Claim once; a duplicate watch event does nothing.
      if (json is! Map || json['until'] is! int) return;
      final ttl =
          (json['until'] as int) - DateTime.now().millisecondsSinceEpoch;
      if (ttl <= 0 || ttl > _wait.inMilliseconds || _closed) return;
      final op = json['op'];
      if (op == _librarySyncStatusOperation && json.length == 2) {
        final snapshot = _librarySyncSnapshot?.call();
        await _publish(
          File(p.join(_inbox.path, '$id.response')),
          jsonEncode(snapshot?.toJson() ?? const {'sessionUnavailable': true}),
        );
        return;
      }
      if ((op == _alertsStatusOperation || op == _noticePushStatusOperation) &&
          json.length == 2) {
        final status = await _notificationStatus(alerts: op == _alertsStatusOperation);
        await _publish(
          File(p.join(_inbox.path, '$id.response')),
          jsonEncode(status),
        );
        return;
      }
      if (json['op'] == alertCheckOperation && json.length == 2) {
        // A slow campus read must not block settings or another check's busy
        // receipt. Only the GUI runtime arbitrates concurrent checks.
        unawaited(_checkAndReply(id, ttl, () async => (await _checkAlerts?.call())?.toJson()));
        return;
      }
      if (json['op'] == noticePushCheckOperation && json.length == 2) {
        unawaited(_checkAndReply(id, ttl, () async => (await _checkNoticePush?.call())?.toJson()));
        return;
      }
      if (json['op'] == windowControlOperation &&
          (json.length == 2 || json.length == 3)) {
        final action = json['action'];
        if ((action != null && (action is! String ||
            DesktopWindowAction.fromCommand(action) == null)) ||
            (action == null && json.length != 2) ||
            (action != null && json.length != 3)) return;
        final control = _controlWindow;
        final state = await control?.call(action as String?);
        if (control != null && state == null) return;
        final responseState = state == null ? null : {...state};
        if (_resizeWindow == null) responseState?.remove('resizeSupported');
        await _publish(
          File(p.join(_inbox.path, '$id.response')),
          jsonEncode({'accepted': state != null, 'state': ?responseState}),
        );
        return;
      }
      if (json['op'] == _windowResizeOperation && json.length == 4) {
        final rawWidth = json['width'];
        final rawHeight = json['height'];
        if (rawWidth is! String || rawHeight is! String) return;
        final width = int.tryParse(rawWidth, radix: 10);
        final height = int.tryParse(rawHeight, radix: 10);
        if (width == null || height == null || !validWindowSize(width, height)) return;
        final resize = _resizeWindow;
        final reply = resize == null ? {'accepted': false} : await resize(width, height);
        if (reply == null) return;
        await _publish(File(p.join(_inbox.path, '$id.response')), jsonEncode(reply));
        return;
      }
      if (json['op'] == _windowCloseOperation && json.length == 3) {
        final action = switch (json['action']) {
          'close' => DesktopWindowCloseAction.close,
          'quit' => DesktopWindowCloseAction.quit,
          _ => null,
        };
        if (action == null) return;
        final close = _requestWindowClose;
        final response = File(p.join(_inbox.path, '$id.response'));
        if (close != null) {
          // WM_CLOSE can tear down the engine before its Dart callback runs.
          // Stage an invisible receipt first, then let the native UI thread
          // publish it between PostMessage and processing that message.
          final staged = File('${response.path}.tmp');
          try {
            await staged.writeAsString(jsonEncode({'accepted': true}), flush: true);
            if (_closed || DateTime.now().millisecondsSinceEpoch >= json['until']) return;
            final queued = await close(action, response.path);
            if (queued == null) return;
            if (queued) {
              // Older runners only reply on the method channel. Never recreate
              // a receipt already published natively and consumed by the CLI.
              if (await staged.exists()) await staged.rename(response.path);
              return;
            }
          } finally {
            await _discard(staged);
          }
        }
        await _publish(response, jsonEncode({'accepted': false}));
        return;
      }
      if (json['op'] == _windowHistoryOperation) {
        final action = switch (json['action']) {
          'back' => DesktopHistoryAction.back,
          'forward' => DesktopHistoryAction.forward,
          'go' => DesktopHistoryAction.go,
          'open' => DesktopHistoryAction.open,
          _ => null,
        };
        final targetId = json['id'];
        final valid = switch (action) {
          null => json.length == 2 && !json.containsKey('action') &&
              !json.containsKey('id'),
          DesktopHistoryAction.go => json.length == 4 &&
              targetId is String && validWindowHistoryId(targetId),
          DesktopHistoryAction.open => json.length == 4 &&
              targetId is String && validWindowPageId(targetId),
          _ => json.length == 3 && !json.containsKey('id'),
        };
        if (!valid) return;
        final history = _windowHistory?.call(action, targetId as String?);
        await _publish(
          File(p.join(_inbox.path, '$id.response')),
          jsonEncode({'accepted': history != null, if (history != null) 'history': history}),
        );
        return;
      }
      final testKind = _notificationByOperation[json['op']];
      if (testKind != null && json.length == 2) {
        final present = _testPresenters[testKind];
        final accepted = present != null && await present();
        await _publish(
          File(p.join(_inbox.path, '$id.response')),
          jsonEncode({'accepted': accepted}),
        );
        return;
      }
      final bool accepted;
      var syncTray = false;
      String? notificationKey;
      if (json['op'] == 'snapshot' && json.length == 2) {
        accepted = true;
      } else if (json['op'] == 'reset' && json.length == 3) {
        final key = json['key'];
        if (key is! String || !_allowsReset(key)) return;
        accepted = await _kernel.resetAppSetting(key);
      } else {
        final key = json['key'];
        final value = json['value'];
        if (json.containsKey('op') || json.length != 3 || key is! String ||
            value is! String || !_allowsValue(key, value)) {
          return;
        }
        syncTray = key == _closeToTray;
        if (_isNotificationSetting(key)) {
          if (_syncNotificationSettings == null) {
            await _publish(
              File(p.join(_inbox.path, '$id.response')),
              jsonEncode({'notificationHandlerUnavailable': true}),
            );
            return;
          }
          notificationKey = key;
        }
        accepted = await _kernel.updateAppSetting(key, value);
      }
      bool? notificationReady;
      if (accepted && notificationKey != null) {
        // Apply the timer configuration only. Immediate checks have separate
        // CLI commands with their own online and confirmation gates.
        try {
          notificationReady = await _syncNotificationSettings!(
            _kernel,
            alerts: _alertSettingsKeys.contains(notificationKey),
          );
        } catch (_) {
          notificationReady = false;
        }
      }
      final snapshot = accepted ? await _kernel.appSettingsSnapshot() : null;
      var nativeApplied = true;
      if (snapshot != null && syncTray) {
        final apply = _applyCloseToTray;
        final enabled = (snapshot['windowBar'] as Map)['closeToTray'] as bool;
        nativeApplied = apply != null && await apply(enabled);
      }
      await _publish(
        File(p.join(_inbox.path, '$id.response')),
        jsonEncode({
          'accepted': accepted,
          if (snapshot != null && nativeApplied) 'snapshot': snapshot,
          if (!nativeApplied) 'nativeApplied': false,
          if (notificationReady != null) 'notificationReady': notificationReady,
        }),
      );
    } on IOException {
      // No acknowledgement on I/O failure, including a failed Hive write.
    } catch (_) {
      // Malformed local input must not poison subsequent requests.
    }
  }

  Future<void> _checkAndReply(
    String id,
    int claimTimeLeftMs,
    Future<Map<String, Object>?> Function() check,
  ) async {
    final remaining = _checkWait - _wait +
        Duration(milliseconds: claimTimeLeftMs);
    final elapsed = Stopwatch()..start();
    try {
      final receipt = await check().timeout(remaining);
      if (_closed || elapsed.elapsed >= remaining) return;
      await _publish(
        File(p.join(_inbox.path, '$id.response')),
        jsonEncode(receipt ?? {'accepted': false}),
      );
    } catch (_) {
      // Timeout or failure while responding is not a cancellation or rejection.
    }
  }

  static Future<String> _read(File file, int limit) async {
    final handle = await file.open();
    try {
      final data = await handle.read(limit + 1);
      if (data.length > limit) {
        throw const FormatException('Oversized local message');
      }
      return utf8.decode(data);
    } finally {
      await handle.close();
    }
  }

  static Future<void> _publish(File file, String value) async {
    final staged = File('${file.path}.tmp');
    try {
      await staged.writeAsString(value, flush: true);
      await staged.rename(file.path);
    } finally {
      await _discard(staged);
    }
  }

  static Future<void> _discard(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Already claimed or the peer stopped.
    }
  }

  static Future<void> _cleanInbox(Directory inbox) async {
    try {
      if (await FileSystemEntity.type(inbox.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      await for (final entry in inbox.list(followLinks: false)) {
        if (entry is File && _messagePattern.hasMatch(p.basename(entry.path))) {
          await _discard(entry);
        }
      }
      await inbox.delete(); // Never recurse or touch unrelated files.
    } on FileSystemException {
      // An exiting client may still have a handle open.
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _watch?.cancel();
    await _queue;
    await _discard(File(p.join(_scope.path, 'current')));
    await _cleanInbox(_inbox);
    await _owner.close();
  }
}
