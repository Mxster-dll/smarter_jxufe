import 'dart:async';

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_status_view.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_remote.dart';
import 'package:smarter_jxufe/features/library_sync/domain/libsp_session_snapshot.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';

/// Exposes the GUI's library-cloud snapshot operations without exposing word text.
class LibrarySyncCommand extends CliCommand {
  LibrarySyncCommand({
    this.serviceFactory,
    this.clock = DateTime.now,
    this.readGuiSession = DesktopThemeHost.tryLibrarySyncSnapshot,
  });

  final Future<LibspSessionSnapshot?> Function(String dataDir) readGuiSession;

  /// Test seam; production still obtains the shared service from [AppKernel].
  final Future<LibspSyncService> Function(AppKernel kernel, String account)?
  serviceFactory;

  /// Automatic cooldown starts when the network operation succeeds.
  final DateTime Function() clock;

  @override
  String get name => 'library-sync';

  @override
  String get summary => '管理图书馆云同步设置与快照';

  @override
  String get usage =>
      'sjxufe library-sync [status|local-status|enable|disable|upload|auto-upload|restore|clear] '
      '[--force] [--confirm-disclosure] [--account ID]\n'
      'sjxufe library-sync status [--account ID] [--human]  查看云端快照摘要与校验状态\n'
      'sjxufe library-sync local-status [--account ID] [--cached] [--human]  查看本机云同步状态\n'
      'sjxufe library-sync auto-upload [--cached | --force] [--if-changed] [--account ID]\n'
      'sjxufe library-sync enable --cached  只读确认说明，不查询云端\n'
      'sjxufe library-sync clear --cached [--account ID]  只读确认说明，不查询云端\n'
      'sjxufe library-sync disable [--account 当前账号]  关闭本机自动上传，不清理云端\n'
      'sjxufe library-sync restore --force --snapshot-id ID --account ID\n'
      'sjxufe library-sync clear --account ID --force';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest) {
    ['local-status'] => CliCachedMode.readOnly,
    ['auto-upload'] => options.boolOf('force')
        ? CliCachedMode.writes
        : CliCachedMode.readOnly,
    ['enable'] => options.boolOf('confirm-disclosure')
        ? CliCachedMode.writes
        : CliCachedMode.readOnly,
    ['disable'] => CliCachedMode.writes,
    ['clear'] when !options.boolOf('force') => CliCachedMode.readOnly,
    _ => CliCachedMode.unavailable,
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    if (args.length > 1) throw CliUsageException(usage);
    final action = args.isEmpty ? 'status' : args.single;
    if (ctx.options.has('if-changed') &&
        (action != 'auto-upload' || !ctx.options.boolOf('if-changed'))) {
      throw CliUsageException('--if-changed 只能作为 auto-upload 的开关使用。');
    }
    if (action == 'clear' && ctx.options.boolOf('force') &&
        (ctx.options.opt('account') ?? '').trim().isEmpty) {
      throw CliUsageException('清除云端数据必须用 --account ID 显式指定已确认的账号。');
    }
    final restoring = action == 'restore' && ctx.options.boolOf('force');
    final snapshotId = ctx.options.opt('snapshot-id');
    if (restoring && (ctx.options.opt('account') ?? '').trim().isEmpty) {
      throw CliUsageException('恢复云端数据必须用 --account ID 显式指定预览时的账号。');
    }
    if (restoring && (snapshotId == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(snapshotId))) {
      throw CliUsageException('请先预览恢复，再用 --force --snapshot-id ID 确认预览中的 snapshotId。');
    }
    if (!restoring && ctx.options.has('snapshot-id')) {
      throw CliUsageException('--snapshot-id 只用于 library-sync restore --force。');
    }
    if (action == 'local-status') {
      final session = await readGuiSession(ctx.kernel.dataDir);
      try {
        return await _readLocalStatus(ctx, session);
      } on LocalDataBusyException {
        return CliCommandResult({
          'localStatusUnavailable': 'local_data_busy',
          'comparisonAccountScope':
              (ctx.options.opt('account') ?? '').trim().isEmpty
                  ? 'unknown'
                  : 'requested_account',
          'localChangesSinceVerifiedUpload': 'unknown',
          'guiActions': _guiActions(session, enabled: null),
          'actionCommands': <String, String>{},
          'guiCurrentAccount': _guiSessionFields(session),
        }, meta: const {'account': null}, human: [
          '本地数据正在使用中，无法核对本机云同步记录。',
          _guiSessionText(session),
        ].join('\n'));
      }
    }
    if (action == 'enable' || action == 'disable') return _setEnabled(ctx, action);
    if (!const {'status', 'upload', 'auto-upload', 'restore', 'clear'}.contains(action)) {
      throw CliUsageException(usage);
    }
    return _runWithErrorMapping(ctx, action, snapshotId);
  }

  static Map<String, Object?> _guiSessionFields(LibspSessionSnapshot? session) => {
    'sessionUnavailable': session == null,
    'session': session?.toJson(),
  };

  static String _guiSessionText(LibspSessionSnapshot? session) {
    if (session == null) return 'GUI 会话状态：未知';
    if (session.busy) return 'GUI 当前账号：云同步操作进行中';
    final outcome = session.outcome;
    return 'GUI 当前账号云同步状态：${session.status.name}'
        '${outcome == null ? '' : '（${outcome.name}）'}';
  }

  static Map<String, bool?> _guiActions(
    LibspSessionSnapshot? session, {
    required bool? enabled,
  }) {
    final canUseAccount = session == null
        ? null
        : !session.busy && session.hasAccount;
    return {
      'toggleAutomaticSync': switch (session) {
        null => null,
        LibspSessionSnapshot(busy: true) => false,
        LibspSessionSnapshot(hasAccount: true) => true,
        _ => enabled,
      },
      'upload': canUseAccount,
      'restore': canUseAccount,
      'clear': canUseAccount,
    };
  }

  Future<CliCommandResult> _readLocalStatus(
    CliRunContext ctx,
    LibspSessionSnapshot? session,
  ) async {
    final storage = await ctx.kernel.libspSyncStorage();
    final currentAccount = (await ctx.kernel.currentAccountRecord())?.cardNumber.trim() ?? '';
    final accountView = LibspSyncAccountView(currentAccount);
    final account = await ctx.kernel.resolveAccount(explicit: ctx.options.opt('account'));
    final changes = await ctx.kernel.libspLocalChanges(account: account);
    final matchesCurrent = account == currentAccount;
    final guiChanges = matchesCurrent
        ? changes
        : await ctx.kernel.libspLocalChanges(account: currentAccount);
    final state = storage.read();
    final guiView = LibspSyncStatusView(state, guiChanges);
    final view = matchesCurrent ? guiView : LibspSyncStatusView(state, changes);
    final receipt = guiView.lastUploadResult;
    final localStatus = _localStatus(state, ctx.now).data;
    final cooldownMs = LibspSyncStorage.gate.remainingCooldown(state, ctx.now).inMilliseconds;
    Map<String, Object?> display(LibspSyncStatusView status) => {
      'accountHint': accountView.hint,
      'lastUploadedAt': status.lastUploadedAt,
      'localChangesSinceVerifiedUpload': status.localChangesSinceVerifiedUpload,
      'lastUploadResult': status.lastUploadResult,
    };
    const comparisonLabel = LibspSyncStatusView.localChangesLabel;
    final guiActions = _guiActions(session, enabled: state.enabled);
    final canToggle = guiActions['toggleAutomaticSync'] ??
        accountView.canToggleAutomaticSync(enabled: state.enabled);
    final canDiscoverAccountActions =
        guiActions['upload'] ?? accountView.allowsActions;
    final actionCommands = {
      if (canToggle)
        'toggleAutomaticSync': state.enabled
            ? 'sjxufe library-sync disable'
            : 'sjxufe library-sync enable --cached',
      if (canDiscoverAccountActions) ...{
        'cloudStatus': 'sjxufe library-sync status',
        'upload': 'sjxufe library-sync upload',
        'restore': 'sjxufe library-sync restore',
        'clear': 'sjxufe library-sync clear --cached',
      },
    };
    return CliCommandResult({
      ...localStatus,
      'comparisonAccountScope': account.isEmpty
          ? 'no_account'
          : (matchesCurrent ? 'current_account' : 'selected_account'),
      'localChangesSinceVerifiedUpload': changes.name,
      'guiActions': guiActions,
      'actionCommands': actionCommands,
      'display': display(view),
      'guiCurrentAccount': {
        ..._guiSessionFields(session),
        'hasAccount': session?.hasAccount ?? accountView.allowsActions,
        'localChangesSinceVerifiedUpload': guiChanges.name,
        'display': display(guiView),
      },
    }, meta: const {'account': null}, human: [
      '自动同步：${state.enabled ? '开启' : '关闭'}',
      accountView.hint,
      '今日剩余自动上传次数：${localStatus['remainingAutomaticUploadsToday']} / $libspDailyUploadLimit',
      if (cooldownMs > 0) '自动上传剩余冷却：$cooldownMs 毫秒',
      '${LibspSyncStatusView.lastUploadedAtLabel}：${view.lastUploadedAt}',
      if (matchesCurrent)
        '$comparisonLabel：${guiView.localChangesSinceVerifiedUpload}'
      else ...[
        'GUI 当前账号 · $comparisonLabel：${guiView.localChangesSinceVerifiedUpload}',
        '命令指定账号 · $comparisonLabel：${view.localChangesSinceVerifiedUpload}',
      ],
      _guiSessionText(session),
      if (receipt != null && session?.busy != true && session?.outcome == null)
        '${LibspSyncStatusView.lastUploadResultLabel}：$receipt',
      if (canToggle)
        '${state.enabled ? '关闭自动同步' : '查看开启说明'}：${actionCommands['toggleAutomaticSync']}',
      if (canDiscoverAccountActions) ...[
        '查询云端快照：${actionCommands['cloudStatus']}',
        '立即同步预览：${actionCommands['upload']}',
        '从云端恢复预览：${actionCommands['restore']}',
        '查看清除说明：${actionCommands['clear']}',
      ],
    ].join('\n'));
  }

  Future<CliCommandResult> _runWithErrorMapping(
    CliRunContext ctx,
    String action,
    String? snapshotId,
  ) async {
    final restoring = action == 'restore' && ctx.options.boolOf('force');
    try {
      if (action == 'auto-upload') return await _autoUpload(ctx);
      return await _runRemote(ctx, action, snapshotId: snapshotId);
    } on CliException {
      rethrow;
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw CliException(
        CliErrorCode.network,
        switch (action) {
          'status' => kLibspRestorePreviewFailed,
          'restore' when !restoring => kLibspRestorePreviewFailed,
          'clear' when ctx.options.boolOf('force') => kLibspClearNotStarted,
          _ => '图书馆云同步操作失败，请查询状态后再试。',
        },
        hint: action == 'status' || (action == 'restore' && !restoring)
            ? '查看本机概况：sjxufe library-sync local-status --cached'
            : null,
      );
    }
  }

  Future<CliCommandResult> _setEnabled(CliRunContext ctx, String action) async {
    final storage = await ctx.kernel.libspSyncStorage();
    final enable = action == 'enable';
    if (enable && !ctx.options.boolOf('confirm-disclosure')) {
      const confirmation = '--confirm-disclosure';
      return CliCommandResult({
        'preview': true,
        'action': 'enable',
        'enabled': storage.read().enabled,
        'confirmationTitle': kLibspSyncDisclosureTitle,
        'includesTitle': kLibspSyncIncludesTitle,
        'includes': kLibspSyncDisclosureItems,
        'excludesTitle': kLibspSyncExcludesTitle,
        'excludes': kLibspSyncExcludedItems,
        'storage': kLibspSyncStorageNote,
        'confirmationLabel': kLibspSyncEnableLabel,
        'confirmation': confirmation,
        'remoteUpload': false,
      }, human: [
        kLibspSyncDisclosureTitle,
        '',
        kLibspSyncIncludesTitle,
        for (final item in kLibspSyncDisclosureItems) '· $item',
        '',
        kLibspSyncExcludesTitle,
        for (final item in kLibspSyncExcludedItems) '· $item',
        '',
        kLibspSyncStorageNote,
        '',
        '$kLibspSyncEnableLabel：sjxufe library-sync enable $confirmation',
      ].join('\n'));
    }
    // Opting out without an account must work even after signing out. An
    // explicit account is an assertion about which account is active.
    if (enable || ctx.options.has('account')) await _currentAutoSyncAccount(ctx);
    ctx.ensureActive();
    await storage.setEnabled(enable);
    return CliCommandResult(_localStatus(storage.read(), ctx.now).data, human: enable
        ? '本机自动同步已开启，本次未上传。'
        : '本机自动同步已关闭，未清除云端数据。');
  }

  Future<String> _currentAutoSyncAccount(CliRunContext ctx) async {
    // Automatic sync is a global preference, scoped to the GUI's active account.
    final explicit = ctx.options.opt('account')?.trim();
    if (ctx.options.has('account') && (explicit == null || explicit.isEmpty)) {
      throw CliUsageException('--account 必须指定非空账号。');
    }
    final current = (await ctx.kernel.currentAccountRecord())?.cardNumber.trim();
    if (current == null || current.isEmpty) {
      throw CliException(CliErrorCode.notLoggedIn, '请先登录并选中账号，再使用自动同步。');
    }
    if (explicit != null && explicit != current) {
      throw CliUsageException('自动同步是全局偏好，请使用当前登录账号。');
    }
    return current;
  }

  Future<CliCommandResult> _autoUpload(CliRunContext ctx) async {
    final force = ctx.options.boolOf('force');
    if (ctx.offline && force) throw CliUsageException('自动上传不能与 --cached 一起使用。');
    final storage = await ctx.kernel.libspSyncStorage();
    final compare = ctx.options.boolOf('if-changed')
        ? (String account) => ctx.kernel.libspLocalChanges(account: account)
        : null;
    if (!force) {
      LibspAutoUploadBlock? block;
      var noCurrentAccount = false;
      try {
        final eligibility = await storage.automaticUploadEligibility(
          account: () => _currentAutoSyncAccount(ctx), clock: clock, compare: compare,
        );
        block = eligibility.blocked;
      } on CliException catch (error) {
        if (ctx.options.has('account') || error.code != CliErrorCode.notLoggedIn) {
          rethrow;
        }
        noCurrentAccount = true;
      }
      final state = storage.read();
      final now = clock();
      return CliCommandResult({
        ..._localStatus(state, now).data,
        'preview': true,
        'eligible': block == null && !noCurrentAccount,
        'uploaded': false,
        'skippedReason': noCurrentAccount ? 'no_current_account' : _autoUploadReason(block),
        'confirmation': '--force',
      }, human: noCurrentAccount
          ? '本机没有当前账号，无法自动上传。'
          : _autoUploadText(block, state, now));
    }
    final result = await storage.uploadAutomatically(
      account: () => _currentAutoSyncAccount(ctx),
      service: (account) async {
        ctx.ensureActive();
        return _service(ctx.kernel, account);
      },
      clock: clock,
      compare: compare,
      beforeRemoteWrite: _remoteWriteGuard(ctx, '自动上传'),
    );
    ctx.endRemoteWrite();
    final outcome = result.outcome;
    final state = storage.read();
    final now = clock();
    return CliCommandResult({
      ..._localStatus(state, now).data,
      'uploaded': outcome != null,
      'skippedReason': _autoUploadReason(result.blocked),
      if (outcome != null) ..._uploadResult(outcome),
    }, human: outcome?.summary ?? _autoUploadText(result.blocked, state, now));
  }

  String? _autoUploadReason(LibspAutoUploadBlock? block) => switch (block) {
    LibspAutoUploadBlock.disabled => 'disabled',
    LibspAutoUploadBlock.cooldown => 'cooldown',
    LibspAutoUploadBlock.dailyLimit => 'daily_limit',
    LibspAutoUploadBlock.unchanged => 'unchanged',
    LibspAutoUploadBlock.comparisonUnavailable => 'comparison_unavailable',
    null => null,
  };

  String _autoUploadText(LibspAutoUploadBlock? block, LibspSyncState state, DateTime now) => switch (block) {
    LibspAutoUploadBlock.disabled => '自动同步已关闭，未上传。',
    LibspAutoUploadBlock.cooldown => '自动上传冷却中，未上传。剩余冷却：'
        '${LibspSyncStorage.gate.remainingCooldown(state, now).inMilliseconds} 毫秒。',
    LibspAutoUploadBlock.dailyLimit => '今日自动上传次数已用尽，未上传。',
    LibspAutoUploadBlock.unchanged => '本机与上次完整上传一致，未核对当前云端，未上传。',
    LibspAutoUploadBlock.comparisonUnavailable => '无法核对本机与上次完整上传的差异，未上传。',
    null => '自动上传预览：符合本机条件，尚未上传。今日剩余 '
        '${LibspSyncStorage.gate.remainingToday(state, now)} 次。确认时去掉 --cached 并加 --force。',
  };

  Future<CliCommandResult> _runRemote(
    CliRunContext ctx,
    String action, {
    String? snapshotId,
  }) async {
    if (action != 'status' && !ctx.options.boolOf('force')) {
      return _preview(ctx, action);
    }
    final account = await ctx.ensureAccount();
    Future<LibspSyncService> service() => _service(ctx.kernel, account);
    switch (action) {
      case 'status':
        final sync = await service();
        final state = await sync.inspect();
        return _status(state, await sync.latestSummary(state));
      case 'upload':
        final storage = await ctx.kernel.libspSyncStorage();
        ctx.ensureActive();
        final outcome = await storage.upload(
          service: service,
          account: account,
          clock: () => ctx.now,
          beforeRemoteWrite: _remoteWriteGuard(ctx, '上传'),
        );
        ctx.endRemoteWrite();
        return CliCommandResult(_uploadResult(outcome), human: outcome.summary);
      case 'restore':
        return _restore(ctx, await service(), account, snapshotId!);
      case 'clear':
        final guard = _remoteWriteGuard(ctx, '清除');
        var attempts = 0;
        final LibspClearResult result;
        try {
          final sync = await service();
          final storage = await ctx.kernel.libspSyncStorage();
          ctx.ensureActive();
          result = await storage.clearCloud(
            sync,
            account: account,
            beforeRemoteWrite: () {
              guard();
              attempts++;
            },
          );
        } on CliException {
          rethrow;
        } catch (error) {
          ctx.ensureActive();
          throw CliException(
            CliErrorCode.network,
            libspClearFailureMessage(error, attempts: attempts),
          );
        }
        ctx.endRemoteWrite();
        final counts = {'deleted': result.deleted, 'remaining': result.remaining};
        if (!result.clean) {
          throw CliException(
            CliErrorCode.network,
            result.summary,
            details: counts,
          );
        }
        return CliCommandResult(counts, human: result.summary);
    }
    throw CliUsageException(usage);
  }

  Map<String, Object?> _uploadResult(LibspSyncOutcome outcome) {
    if (!outcome.ok) {
      throw switch (outcome.failure) {
        LibspSyncFailure.tooLarge => CliException(
          CliErrorCode.network,
          '本机快照超出云同步容量，未写入云端。',
          details: const {'reason': 'snapshot_too_large'},
        ),
        LibspSyncFailure.verifyFailed => CliException(
          CliErrorCode.network,
          '上传后读回校验失败，未确认新快照；请先核对云端状态。',
          details: const {'reason': 'verification_failed'},
        ),
        LibspSyncFailure.network || null => CliException(
          CliErrorCode.network,
          '图书馆云同步上传未完成；本机数据未被覆盖，请检查网络后查询状态。',
        ),
      };
    }
    return {
      'ok': true,
      'message': outcome.summary,
      'slotsWritten': outcome.up?.slotsWritten.length ?? 0,
      'chunkCount': outcome.up?.chunkCount ?? 0,
      'envelopeBytes': outcome.up?.envelopeBytes ?? 0,
      'trim': outcome.up?.trim.toJson(),
      if (outcome.up?.redundancyWarning case final message?)
        'warning': {'code': 'single_verified_copy', 'message': message},
    };
  }

  Future<CliCommandResult> _preview(CliRunContext ctx, String action) async {
    if (action == 'clear' && ctx.offline) return _clearPreview(ctx);
    final account = await ctx.ensureAccount();
    final service = await _service(ctx.kernel, account);
    final state = await service.inspect();
    if (action == 'clear') {
      return _clearPreview(ctx,
        ownedWords: state.mine.length,
        unrelatedWords: state.foreign.length,
      );
    }
    if (action == 'upload') {
      return CliCommandResult({
        'preview': true,
        'action': action,
        'ownedWords': state.mine.length,
        'unrelatedWordsUntouched': state.foreign.length,
        'confirmation': '--force',
      }, human: [
        '立即同步预览（尚未上传）',
        '云端同步词：${state.mine.length} 条',
        '其他订阅词：${state.foreign.length} 条（保留）',
        '确认上传：sjxufe library-sync upload --force --account ID（使用预览时的账号）',
      ].join('\n'));
    }
    final summary = await service.latestSummary(state);
    return CliCommandResult({
      'preview': true,
      'action': action,
      'snapshot': _summaryJson(summary),
      'confirmation': summary == null ? null : '--force',
      'requiresAccount': true,
      'requiresSnapshotId': summary != null,
      if (summary == null) 'emptyState': {'message': kLibspRestoreEmptyMessage},
      if (summary != null) ...{
        'restoreGuard': kLibspSyncRestoreGuard,
        'confirmationTitle': kLibspSyncRestoreTitle,
        'confirmationText': '$kLibspSyncRestoreScope\n$kLibspSyncRestoreBackup',
        'confirmationLabel': kLibspSyncRestoreLabel,
      },
    }, human: summary == null
        ? kLibspRestoreEmptyMessage
        : '$kLibspSyncRestoreTitle\n${summary.label}\n'
          '$kLibspSyncRestoreScope\n$kLibspSyncRestoreBackup\n'
          '$kLibspSyncRestoreLabel：--force --snapshot-id ${summary.snapshotId} --account ID（使用预览时的账号）');
  }

  Future<CliCommandResult> _clearPreview(CliRunContext ctx, {
    int? ownedWords,
    int? unrelatedWords,
  }) async {
    final automaticSyncEnabled = (await ctx.kernel.libspSyncStorage()).read().enabled;
    return CliCommandResult({
      'preview': true,
      'action': 'clear',
      'ownedWords': ownedWords,
      'unrelatedWordsUntouched': unrelatedWords,
      'confirmation': '--force',
      'requiresAccount': true,
      'confirmationTitle': kLibspSyncClearTitle,
      'confirmationText': kLibspSyncClearExplanation,
      'confirmationLabel': kLibspSyncClearLabel,
      'automaticSyncEnabled': automaticSyncEnabled,
    }, human: '$kLibspSyncClearTitle\n$kLibspSyncClearExplanation\n'
        '$kLibspSyncClearLabel：sjxufe library-sync clear --account ID --force');
  }

  Future<LibspSyncService> _service(AppKernel kernel, String account) =>
      serviceFactory?.call(kernel, account) ??
      kernel.libspSyncService(account: account);

  void Function() _remoteWriteGuard(CliRunContext ctx, String action) {
    final error = CliException(
      CliErrorCode.outcomeUnknown,
      action == '恢复'
          ? '恢复超时，云端留档或本机恢复可能已开始；请先核对云端快照和本机数据。'
          : '$action超时，云端可能已被修改；请先查询云端状态。',
    );
    return () => ctx.beginRemoteWrite(error);
  }

  Future<CliCommandResult> _restore(
    CliRunContext ctx,
    LibspSyncService service,
    String account,
    String snapshotId,
  ) async {
    final result = await service.restoreLatest(
      account: account,
      expectedSnapshotId: snapshotId,
      clock: () => ctx.now,
      beforeRemoteWrite: _remoteWriteGuard(ctx, '恢复'),
      aroundApply: (apply) {
        ctx.ensureActive();
        return apply();
      },
    );
    ctx.endRemoteWrite();
    switch (result.blocked) {
      case LibspRestoreBlock.noSnapshot:
        throw CliException(CliErrorCode.unavailable, '云端没有可验证的完整快照，未修改本机数据。');
      case LibspRestoreBlock.snapshotChanged:
        throw CliException(
          CliErrorCode.unavailable,
          '云端快照已变化，未发起留档或覆盖；请重新预览。',
          details: const {'reason': 'snapshot_changed'},
        );
      case LibspRestoreBlock.backupFailed:
        throw CliException(CliErrorCode.network, '恢复前留档失败，已中止恢复；本机数据未被覆盖。');
      case null:
        return CliCommandResult({
          'restored': true,
          'snapshot': _summaryJson(result.summary),
          'message': kLibspSyncRestoredMessage,
        }, human: [
          kLibspSyncRestoredMessage,
          if (result.summary case final summary?) summary.label,
        ].join('\n'));
    }
  }

  CliCommandResult _status(LibspCloudState state, LibspCloudSummary? summary) => CliCommandResult({
    'ownedWords': state.mine.length,
    'unrelatedWordsUntouched': state.foreign.length,
    'slots': [
      for (final slot in state.slots)
        {
          'slot': slot.slot,
          'chunks': slot.chunks.length,
          'expectedChunks': slot.total,
          'verified': slot.verified,
          if (slot.generatedAt != null) 'generatedAt': slot.generatedAt,
        },
    ],
    'snapshot': _summaryJson(summary),
    if (summary == null) 'emptyState': {'message': kLibspRestoreEmptyMessage},
  }, human: [
    summary?.label ?? kLibspRestoreEmptyMessage,
    '云端同步词：${state.mine.length} 条；其他订阅词：${state.foreign.length} 条（不改动）',
    for (final slot in state.slots)
      '槽位 ${slot.slot}：${slot.chunks.length}/${slot.total} 个分片 · '
      '${slot.verified ? '校验通过' : '未通过校验'}',
  ].join('\n'));

  CliCommandResult _localStatus(LibspSyncState state, DateTime now) {
    const gate = LibspSyncStorage.gate;
    final remaining = gate.remainingToday(state, now);
    return CliCommandResult({
      'enabled': state.enabled,
      'lastUploadedAt': state.lastUploadedAt,
      'lastCloudGeneratedAt': state.lastCloudGeneratedAt,
      'dailyAutomaticUploads': libspDailyUploadLimit - remaining,
      'dailyAutomaticUploadLimit': libspDailyUploadLimit,
      'remainingAutomaticUploadsToday': remaining,
      'remainingCooldownMs': gate.remainingCooldown(state, now).inMilliseconds,
      'hasLastError': state.lastError != null,
      'lastUploadResult': state.lastUploadResult?.toJson(),
    });
  }

  Map<String, Object?>? _summaryJson(LibspCloudSummary? summary) {
    if (summary == null) return null;
    return {
      'snapshotId': summary.snapshotId,
      'label': summary.label,
      'generatedAt': summary.generatedAt,
      'courseCount': summary.courseCount,
      'preferenceCount': summary.prefEntryCount,
      'hasZongce': summary.hasZongce,
      'trim': summary.trim.toJson(),
      'ownedWords': summary.wordCount,
      'unrelatedWords': summary.foreignCount,
    };
  }
}
